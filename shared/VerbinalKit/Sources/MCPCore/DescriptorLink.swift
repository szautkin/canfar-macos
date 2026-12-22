// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Darwin

/// What the socket and stdio transports share: the descriptors, the framing,
/// and the threads that block on them.
///
/// `read(2)` and `write(2)` block, so neither runs on Swift's cooperative
/// pool: each link reads on a thread of its own and writes on a serial queue
/// of its own, which also keeps frames whole and in the order they were sent.
///
/// A socket link owns its descriptor. Closing shuts it down, which wakes a
/// blocked read or write, and the number is given back to the system only
/// once nothing is using it: given back sooner, another file could take it and
/// be read or written in its place. A stdio link never closes its handles, so
/// its reading thread waits for the next bytes or the end of the pipe.
final class DescriptorLink: @unchecked Sendable {
    let incoming: AsyncThrowingStream<Data, Error>
    private let continuation: AsyncThrowingStream<Data, Error>.Continuation

    private let mode: FrameCodec.Mode
    /// Touched by the reading thread only.
    private let decoder: FrameCodec.Decoder
    private let writer = DispatchQueue(label: "MCPCore.DescriptorLink.write", qos: .utility)

    private let lock = NSLock()
    private var input: Int32
    private var output: Int32
    private let ownsSocket: Bool
    /// Kept so the handles do not close their descriptors while the link uses them.
    private let handles: [FileHandle]
    private var closed = false
    private var started = false
    /// The reads and writes holding a descriptor now.
    private var users = 0

    /// A socket, connected already or `-1` until `start` connects one.
    convenience init(socket: Int32, mode: FrameCodec.Mode) {
        if socket >= 0 { configureSocket(socket) }
        self.init(input: socket, output: socket, ownsSocket: true, handles: [], mode: mode)
    }

    /// Two handles the caller keeps the closing of.
    convenience init(reading: FileHandle, writing: FileHandle, mode: FrameCodec.Mode) {
        self.init(input: reading.fileDescriptor, output: writing.fileDescriptor,
                  ownsSocket: false, handles: [reading, writing], mode: mode)
    }

    private init(input: Int32, output: Int32, ownsSocket: Bool, handles: [FileHandle], mode: FrameCodec.Mode) {
        self.input = input
        self.output = output
        self.ownsSocket = ownsSocket
        self.handles = handles
        self.mode = mode
        decoder = FrameCodec.Decoder(mode: mode)
        (incoming, continuation) = AsyncThrowingStream.makeStream(of: Data.self, throwing: Error.self)
        continuation.onTermination = { [weak self] _ in self?.close() }
    }

    // MARK: - Start

    /// Connect to `path` when given one, and begin reading. A second call
    /// does nothing; one after a failed connect tries again.
    func start(connectingTo path: String?) async throws {
        if try isStarted() { return }
        try await onWriter { try self.startReading(connectingTo: path) }
    }

    /// The same, on the caller's thread.
    func startReading(connectingTo path: String? = nil) throws {
        if try isStarted() { return }
        let connected = try path.map(connectedSocket(to:))
        let descriptor: Int32? = try lock.withLock {
            guard !closed, !started else {
                if let connected { Darwin.close(connected) }
                if closed { throw MCPTransportError.closed }
                return nil
            }
            if let connected {
                input = connected
                output = connected
            }
            started = true
            users += 1
            return input
        }
        guard let descriptor else { return }
        let thread = Thread { self.readLoop(descriptor) }
        thread.name = "MCPCore.DescriptorLink.read"
        thread.qualityOfService = .utility
        thread.start()
    }

    private func isStarted() throws -> Bool {
        try lock.withLock {
            if closed { throw MCPTransportError.closed }
            return started
        }
    }

    // MARK: - Read

    private func readLoop(_ descriptor: Int32) {
        defer { release() }
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while !lock.withLock({ closed }) {
            let n = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
            if n == 0 {
                close() // end of file: a clean disconnect
                return
            }
            if n < 0 {
                let err = errno
                if err == EINTR { continue }
                close(throwing: MCPTransportError.io(err, posixMessage(err)))
                return
            }
            do {
                for frame in try decoder.feed(Data(buffer[0..<n])) {
                    continuation.yield(frame)
                }
            } catch {
                close(throwing: MCPTransportError.framing("\(error)"))
                return
            }
        }
    }

    // MARK: - Write

    func send(_ payload: Data) async throws {
        _ = try isStarted()
        let framed = FrameCodec.encode(payload, mode: mode)
        try await onWriter { try self.write(framed) }
    }

    private func write(_ framed: Data) throws {
        let descriptor: Int32 = try lock.withLock {
            guard !closed, output >= 0 else { throw MCPTransportError.closed }
            users += 1
            return output
        }
        defer { release() }
        // write() can return short: go on until the whole frame has gone.
        try framed.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var sent = 0
            while sent < raw.count {
                let n = Darwin.write(descriptor, base + sent, raw.count - sent)
                if n < 0 {
                    let err = errno
                    if err == EINTR { continue }
                    throw MCPTransportError.io(err, posixMessage(err))
                }
                sent += n
            }
        }
    }

    private func onWriter(_ work: @escaping @Sendable () throws -> Void) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            writer.async { continuation.resume(with: Result(catching: work)) }
        }
    }

    // MARK: - Close

    /// Finishes `incoming`, with `error` when something broke. Idempotent,
    /// and never waits for a read or a write.
    func close(throwing error: Error? = nil) {
        let first = lock.withLock {
            guard !closed else { return false }
            closed = true
            if ownsSocket, input >= 0 {
                _ = Darwin.shutdown(input, SHUT_RDWR)
                if users == 0 { closeSocket() }
            }
            return true
        }
        // Outside the lock: finishing calls `close` again.
        if first { continuation.finish(throwing: error) }
    }

    private func release() {
        lock.withLock {
            users -= 1
            if closed, users == 0, ownsSocket, input >= 0 { closeSocket() }
        }
    }

    /// Under `lock`, with nothing using the socket.
    private func closeSocket() {
        _ = Darwin.close(input)
        input = -1
        output = -1
    }
}

// MARK: - Sockets

/// Keeps a socket out of child processes, and makes a write to a peer that
/// has gone fail with `EPIPE`: the default `SIGPIPE` would end the app.
func configureSocket(_ descriptor: Int32) {
    _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
    var on: Int32 = 1
    _ = setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
}

func makeUnixSocket() throws -> Int32 {
    let descriptor = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    guard descriptor >= 0 else {
        let err = errno
        throw MCPTransportError.io(err, "socket(): \(posixMessage(err))")
    }
    configureSocket(descriptor)
    return descriptor
}

private func connectedSocket(to path: String) throws -> Int32 {
    let descriptor = try makeUnixSocket()
    do {
        try withUnixAddr(path: path) { addr, len in
            try ptr(of: &addr) { address in
                if Darwin.connect(descriptor, address, len) != 0 {
                    let err = errno
                    throw MCPTransportError.io(err, posixMessage(err))
                }
            }
        }
    } catch {
        Darwin.close(descriptor)
        throw error
    }
    return descriptor
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Darwin

/// MCP transport over a unix-domain socket, Content-Length framing.
///
/// **Why POSIX, not Network.framework:** under the macOS App Sandbox an
/// `NWListener` configured with `NWParameters.tcp` and a
/// `requiredLocalEndpoint = .unix(path:)` still reports as a TCP-style
/// "definite, server" endpoint to the sandbox network policy daemon and
/// is rejected unless the app holds `com.apple.security.network.server`.
/// Real-world symptom (April 2026 dev session, MAS-style sandbox):
///
/// ```
/// nw_listener_socket_inbox_create_socket bind(5, ::.0) tcp,
///   local: ::.0, definite, attribution: developer, server failed
///   [1: Operation not permitted]
/// ```
///
/// Plain `socket(AF_UNIX, SOCK_STREAM, 0)` + `bind()` to a path inside
/// the app's own Application Support container is purely a filesystem
/// operation and is permitted by the default sandbox profile. So we use
/// POSIX directly, both client and server side.
///
/// **Concurrency model:** see `DescriptorLink`: a reading thread and a
/// writing queue per connection, so nothing blocks Swift's cooperative pool
/// and concurrent `send` calls never interleave bytes within a frame. Close
/// is idempotent and safe to call from any task.
public final class SocketTransport: MCPTransport, Sendable {

    /// Path to connect to, set on the client constructor. `nil` means
    /// the transport already owns a connected fd (server-accepted).
    private let connectingPath: String?
    private let link: DescriptorLink

    public var incoming: AsyncThrowingStream<Data, Error> { link.incoming }

    // MARK: - Constructors

    /// Wrap a fd that is already connected (server-side after `accept`).
    /// Frames arrive only once `start()` has been called.
    public init(connectedFD: Int32) {
        connectingPath = nil
        link = DescriptorLink(socket: connectedFD, mode: .contentLength)
    }

    /// Internal init used by the client factory.
    private init(connectingTo path: String) {
        connectingPath = path
        link = DescriptorLink(socket: -1, mode: .contentLength)
    }

    /// Convenience factory: a transport that will dial `socketPath` on
    /// `start()`.
    public static func client(socketPath: String) -> SocketTransport {
        SocketTransport(connectingTo: socketPath)
    }

    deinit { link.close() }

    // MARK: - Lifecycle

    /// Begin the connection (if needed) and the read loop. Idempotent.
    public func start() async throws {
        try await link.start(connectingTo: connectingPath)
    }

    public func send(_ payload: Data) async throws {
        try await link.send(payload)
    }

    public func close() async {
        link.close()
    }

    /// `start()` for an accepted connection, which has nothing to wait for.
    fileprivate func startReading() throws {
        try link.startReading()
    }
}

// MARK: - Listener (server side)

/// Listens on a unix-domain socket path and yields one `SocketTransport`
/// per accepted connection. Plain POSIX `accept(2)`, driven by a dispatch
/// source — no Network.framework, no `network.server` entitlement.
public final class SocketServer: @unchecked Sendable {
    public let socketPath: String
    private var listener: (any DispatchSourceRead)?
    private var stopped: Bool = false
    private let stateLock = NSLock()
    private let queue: DispatchQueue

    public let connections: AsyncStream<SocketTransport>
    private let continuation: AsyncStream<SocketTransport>.Continuation

    public init(socketPath: String,
                queue: DispatchQueue = DispatchQueue(label: "MCPCore.SocketServer", qos: .utility)) {
        self.socketPath = socketPath
        self.queue = queue
        (connections, continuation) = AsyncStream.makeStream(of: SocketTransport.self)
        continuation.onTermination = { [weak self] _ in self?.stop() }
    }

    deinit { stop() }

    /// Bind + listen + accept. Removes any stale socket file at
    /// `socketPath` first. A second call does nothing.
    public func start() throws {
        try stateLock.withLock {
            if stopped { throw MCPTransportError.closed }
            if listener != nil { return }
            try? FileManager.default.removeItem(atPath: socketPath)
            let fd = try listeningSocket(at: socketPath)
            let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
            source.setEventHandler { [continuation] in acceptPending(on: fd, into: continuation) }
            // The source owns the descriptor: closed only once no handler can use it.
            source.setCancelHandler { _ = Darwin.close(fd) }
            listener = source
            source.activate()
        }
    }

    public func stop() {
        let first = stateLock.withLock {
            guard !stopped else { return false }
            stopped = true
            listener?.cancel()
            listener = nil
            return true
        }
        guard first else { return }
        try? FileManager.default.removeItem(atPath: socketPath)
        continuation.finish()
    }
}

/// A non-blocking socket listening at `path`, which only this user can reach.
private func listeningSocket(at path: String) throws -> Int32 {
    let fd = try makeUnixSocket()
    do {
        try withUnixAddr(path: path) { addr, len in
            try ptr(of: &addr) { sptr in
                if Darwin.bind(fd, sptr, len) != 0 {
                    let err = errno
                    throw MCPTransportError.io(err, "bind(): \(posixMessage(err))")
                }
            }
        }
        // Before `listen`, so nobody can connect while it is open to others.
        if Darwin.chmod(path, 0o600) != 0 {
            let err = errno
            throw MCPTransportError.io(err, "chmod(): \(posixMessage(err))")
        }
        if Darwin.listen(fd, 4) != 0 {
            let err = errno
            throw MCPTransportError.io(err, "listen(): \(posixMessage(err))")
        }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
    } catch {
        Darwin.close(fd)
        throw error
    }
    return fd
}

/// Accepts every connection waiting on `fd`.
private func acceptPending(on fd: Int32, into continuation: AsyncStream<SocketTransport>.Continuation) {
    while true {
        let cfd = Darwin.accept(fd, nil, nil)
        if cfd < 0 {
            switch errno {
            case EINTR, ECONNABORTED: continue
            case EWOULDBLOCK: return
            case EMFILE, ENFILE, ENOBUFS, ENOMEM:
                // Nothing free to take it with now: it stays waiting, and the
                // source, still readable, asks again.
                usleep(100_000)
                return
            default:
                // A terminal error, which would otherwise fire for ever.
                continuation.finish()
                return
            }
        }
        var user = uid_t()
        var group = gid_t()
        guard getpeereid(cfd, &user, &group) == 0, user == geteuid() else {
            Darwin.close(cfd)
            continue
        }
        // It inherits the listener's non-blocking mode.
        _ = fcntl(cfd, F_SETFL, fcntl(cfd, F_GETFL) & ~O_NONBLOCK)
        let transport = SocketTransport(connectedFD: cfd)
        // Read from the start, so the consumer (bridge) can drive
        // `serve(on:)` directly without an extra step.
        guard (try? transport.startReading()) != nil else { continue }
        continuation.yield(transport)
    }
}

// MARK: - Free helpers (file-private to MCPCore)

/// Build a `sockaddr_un` for the given filesystem path. `sun_path` is a
/// fixed 104-byte array on Darwin; reject paths that don't fit (ENAMETOOLONG)
/// rather than silently truncating.
func withUnixAddr(path: String, body: (inout sockaddr_un, socklen_t) throws -> Void) throws {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let pathBytes = Array(path.utf8)
    let maxPathLen = MemoryLayout.size(ofValue: addr.sun_path) - 1
    guard pathBytes.count <= maxPathLen else {
        throw MCPTransportError.io(ENAMETOOLONG, "socket path too long: \(path)")
    }
    withUnsafeMutablePointer(to: &addr.sun_path) { tuplePtr in
        tuplePtr.withMemoryRebound(to: CChar.self, capacity: maxPathLen + 1) { cptr in
            for (i, byte) in pathBytes.enumerated() {
                cptr[i] = CChar(bitPattern: byte)
            }
            cptr[pathBytes.count] = 0
        }
    }
    let len = socklen_t(MemoryLayout<sockaddr_un>.size)
    try body(&addr, len)
}

func ptr(of addr: inout sockaddr_un, _ body: (UnsafePointer<sockaddr>) throws -> Void) throws {
    try withUnsafePointer(to: &addr) { (aptr: UnsafePointer<sockaddr_un>) in
        try aptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { (sptr: UnsafePointer<sockaddr>) in
            try body(sptr)
        }
    }
}

/// `strerror_r`: `strerror` may answer from a buffer every thread shares.
func posixMessage(_ code: Int32 = errno) -> String {
    var buffer = [CChar](repeating: 0, count: 256)
    _ = strerror_r(code, &buffer, buffer.count)
    return buffer.withUnsafeBufferPointer { $0.baseAddress.map { String(cString: $0) } ?? "" }
}

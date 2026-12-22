// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os

/// The pids of running kernels, so none outlives the app.
enum KernelProcesses {
    private static let pids = OSAllocatedUnfairLock(initialState: Set<pid_t>())

    static func add(_ pid: pid_t) { pids.withLock { _ = $0.insert(pid) } }
    static func remove(_ pid: pid_t) { pids.withLock { _ = $0.remove(pid) } }
    static func contains(_ pid: pid_t) -> Bool { pids.withLock { $0.contains(pid) } }

    static func terminateAll() {
        for pid in pids.withLock({ $0 }) { kill(pid, SIGTERM) }
    }

    /// Give a kernel told to quit a moment, then end it, and force it if it stays.
    static func reap(_ pid: pid_t) {
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
            guard contains(pid) else { return }
            kill(pid, SIGTERM)
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                if contains(pid) { kill(pid, SIGKILL) }
            }
        }
    }
}

/// Manages a Python subprocess for code execution via the kernel harness protocol.
/// Defensive: all pipe writes are safe (no ObjC exception crashes), process death is handled.
actor KernelService {
    private static let logger = Logger(subsystem: "com.codebg.VerbinalPi", category: "Kernel")

    private var process: Process?
    private var stdinHandle: FileHandle?
    private var messageStream: AsyncStream<KernelResult>?
    private var messageContinuation: AsyncStream<KernelResult>.Continuation?
    private var state: KernelState = .stopped

    /// Which kernel is current; a late event of an earlier one is ignored.
    private var generation = 0
    private var startTask: Task<Void, Error>?
    /// The last request queued: the stream has one reader, so requests take turns.
    private var queue: Task<Void, Never>?
    private var pending = 0

    func getState() -> KernelState {
        pending > 0 && state == .idle ? .busy : state
    }

    /// Start the Python kernel subprocess. A call made while one is starting waits for it.
    /// - Parameter workingDirectory: Set as cwd so relative paths in notebooks resolve correctly.
    func start(workingDirectory: URL? = nil) async throws {
        if let startTask { return try await startTask.value }
        switch state {
        case .stopped, .error: break
        default: return
        }
        state = .starting
        let task = Task { try await self.launch(workingDirectory: workingDirectory) }
        startTask = task
        defer { if startTask == task { startTask = nil } }
        try await task.value
    }

    private func launch(workingDirectory: URL?) async throws {
        generation += 1
        let mine = generation

        let found = await PythonDiscoveryService.shared.resolvedPath()
        guard mine == generation else { throw KernelError.notRunning }
        guard let pythonPath = found else {
            state = .error("Python 3 not found")
            throw KernelError.pythonNotFound
        }
        guard let harness = Bundle.main.url(forResource: "kernel_harness", withExtension: "py") else {
            state = .error("Kernel harness not found")
            throw KernelError.harnessNotFound
        }
        Self.logger.info("Starting kernel with \(pythonPath), harness: \(harness.path)")

        // Ignore SIGPIPE globally so broken pipe doesn't kill the app
        signal(SIGPIPE, SIG_IGN)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: pythonPath)
        proc.arguments = ["-u", harness.path]
        // Build clean environment — remove sandbox variables so Python subprocess
        // doesn't inherit App Sandbox restrictions (which block xcrun, pip, etc.)
        var env = ProcessInfo.processInfo.environment
        env.removeValue(forKey: "APP_SANDBOX_CONTAINER_ID")
        env.removeValue(forKey: "APP_SANDBOX_CONTAINER_ID_ALLOW")
        env["PYTHONIOENCODING"] = "utf-8"
        env["PYTHONUNBUFFERED"] = "1"
        proc.environment = env
        if let dir = workingDirectory {
            proc.currentDirectoryURL = dir
        }

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardInput = stdinPipe
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe
        proc.terminationHandler = { [weak self] exited in
            KernelProcesses.remove(exited.processIdentifier)
            Self.logger.info("Kernel exited with code \(exited.terminationStatus)")
            Task { await self?.processExited(generation: mine) }
        }

        do {
            try proc.run()
        } catch {
            state = .error("Failed to start Python: \(error.localizedDescription)")
            throw error
        }
        KernelProcesses.add(proc.processIdentifier)
        if !proc.isRunning { KernelProcesses.remove(proc.processIdentifier) }

        process = proc
        stdinHandle = stdinPipe.fileHandleForWriting

        // Set up message stream with background reader
        let (stream, continuation) = AsyncStream<KernelResult>.makeStream()
        messageStream = stream
        messageContinuation = continuation

        startReaderThread(handle: stdoutPipe.fileHandleForReading, continuation: continuation)

        // Log stderr in background for debugging
        startStderrLogger(handle: stderrPipe.fileHandleForReading)

        // Wait for initial idle sentinel (with timeout)
        let gotIdle = await waitForFirstBatch(stream: stream)
        // Stopped while starting: `stop` has already ended this process.
        guard mine == generation else { throw KernelError.notRunning }
        if !gotIdle {
            if proc.isRunning { proc.terminate() }
            KernelProcesses.reap(proc.processIdentifier)
            cleanup()
            state = .error("Kernel failed to start (no idle signal)")
            throw KernelError.startupFailed
        }

        state = .idle
        Self.logger.info("Kernel started successfully")
    }

    private func processExited(generation exited: Int) {
        guard exited == generation, process != nil else { return }
        cleanup()
    }

    /// Execute code and return outputs. Waits for any request before it.
    func execute(code: String, execCount: Int) async throws -> KernelResult {
        guard process != nil else { throw KernelError.notRunning }
        let mine = generation
        let previous = queue
        pending += 1
        defer { pending -= 1 }
        let task = Task {
            await previous?.value
            return try await self.send(code: code, execCount: execCount, generation: mine)
        }
        queue = Task { _ = try? await task.value }
        return try await task.value
    }

    private func send(code: String, execCount: Int, generation mine: Int) async throws -> KernelResult {
        // Stopped or restarted while this request waited its turn.
        guard mine == generation else { throw KernelError.notRunning }
        guard let handle = stdinHandle, let stream = messageStream, process?.isRunning == true else {
            cleanup()
            throw KernelError.notRunning
        }

        state = .busy

        let request: [String: Any] = ["type": "execute", "code": code, "exec_count": execCount]
        var line = try JSONSerialization.data(withJSONObject: request)
        line.append(contentsOf: "\n".utf8)

        guard Self.writeAll(line, to: handle.fileDescriptor) else {
            cleanup()
            throw KernelError.notRunning
        }

        for await result in stream {
            if mine == generation { state = .idle }
            return result
        }

        // The stream ended with no answer: the kernel died mid-cell.
        if mine == generation { cleanup() }
        throw KernelError.died
    }

    /// Stop the kernel gracefully.
    func stop() {
        generation += 1
        startTask = nil
        if let proc = process {
            if let handle = stdinHandle {
                Self.writeAll(Data("{\"type\":\"quit\"}\n".utf8), to: handle.fileDescriptor)
                try? handle.close()
            }
            KernelProcesses.reap(proc.processIdentifier)
        }
        cleanup()
    }

    var isRunning: Bool {
        if case .stopped = state { return false }
        if case .error = state { return false }
        return process?.isRunning == true
    }

    // MARK: - Pipes

    /// Write all of `data`. FileHandle.write() raises an ObjC exception on a broken
    /// pipe, which Swift can't catch; POSIX write() may take only part of the data.
    @discardableResult
    static func writeAll(_ data: Data, to descriptor: Int32) -> Bool {
        data.withUnsafeBytes { buffer -> Bool in
            guard let base = buffer.baseAddress else { return true }
            var sent = 0
            while sent < buffer.count {
                let written = Darwin.write(descriptor, base + sent, buffer.count - sent)
                if written < 0 && errno == EINTR { continue }
                if written <= 0 { return false }
                sent += written
            }
            return true
        }
    }

    /// What the pipe holds now, or `nil` at its end. `FileHandle.availableData` raises on errors.
    private static func readChunk(_ descriptor: Int32) -> Data? {
        var chunk = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = Darwin.read(descriptor, &chunk, chunk.count)
            if count < 0 && errno == EINTR { continue }
            return count > 0 ? Data(chunk[0..<count]) : nil
        }
    }

    // MARK: - Private: Cleanup

    private func cleanup() {
        stdinHandle = nil
        process = nil
        messageContinuation?.finish()
        messageStream = nil
        messageContinuation = nil
        state = .stopped
    }

    // MARK: - Private: Background Readers

    private nonisolated func startReaderThread(
        handle: FileHandle,
        continuation: AsyncStream<KernelResult>.Continuation
    ) {
        Thread.detachNewThread {
            var assembler = KernelOutputAssembler()
            while let chunk = Self.readChunk(handle.fileDescriptor) {
                for result in assembler.append(chunk) { continuation.yield(result) }
            }
            continuation.finish()
        }
    }

    private nonisolated func startStderrLogger(handle: FileHandle) {
        Thread.detachNewThread {
            while let data = Self.readChunk(handle.fileDescriptor) {
                if let text = String(data: data, encoding: .utf8) {
                    Self.logger.debug("Python stderr: \(text)")
                }
            }
        }
    }

    // MARK: - Private: Wait for First Batch

    private func waitForFirstBatch(stream: AsyncStream<KernelResult>) async -> Bool {
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await _ in stream { return true }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(10))
                return false
            }
            let result = await group.next() ?? false
            group.cancelAll()
            return result
        }
    }
}

enum KernelError: LocalizedError {
    case pythonNotFound
    case notRunning
    case harnessNotFound
    case startupFailed
    case died

    var errorDescription: String? {
        switch self {
        case .pythonNotFound: return "Python 3 not found on this system"
        case .notRunning: return "Kernel is not running"
        case .harnessNotFound: return "Kernel harness script not found in app bundle"
        case .startupFailed: return "Kernel failed to start"
        case .died: return "Kernel stopped before the cell finished"
        }
    }
}

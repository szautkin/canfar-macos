// SPDX-License-Identifier: MPL-2.0

import XCTest
import Darwin
@testable import MCPCore

/// End-to-end test: stand up a `SocketServer`, connect with a client
/// `SocketTransport`, exchange a frame each way. Pins the framing+
/// connection pipeline that the helper relies on.
final class SocketTransportTests: XCTestCase {

    func testClientServerRoundTrip() async throws {
        // Short: the temporary directory and a whole UUID come to the 103 bytes a socket's path may be.
        let socketPath = "/tmp/mcp-\(UUID().uuidString.prefix(8)).sock"
        defer { try? FileManager.default.removeItem(atPath: socketPath) }

        let server = SocketServer(socketPath: socketPath)
        try server.start()
        defer { server.stop() }

        // Take the first accepted server-side transport off the stream.
        let acceptedTask = Task { () -> SocketTransport in
            for await transport in server.connections {
                return transport
            }
            // Connections stream finished before any client connected —
            // surface as a transport-closed sentinel so `acceptedTask.value`
            // throws and the test fails loudly.
            throw MCPTransportError.closed
        }
        defer { acceptedTask.cancel() }

        let client = SocketTransport.client(socketPath: socketPath)
        addTeardownBlock { await client.close() }
        try await client.start()

        let serverSide = try await acceptedTask.value
        addTeardownBlock { await serverSide.close() }

        // Client → server
        let outbound = Data("{\"hello\":\"server\"}".utf8)
        try await client.send(outbound)
        var serverIter = serverSide.incoming.makeAsyncIterator()
        let receivedAtServer = try await serverIter.next()
        XCTAssertEqual(receivedAtServer, outbound)

        // Server → client
        let inbound = Data("{\"reply\":\"client\"}".utf8)
        try await serverSide.send(inbound)
        var clientIter = client.incoming.makeAsyncIterator()
        let receivedAtClient = try await clientIter.next()
        XCTAssertEqual(receivedAtClient, inbound)
    }

    func testStartingWithNoSocketThereSaysSo() async {
        let client = SocketTransport.client(socketPath: "/tmp/mcp-none-\(UUID().uuidString.prefix(8)).sock")
        do {
            try await client.start()
            XCTFail("nothing is there")
        } catch {
            XCTAssertEqual(error as? MCPTransportError, .io(ENOENT, ""))
        }
        await client.close()
    }

    // MARK: - Clean-close contract (EOF finishes the stream WITHOUT throwing)

    /// When the peer closes the connection (read returns 0 / EOF), the
    /// `incoming` stream must finish cleanly — never surface an error.
    /// This is the contract that justifies removing `MCPTransportError.peerClosed`.
    func testSocketTransportEOFFinishesStreamCleanly() async throws {
        // A connected socket pair: the transport reads from one end, and closing the other is its EOF.
        let (localFD, peerFD) = try socketPair()
        var peerOpen = true
        defer { if peerOpen { _ = Darwin.close(peerFD) } }

        let transport = SocketTransport(connectedFD: localFD)
        try await transport.start()

        // Drain the stream on a child task; closing the peer must let it
        // finish WITHOUT throwing.
        let drain = Task { () -> Bool in
            for try await _ in transport.incoming { XCTFail("unexpected frame") }
            return true // finished cleanly
        }

        // Close the peer end → the transport's read(2) returns 0 (EOF).
        _ = Darwin.close(peerFD)
        peerOpen = false

        let finishedCleanly = try await drain.value
        XCTAssertTrue(finishedCleanly, "EOF should finish the stream cleanly, not throw")

        await transport.close()
    }

    /// Same clean-close contract for `StdioTransport`: closing the write
    /// end of the inbound pipe (EOF) finishes `incoming` without throwing.
    func testStdioTransportEOFFinishesStreamCleanly() async throws {
        let inboundPipe = Pipe()   // we write to .fileHandleForWriting; transport reads .forReading
        let outboundPipe = Pipe()  // transport's stdout; unused here

        let transport = StdioTransport(
            stdin: inboundPipe.fileHandleForReading,
            stdout: outboundPipe.fileHandleForWriting
        )

        let drain = Task { () -> Bool in
            for try await _ in transport.incoming { XCTFail("unexpected frame") }
            return true // finished cleanly
        }

        // Close the writer end → read(2) on stdin returns 0 (EOF).
        try inboundPipe.fileHandleForWriting.close()

        let finishedCleanly = try await drain.value
        XCTAssertTrue(finishedCleanly, "EOF should finish the stream cleanly, not throw")

        await transport.close()
    }

    // MARK: - Ends and failures

    private func socketPair() throws -> (Int32, Int32) {
        var fds: [Int32] = [-1, -1]
        let rc = fds.withUnsafeMutableBufferPointer { Darwin.socketpair(AF_UNIX, SOCK_STREAM, 0, $0.baseAddress) }
        guard rc == 0 else { throw MCPTransportError.io(errno, "socketpair(): \(posixMessage())") }
        return (fds[0], fds[1])
    }

    /// Without `SO_NOSIGPIPE` this ends the test process.
    func testSendingToAPeerThatHasGoneThrowsAndDoesNotSignal() async throws {
        let (local, peer) = try socketPair()
        let transport = SocketTransport(connectedFD: local)
        _ = Darwin.close(peer)
        do {
            try await transport.send(Data("{}".utf8))
            XCTFail("expected the send to throw")
        } catch {
            XCTAssertEqual(error as? MCPTransportError, .io(EPIPE, ""))
        }
        await transport.close()
    }

    /// A send held up by a peer that does not read is let go by `close`.
    func testCloseEndsASendThatIsBlocked() async throws {
        let (local, peer) = try socketPair()
        defer { _ = Darwin.close(peer) }
        let transport = SocketTransport(connectedFD: local)
        let sending = Task { try await transport.send(Data(repeating: 0x20, count: 4 * 1024 * 1024)) }
        // The first byte says the write is under way, and it cannot finish.
        var byte: UInt8 = 0
        XCTAssertEqual(Darwin.read(peer, &byte, 1), 1)
        await transport.close()
        let result = await sending.result
        XCTAssertThrowsError(try result.get())
    }

    /// A transport nobody holds hangs up, and its peer reads the end.
    func testADroppedTransportClosesItsSocket() async throws {
        let (local, peer) = try socketPair()
        defer { _ = Darwin.close(peer) }
        var transport: SocketTransport? = SocketTransport(connectedFD: local)
        try await transport?.start()
        transport = nil
        var limit = timeval(tv_sec: 5, tv_usec: 0)
        _ = setsockopt(peer, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        var byte: UInt8 = 0
        XCTAssertEqual(Darwin.read(peer, &byte, 1), 0, "the end of the stream")
    }

    func testAStartThatFailedCanBeTriedAgain() async throws {
        let path = NSTemporaryDirectory() + "mcp-\(UUID().uuidString.prefix(8)).sock"
        let client = SocketTransport.client(socketPath: path)
        do {
            try await client.start()
            XCTFail("nothing listens yet")
        } catch {}
        let server = SocketServer(socketPath: path)
        try server.start()
        try server.start() // does nothing: the first listener stays
        defer { server.stop() }

        try await client.start()
        var accepted = server.connections.makeAsyncIterator()
        let next = await accepted.next()
        let serverSide = try XCTUnwrap(next)
        try await client.send(Data("{}".utf8))
        var frames = serverSide.incoming.makeAsyncIterator()
        let frame = try await frames.next()
        XCTAssertEqual(frame, Data("{}".utf8))

        let permissions = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o600, "only this user can connect")
        await client.close()
        await serverSide.close()
    }

    /// Concurrent senders: whole frames, and each sender's in its order.
    func testFramesStayWholeAndInOrder() async throws {
        let (local, peer) = try socketPair()
        let sender = SocketTransport(connectedFD: local)
        let receiver = SocketTransport(connectedFD: peer)
        try await receiver.start()
        let reading = Task { () -> [String] in
            var frames: [String] = []
            for try await frame in receiver.incoming {
                frames.append(String(decoding: frame.prefix(8), as: UTF8.self))
                if frames.count == 80 { break }
            }
            return frames
        }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for who in ["a", "b"] {
                group.addTask {
                    for number in 0..<40 {
                        let head = who + String(format: "%07d", number)
                        try await sender.send(Data((head + String(repeating: who, count: 100_000)).utf8))
                    }
                }
            }
            try await group.waitForAll()
        }
        let frames = try await reading.value
        for who in ["a", "b"] {
            XCTAssertEqual(frames.filter { $0.hasPrefix(who) }, (0..<40).map { who + String(format: "%07d", $0) })
        }
        await sender.close()
        await receiver.close()
    }
}

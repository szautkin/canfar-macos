// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Darwin
import XCTest
import MCPCore
import VerbinalKit
@testable import Verbinal

/// Plan 96 E6 in the app: a stream of events ends, saying why, when its session ends, and when the
/// person closes its connection — through the roster that holds the connections.
@MainActor
final class AgentConnectionRosterEventsTests: XCTestCase {

    private actor Gate: AgentSessionGate {
        var allowed = true
        func isOpen(_ session: UUID) -> Bool { allowed }
        func isAllowed(_ session: UUID) -> Bool { allowed }
        func endedBecause(_ session: UUID) -> String? { allowed ? nil : "The person ended your session in Verbinal." }
        func end() { allowed = false }
    }

    /// Every end of every socket, and what reads them: ended after each test, however it went.
    private var transports: [SocketTransport] = []
    private var running: [Task<Void, Never>] = []

    override func tearDown() async throws {
        for transport in transports { await transport.close() }
        running.forEach { $0.cancel() }
        transports = []
        running = []
    }

    func testAStreamEndsWithItsSession() async throws {
        let (roster, gate, session, frames) = try await connected()
        await gate.end()
        await roster.sessionEnded(session)
        let ended = try await frames.next { $0["method"] as? String == EventsWire.terminated }
        let reason = (((ended["params"] as? [String: Any])?["error"] as? [String: Any])?["data"] as? [String: Any])?["reason"] as? String
        XCTAssertTrue(reason?.contains("The person ended your session in Verbinal.") == true, reason ?? "no reason")
        _ = try await frames.next { ($0["result"] as? [String: Any])?["resultType"] as? String == "complete" }
        await roster.sessionEnded(UUID())
    }

    func testAStreamEndsWhenThePersonClosesItsConnection() async throws {
        let (roster, _, session, frames) = try await connected()
        await roster.close(serving: session, telling: "Closed for the roster's test.")
        let ended = try await frames.next { $0["method"] as? String == EventsWire.terminated }
        let reason = (((ended["params"] as? [String: Any])?["error"] as? [String: Any])?["data"] as? [String: Any])?["reason"] as? String
        XCTAssertEqual(reason, "Closed for the roster's test.", "the person's reason, passed on")
        _ = try await frames.next { AgentSession.closeReason($0) != nil }
    }

    /// A roster serving one connection, its client streaming `request.finished`.
    private func connected() async throws -> (AgentConnectionRoster, Gate, UUID, Frames) {
        var ends: [Int32] = [0, 0]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &ends) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let app = SocketTransport(connectedFD: ends[0])
        let client = SocketTransport(connectedFD: ends[1])
        transports += [app, client]
        try await app.start()
        try await client.start()
        let roster = AgentConnectionRoster()
        let token = roster.add(app)
        let gate = Gate()
        let bridge = MCPBridgeService(
            router: AIToolRouter(tools: [], auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.4"),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8),
                            events: .init(stream: AgentEventStream(capacity: 8), catalogue: AppEventCatalogue.catalogue), gate: gate))
        roster.attach(bridge, to: token)
        running.append(Task { await bridge.serve(on: app) })
        let frames = Frames(client)
        running.append(frames.reader)
        let meta: [String: Any] = ["io.modelcontextprotocol/protocolVersion": "2026-07-28",
                                   "io.modelcontextprotocol/clientInfo": ["name": "test", "version": "1"]]
        try await client.send(JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": 1, "method": EventsWire.stream,
            "params": ["_meta": meta, "name": "request.finished", "cursor": NSNull()] as [String: Any]]))
        _ = try await frames.next { $0["method"] as? String == EventsWire.active }
        return (roster, gate, await bridge.session, frames)
    }

    /// What the client is sent, read as it comes.
    private final class Frames: @unchecked Sendable {
        private let lock = NSLock()
        private var frames: [[String: Any]] = []

        private(set) var reader: Task<Void, Never> = Task {}

        init(_ transport: SocketTransport) {
            reader = Task {
                do {
                    for try await frame in transport.incoming {
                        if let object = (try? JSONSerialization.jsonObject(with: frame)) as? [String: Any] {
                            self.lock.withLock { self.frames.append(object) }
                        }
                    }
                } catch {
                    // A socket that fails sends no more: `next` says what never came.
                }
            }
        }

        /// The first frame not yet taken that matches, within 5 s.
        func next(_ matches: @escaping ([String: Any]) -> Bool) async throws -> [String: Any] {
            for _ in 0..<1000 {
                let hit = lock.withLock { frames.firstIndex(where: matches).map { frames.remove(at: $0) } }
                if let hit { return hit }
                try await Task.sleep(for: .milliseconds(5))
            }
            XCTFail("never sent")
            throw CancellationError()
        }
    }
}

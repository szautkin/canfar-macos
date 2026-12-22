// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import XCTest
@testable import VerbinalKit

/// Plan 25 M: no session, no tools — only `start_session` and
/// `describe_app` work before the person allows one — and every reply
/// names its session.
final class SessionGateTests: XCTestCase {

    private struct Named: AITool {
        static let verbClass: VerbClass = .read
        static let agentSafe = true
        let definition: AIToolDefinition
        init(_ name: String) {
            definition = AIToolDefinition.withStaticSchema(name: name, description: name, schema: #"{"type":"object","properties":{}}"#)
        }
        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult { .data(Data(#"{"ok":true}"#.utf8)) }
    }

    /// A session control that waits longer than any deadline.
    private struct Waits: AITool {
        static let verbClass: VerbClass = .sessionControl
        static let agentSafe = true
        let definition = AIToolDefinition.withStaticSchema(name: "start_session", description: "Waits.",
                                                           schema: #"{"type":"object","properties":{}}"#)
        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
            try? await Task.sleep(for: .milliseconds(300))
            return .data(Data(#"{"waited":true}"#.utf8))
        }
    }

    /// Waits for the person until the assistant stops waiting.
    private struct WaitsForThePerson: AITool {
        static let verbClass: VerbClass = .sessionControl
        static let agentSafe = true
        let definition = AIToolDefinition.withStaticSchema(name: "start_session", description: "Waits.",
                                                           schema: #"{"type":"object","properties":{}}"#)
        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
            while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(10)) }
            return .failed(.sessionRequired)
        }
    }

    private actor Heard: AgentSessionRecorder {
        var events: [String] = []
        func opened(_ session: UUID, client: String, relay: RelayIdentity?) { events.append("opened") }
        func callBegan(_ session: UUID, call: UUID, tool: String) { events.append("began \(tool)") }
        func callEnded(_ session: UUID, call: UUID, tool: String, traced: AIToolRouter.Traced) -> Int? {
            events.append("ended \(tool)")
            return nil
        }
        func closed(_ session: UUID) { events.append("closed") }
    }

    private actor Gate: AgentSessionGate {
        var open = false
        var ended: String?
        func isOpen(_ session: UUID) -> Bool { open }
        func isAllowed(_ session: UUID) -> Bool { open }
        func endedBecause(_ session: UUID) -> String? { ended }
        func allow() { open = true }
        func end(_ why: String) { open = false; ended = why }
    }

    /// Remembers which session each relay had, as the app does.
    private actor Relays: AgentSessionContinuity {
        var sessions: [String: UUID] = [:]
        func session(forRelay fingerprint: String, fresh: UUID) -> UUID {
            if let known = sessions[fingerprint] { return known }
            sessions[fingerprint] = fresh
            return fresh
        }
    }

    /// One connection: the relay's introduction, if any, then the handshake;
    /// answers the session the bridge took.
    private func connect(introducing secret: String?, continuity: Relays, gate: Gate = Gate(),
                         heard: Heard? = nil) async throws -> (bridge: MCPBridgeService, session: UUID) {
        let bridge = MCPBridgeService(
            router: AIToolRouter(tools: [Named("start_session")], auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.1"),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8),
                            recorder: heard, gate: gate, continuity: continuity))
        let (client, server) = InMemoryTransport.pair()
        Task { await bridge.serve(on: server) }
        var replies = client.incoming.makeAsyncIterator()
        if let secret { try await client.send(AgentSession.relayIntroduction(secret: secret)) }
        let hello: [String: Any] = ["jsonrpc": "2.0", "id": 0, "method": "initialize",
                                    "params": ["protocolVersion": "2025-06-18", "capabilities": [:]]]
        try await client.send(try JSONSerialization.data(withJSONObject: hello))
        _ = try await replies.next()
        let started = try await call(bridge, client, &replies, 1, "start_session")
        let named = try XCTUnwrap((started["_meta"] as? [String: Any])?[AgentSession.metaKey] as? String)
        await client.close()
        await server.close()
        return (bridge, try XCTUnwrap(UUID(uuidString: named)))
    }

    /// Plan 34 S: the same relay, connecting again after Verbinal restarts,
    /// continues its session; another relay, or a connection that does not
    /// introduce itself, has its own.
    func testARelaysReconnectionContinuesItsSession() async throws {
        let relays = Relays()
        let secret = AgentSession.newRelaySecret()
        let first = try await connect(introducing: secret, continuity: relays)
        let again = try await connect(introducing: secret, continuity: relays)
        XCTAssertEqual(again.session, first.session, "the same relay, the same session")
        let heardSession = await again.bridge.session
        XCTAssertEqual(heardSession, first.session)

        let other = try await connect(introducing: AgentSession.newRelaySecret(), continuity: relays)
        XCTAssertNotEqual(other.session, first.session, "another relay, another session")
        let bare = try await connect(introducing: nil, continuity: relays)
        XCTAssertNotEqual(bare.session, first.session, "no introduction, a new session")
        let forged = try await connect(introducing: first.session.uuidString, continuity: relays)
        XCTAssertNotEqual(forged.session, first.session, "the public session id is not the relay's secret")
    }

    /// An introduction after the session opened changes nothing.
    func testALateIntroductionDoesNotMoveTheSession() async throws {
        let relays = Relays()
        let secret = AgentSession.newRelaySecret()
        let first = try await connect(introducing: secret, continuity: relays)
        let bridge = MCPBridgeService(
            router: AIToolRouter(tools: [Named("start_session")], auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.1"),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8), continuity: relays))
        let (client, server) = InMemoryTransport.pair()
        let serving = Task { await bridge.serve(on: server) }
        var replies = client.incoming.makeAsyncIterator()
        let hello: [String: Any] = ["jsonrpc": "2.0", "id": 0, "method": "initialize",
                                    "params": ["protocolVersion": "2025-06-18", "capabilities": [:]]]
        try await client.send(try JSONSerialization.data(withJSONObject: hello))
        _ = try await replies.next()
        try await client.send(AgentSession.relayIntroduction(secret: secret))
        _ = try await call(bridge, client, &replies, 1, "start_session")
        let session = await bridge.session
        XCTAssertNotEqual(session, first.session)
        await client.close()
        await server.close()
        _ = await serving.value
    }

    /// A session that ended says why, and that start_session starts it again.
    func testAnEndedSessionSaysWhy() async throws {
        let gate = Gate()
        await gate.end("Your session ended after 1 hour without a call.")
        let bridge = MCPBridgeService(
            router: AIToolRouter(tools: [Named("list_sessions")], auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.1"),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8), gate: gate))
        let (client, server) = InMemoryTransport.pair()
        let serving = Task { await bridge.serve(on: server) }
        var replies = client.incoming.makeAsyncIterator()
        let hello: [String: Any] = ["jsonrpc": "2.0", "id": 0, "method": "initialize",
                                    "params": ["protocolVersion": "2025-06-18", "capabilities": [:]]]
        try await client.send(try JSONSerialization.data(withJSONObject: hello))
        _ = try await replies.next()
        let refused = try await call(bridge, client, &replies, 1, "list_sessions")
        let text = ((refused["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        XCTAssertEqual(text, "sessionRequired: Your session ended after 1 hour without a call. Call start_session again, saying who you are and your purpose; the person allows it in Verbinal.")
        await client.close()
        await server.close()
        _ = await serving.value
    }

    /// The connection's gate is asked whichever way a client opens it, and a
    /// client that has not opened it cannot listen.
    func testAModernClientTheGateRefusesGetsNothing() async throws {
        let bridge = MCPBridgeService(
            router: AIToolRouter(tools: [Named("describe_app")], auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.4"),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8)),
            approval: MCPBridgeService.ApprovalGate { _, _ in false })
        let (client, server) = InMemoryTransport.pair()
        let serving = Task { await bridge.serve(on: server) }
        var replies = client.incoming.makeAsyncIterator()
        func code(_ frame: String) async throws -> Int? {
            try await client.send(Data(frame.utf8))
            let next = try await replies.next()
            let reply = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(next)) as? [String: Any])
            return (reply["error"] as? [String: Any])?["code"] as? Int
        }
        let meta = #""_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}"#
        let listed = try await code(#"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{\#(meta)}}"#)
        XCTAssertEqual(listed, JSONRPCErrorCode.sessionNotApproved)
        let called = try await code(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"describe_app",\#(meta)}}"#)
        XCTAssertEqual(called, JSONRPCErrorCode.sessionNotApproved)
        let listened = try await code(#"{"jsonrpc":"2.0","id":3,"method":"subscriptions/listen","params":{}}"#)
        XCTAssertEqual(listened, JSONRPCErrorCode.serverNotInitialized)
        await client.close()
        await server.close()
        _ = await serving.value
    }

    /// A truth value is no request id, and a null or unreadable frame gets no answer.
    func testOnlyARequestsOwnIDCancelsItAndNullIDsGetNoAnswer() async throws {
        let bridge = MCPBridgeService(
            router: AIToolRouter(tools: [Waits()], auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.4"),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8)))
        let (client, server) = InMemoryTransport.pair()
        let serving = Task { await bridge.serve(on: server) }
        var replies = client.incoming.makeAsyncIterator()
        func id() async throws -> Int? {
            let next = try await replies.next()
            return (try JSONSerialization.jsonObject(with: try XCTUnwrap(next)) as? [String: Any])?["id"] as? Int
        }
        try await client.send(Data(#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}"#.utf8))
        _ = try await id()
        try await client.send(Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"start_session"}}"#.utf8))
        try await client.send(Data(#"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":true}}"#.utf8))
        let answered = try await id()
        XCTAssertEqual(answered, 1, "the call was not cancelled, so it is answered")
        try await client.send(Data(#"{"jsonrpc":"2.0","id":null,"method":"ping"}"#.utf8))
        try await client.send(Data("not json".utf8))
        try await client.send(Data(#"{"jsonrpc":"2.0","id":2,"method":"ping"}"#.utf8))
        let next = try await id()
        XCTAssertEqual(next, 2)
        await client.close()
        await server.close()
        _ = await serving.value
    }

    func testAByteThatIsNotTextDoesNotEmptyAReply() throws {
        let reply = MCPReply.toolResult(id: .int(1), result: .data(Data([0x61, 0xFF, 0x62])))
        let result = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(reply.result)) as? [String: Any])
        XCTAssertEqual((result["content"] as? [[String: Any]])?.first?["text"] as? String, "a\u{FFFD}b")
    }

    private func call(_ bridge: MCPBridgeService, _ client: InMemoryTransport,
                      _ iterator: inout AsyncThrowingStream<Data, Error>.AsyncIterator,
                      _ id: Int, _ tool: String) async throws -> [String: Any] {
        let frame: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": "tools/call", "params": ["name": tool, "arguments": [:]]]
        try await client.send(try JSONSerialization.data(withJSONObject: frame))
        let next = try await iterator.next()
        let reply = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(next)) as? [String: Any])
        return try XCTUnwrap(reply["result"] as? [String: Any], "\(reply)")
    }

    func testNoSessionNoToolsButStartingOneAndLearningHow() async throws {
        let gate = Gate()
        let bridge = MCPBridgeService(
            router: AIToolRouter(tools: [Named("list_sessions"), Named("start_session"), Named("describe_app")],
                                 auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.0"),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8), gate: gate))
        let (client, server) = InMemoryTransport.pair()
        let serving = Task { await bridge.serve(on: server) }
        var replies = client.incoming.makeAsyncIterator()
        let hello: [String: Any] = ["jsonrpc": "2.0", "id": 0, "method": "initialize",
                                    "params": ["protocolVersion": "2025-06-18", "capabilities": [:]]]
        try await client.send(try JSONSerialization.data(withJSONObject: hello))
        _ = try await replies.next()

        let refused = try await call(bridge, client, &replies, 1, "list_sessions")
        XCTAssertEqual(refused["isError"] as? Bool, true)
        let text = ((refused["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        XCTAssertTrue(text.hasPrefix("sessionRequired: No session — call start_session first"), text)
        let session = await bridge.session
        XCTAssertEqual((refused["_meta"] as? [String: Any])?[AgentSession.metaKey] as? String, session.uuidString)

        let started = try await call(bridge, client, &replies, 2, "start_session")
        XCTAssertNotEqual(started["isError"] as? Bool, true, "starting a session works without one")
        let described = try await call(bridge, client, &replies, 3, "describe_app")
        XCTAssertNotEqual(described["isError"] as? Bool, true, "so does learning how")

        await gate.allow()
        let allowed = try await call(bridge, client, &replies, 4, "list_sessions")
        XCTAssertNotEqual(allowed["isError"] as? Bool, true)
        XCTAssertEqual((allowed["_meta"] as? [String: Any])?[AgentSession.metaKey] as? String, session.uuidString,
                       "every reply names its session")

        await server.close()
        await client.close()
        _ = await serving.value
    }

    /// A change that waits.
    private struct Proposes: AITool {
        static let verbClass: VerbClass = .read
        static let agentSafe = true
        let definition = AIToolDefinition.withStaticSchema(name: "save_query", description: "Waits in Pending.",
                                                           schema: #"{"type":"object","properties":{}}"#)
        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
            .proposed(PendingProposal(toolName: "save_query", kind: "save_query", summary: "Save \"q\"",
                                      payload: Data("{}".utf8), origin: .external(clientID: "t")))
        }
    }

    /// A change waiting in Pending says `proposalID`, as an applied one does
    /// (handout 31: it said `proposalId`), in JSON a quote does not break.
    func testAWaitingChangeSaysProposalIDAsAnAppliedOneDoes() async throws {
        let gate = Gate()
        await gate.allow()
        let bridge = MCPBridgeService(
            router: AIToolRouter(tools: [Proposes()], auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.0"),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8), gate: gate))
        let (client, server) = InMemoryTransport.pair()
        let serving = Task { await bridge.serve(on: server) }
        var replies = client.incoming.makeAsyncIterator()
        let hello: [String: Any] = ["jsonrpc": "2.0", "id": 0, "method": "initialize",
                                    "params": ["protocolVersion": "2025-06-18", "capabilities": [:]]]
        try await client.send(try JSONSerialization.data(withJSONObject: hello))
        _ = try await replies.next()

        let waiting = try await call(bridge, client, &replies, 1, "save_query")
        let text = ((waiting["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        let answer = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any], text)
        XCTAssertNotNil(answer["proposalID"], text)
        XCTAssertNil(answer["proposalId"])
        XCTAssertEqual(answer["summary"] as? String, "Save \"q\"")
        // Plan 36 1.3: it says it waits, as an applied one says it applied.
        XCTAssertEqual(answer["applied"] as? Bool, false)
        XCTAssertEqual(answer["pending"] as? Bool, true)
        XCTAssertEqual(answer["waitsFor"] as? String, "the person, in Pending")

        await server.close()
        await client.close()
        _ = await serving.value
    }

    /// The person's answer is awaited as long as the assistant waits: no
    /// router deadline cuts a session control short.
    func testASessionControlHasNoDeadline() async {
        let router = AIToolRouter(tools: [Waits()], auditSink: CapturingAuditSink(), dispatchCeilingOverride: 0.05)
        let result = await router.dispatch(name: "start_session", rawArguments: Data("{}".utf8), context: AIToolContext(
            origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget()))
        guard case .data(let data) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"{"waited":true}"#)
    }

    /// An assistant that disconnects while the person is asked: its call
    /// ends — and says so in the log — before its session closes.
    func testADisconnectEndsTheWaitingCallBeforeTheSessionCloses() async throws {
        let heard = Heard()
        let bridge = MCPBridgeService(
            router: AIToolRouter(tools: [WaitsForThePerson()], auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.0"),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8),
                            recorder: heard, gate: Gate()))
        let (client, server) = InMemoryTransport.pair()
        let serving = Task { await bridge.serve(on: server) }
        var replies = client.incoming.makeAsyncIterator()
        let hello: [String: Any] = ["jsonrpc": "2.0", "id": 0, "method": "initialize",
                                    "params": ["protocolVersion": "2025-06-18", "capabilities": [:]]]
        try await client.send(try JSONSerialization.data(withJSONObject: hello))
        _ = try await replies.next()
        let frame: [String: Any] = ["jsonrpc": "2.0", "id": 1, "method": "tools/call",
                                    "params": ["name": "start_session", "arguments": [:]]]
        try await client.send(try JSONSerialization.data(withJSONObject: frame))
        for _ in 0..<200 where !(await heard.events.contains("began start_session")) {
            try await Task.sleep(for: .milliseconds(5))
        }

        await client.close()
        await server.close()
        _ = await serving.value
        let events = await heard.events
        XCTAssertEqual(events, ["opened", "began start_session", "ended start_session", "closed"])
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import Observation
import XCTest
@testable import VerbinalKit

/// Plan 96 tier 0, the app's own subscriptions: a client that reaches the app without a relay holding
/// them — directly, or through a relay older than plan 96 that passes `subscriptions/listen` on. The
/// relay's way is O6's (EventsOracleTests).
final class ListSubscriptionsTests: XCTestCase {

    private struct Echo: AITool {
        static let verbClass: VerbClass = .read
        static let agentSafe = true
        let definition = AIToolDefinition.withStaticSchema(
            name: "echo", description: "Echoes.", schema: #"{"type":"object","properties":{}}"#)
        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult { .data(Data("{}".utf8)) }
    }

    private struct Note: AITool {
        static let verbClass: VerbClass = .semanticWrite
        static let agentSafe = true
        let definition = AIToolDefinition.withStaticSchema(
            name: "note", description: "Writes a note.", schema: #"{"type":"object","properties":{}}"#)
        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult { .data(Data("{}".utf8)) }
    }

    /// Whether the person lets notes apply at once: part of `note`'s description.
    private final class Allowed: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        func set(_ on: Bool) { lock.withLock { value = on } }
        var isOn: Bool { lock.withLock { value } }
    }

    /// Holds the next look at the tool list mid-way — the list read, its answer not yet given — until let go.
    private actor Gate {
        private var holdNext = false
        private var waiting: CheckedContinuation<Void, Never>?
        func hold() { holdNext = true }
        var isHolding: Bool { waiting != nil }
        func pass() async {
            guard holdNext else { return }
            holdNext = false
            await withCheckedContinuation { waiting = $0 }
        }
        func release() {
            waiting?.resume()
            waiting = nil
        }
    }

    private final class Inbox: @unchecked Sendable {
        private let lock = NSLock()
        private var frames: [[String: Any]] = []

        init(_ transport: InMemoryTransport) {
            _ = Task {
                for try await frame in transport.incoming {
                    if let object = (try? JSONSerialization.jsonObject(with: frame)) as? [String: Any] {
                        self.lock.withLock { self.frames.append(object) }
                    }
                }
            }
        }

        /// The next frame, waiting up to 2 s.
        func next(file: StaticString = #filePath, line: UInt = #line) async throws -> [String: Any] {
            for _ in 0..<200 {
                if let frame = lock.withLock({ frames.isEmpty ? nil : frames.removeFirst() }) { return frame }
                try await Task.sleep(for: .milliseconds(10))
            }
            XCTFail("nothing arrived", file: file, line: line)
            throw CancellationError()
        }
    }

    private var service: MCPBridgeService!
    private var client: InMemoryTransport!
    private var server: InMemoryTransport!
    private var inbox: Inbox!
    private var serving: Task<Void, Never>!
    private let allowed = Allowed()
    private let gate = Gate()
    private var pings = 0

    override func setUp() {
        let allowed = allowed, gate = gate
        service = MCPBridgeService(
            router: AIToolRouter(tools: [Echo(), Note()], auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.4", instructions: "Call start_session first."),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8)),
            toolRule: { _, verbClass in
                guard verbClass == .semanticWrite else { return nil }
                let on = allowed.isOn
                await gate.pass()
                return on ? "It applies at once." : "It waits for the person."
            })
        (client, server) = InMemoryTransport.pair()
        inbox = Inbox(client)
        serving = Task { [service, server] in await service!.serve(on: server!) }
    }

    override func tearDown() async throws {
        await server?.close()
        await client?.close()
        _ = await serving?.value
        try await super.tearDown()
    }

    private let modernMeta: [String: Any] = [
        "io.modelcontextprotocol/protocolVersion": "2026-07-28",
        "io.modelcontextprotocol/clientInfo": ["name": "future-client", "version": "9.0"],
        "io.modelcontextprotocol/clientCapabilities": [String: Any](),
    ]

    private func send(_ id: Any?, _ method: String, _ params: [String: Any] = [:]) async throws {
        var envelope: [String: Any] = ["jsonrpc": "2.0", "method": method, "params": params]
        if let id { envelope["id"] = id }
        try await client.send(try JSONSerialization.data(withJSONObject: envelope))
    }

    /// Nothing more arrives before the answer to a ping sent now.
    private func nothingMore(file: StaticString = #filePath, line: UInt = #line) async throws {
        pings += 1
        let id = "quiet-\(pings)"
        try await send(id, "ping", ["_meta": modernMeta])
        let next = try await inbox.next(file: file, line: line)
        XCTAssertEqual(next["id"] as? String, id, "nothing came first: \(next)", file: file, line: line)
    }

    private func meta(_ frame: [String: Any]) -> [String: Any]? {
        ((frame["params"] as? [String: Any]) ?? (frame["result"] as? [String: Any]))?["_meta"] as? [String: Any]
    }

    func testAClientListeningAtTheAppIsToldEachChangeOnItsSubscription() async throws {
        try await send(1, "server/discover", ["_meta": modernMeta])
        let discovered = try await inbox.next()
        let tools = ((discovered["result"] as? [String: Any])?["capabilities"] as? [String: Any])?["tools"] as? [String: Any]
        XCTAssertEqual(tools?["listChanged"] as? Bool, true, "the client learns it may listen for the list")

        try await send(7, ListSubscriptions.method, ["_meta": modernMeta, "notifications": ["toolsListChanged": true]])
        let ack = try await inbox.next()
        XCTAssertEqual(ack["method"] as? String, ListSubscriptions.acknowledged, "its first message is its confirmation")
        XCTAssertEqual(meta(ack)?[ListSubscriptions.idKey] as? Int, 7)
        XCTAssertEqual((ack["params"] as? [String: Any])?["notifications"] as? [String: Bool], ["toolsListChanged": true])

        try await send(2, "tools/list", ["_meta": modernMeta])
        _ = try await inbox.next()

        allowed.set(true)
        await service.toolsMayHaveChanged()
        let notice = try await inbox.next()
        XCTAssertEqual(notice["method"] as? String, ListSubscriptions.toolsChanged)
        XCTAssertEqual(meta(notice)?[ListSubscriptions.idKey] as? Int, 7, "on its subscription")
        XCTAssertNil(meta(notice)?[ListSubscriptions.fingerprintKey], "the fingerprint is for a relay alone")

        await service.toolsMayHaveChanged()
        try await nothingMore()

        try await send(nil, ListSubscriptions.cancelled, ["requestId": 7])
        try await nothingMore() // the cancel has arrived: frames are read in order
        allowed.set(false)
        await service.toolsMayHaveChanged()
        try await nothingMore()
    }

    /// A look at the list that takes long never overwrites a newer one: the looks run one after another,
    /// so the assistant is told the change once, and the list it knows is the newer.
    func testALookAtTheListThatTakesLongNeverOverwritesANewerOne() async throws {
        try await send(7, ListSubscriptions.method, ["_meta": modernMeta, "notifications": ["toolsListChanged": true]])
        _ = try await inbox.next()
        try await send(2, "tools/list", ["_meta": modernMeta])
        _ = try await inbox.next()

        await gate.hold()
        let service = try XCTUnwrap(service)
        let slow = Task { await service.toolsMayHaveChanged() } // reads the list as it is, then waits
        for _ in 0..<1000 where !(await gate.isHolding) { try await Task.sleep(for: .milliseconds(2)) }
        let holding = await gate.isHolding
        XCTAssertTrue(holding, "the first look is held")
        allowed.set(true)
        let newer = Task { await service.toolsMayHaveChanged() }
        try await Task.sleep(for: .milliseconds(50))
        await gate.release()
        await slow.value
        await newer.value

        let notice = try await inbox.next()
        XCTAssertEqual(notice["method"] as? String, ListSubscriptions.toolsChanged)
        XCTAssertEqual(meta(notice)?[ListSubscriptions.idKey] as? Int, 7)
        try await nothingMore()
        await service.toolsMayHaveChanged()
        try await nothingMore()
    }

    func testTheRulesOfASubscription() {
        XCTAssertFalse(ListSubscriptions.asksForTools(nil), "no params: nothing asked")
        XCTAssertFalse(ListSubscriptions.asksForTools(Data("[]".utf8)))
        XCTAssertFalse(ListSubscriptions.asksForTools(Data(#"{"notifications":{"toolsListChanged":false}}"#.utf8)))
        XCTAssertTrue(ListSubscriptions.asksForTools(Data(#"{"notifications":{"toolsListChanged":true}}"#.utf8)))

        var subscriptions = ListSubscriptions()
        subscriptions.open(.int(1), tools: true)
        subscriptions.open(.int(1), tools: true)
        XCTAssertEqual(subscriptions.toolsChangedNotices().count, 1, "one id, one subscription")
        XCTAssertFalse(subscriptions.cancel(.int(9)), "a cancel of something else, a call's, is not a subscription's")
        XCTAssertTrue(subscriptions.cancel(.int(1)))
        XCTAssertFalse(subscriptions.cancel(.int(1)), "cancelled once")
        XCTAssertTrue(subscriptions.isEmpty)

        XCTAssertEqual(ListSubscriptions.cancelledRequest(in: ["requestId": 7] as [String: Any]), .int(7))
        XCTAssertEqual(ListSubscriptions.cancelledRequest(in: ["requestId": "a"] as [String: Any]), .string("a"))
        XCTAssertNil(ListSubscriptions.cancelledRequest(in: ["requestId": true] as [String: Any]), "no id is a truth value")
    }

    func testAClientListeningForNothingIsToldNothing() async throws {
        try await send("quiet", ListSubscriptions.method, ["_meta": modernMeta, "notifications": [String: Any]()])
        let ack = try await inbox.next()
        XCTAssertEqual(meta(ack)?[ListSubscriptions.idKey] as? String, "quiet")
        XCTAssertEqual((ack["params"] as? [String: Any])?["notifications"] as? [String: Bool], [:], "it agreed to nothing")
        try await send(2, "tools/list", ["_meta": modernMeta])
        _ = try await inbox.next()
        allowed.set(true)
        await service.toolsMayHaveChanged()
        try await nothingMore()
    }

    func testAClientOnTheOlderHandshakeIsToldPlainly() async throws {
        try await send(1, "initialize", ["protocolVersion": "2025-06-18", "clientInfo": ["name": "older", "version": "1"]])
        _ = try await inbox.next()
        try await send(nil, "notifications/initialized")
        try await send(2, "tools/list")
        _ = try await inbox.next()
        allowed.set(true)
        await service.toolsMayHaveChanged()
        let notice = try await inbox.next()
        XCTAssertEqual(notice["method"] as? String, ListSubscriptions.toolsChanged)
        XCTAssertNil(notice["params"], "the older handshake's notice names nothing")
    }

    func testClosingTheConnectionEndsEachSubscriptionWithItsAnswer() async throws {
        try await send(7, ListSubscriptions.method, ["_meta": modernMeta, "notifications": ["toolsListChanged": true]])
        _ = try await inbox.next()
        await service.endSubscriptions()
        let ended = try await inbox.next()
        XCTAssertEqual(ended["id"] as? Int, 7, "the answer to the subscription's request")
        XCTAssertEqual((ended["result"] as? [String: Any])?["resultType"] as? String, "complete")
        XCTAssertEqual(meta(ended)?[ListSubscriptions.idKey] as? Int, 7)
        allowed.set(true)
        await service.toolsMayHaveChanged()
        try await nothingMore()
    }

    /// Plan 96 tier 0: a relay says which list its client last had; the app says when its own is another.
    func testARelaysIntroductionWithAnotherListIsAChange() async throws {
        let introduction = try JSONSerialization.jsonObject(
            with: AgentSession.relayIntroduction(secret: "s", tools: "a list from before")) as? [String: Any]
        try await client.send(try JSONSerialization.data(withJSONObject: try XCTUnwrap(introduction)))
        let notice = try await inbox.next()
        XCTAssertEqual(notice["method"] as? String, ListSubscriptions.toolsChanged)
        let fingerprint = try XCTUnwrap(meta(notice)?[ListSubscriptions.fingerprintKey] as? String,
                                        "the relay learns which list its client is told of")
        try await send(2, "tools/list", ["_meta": modernMeta])
        let listed = try await inbox.next()
        let data = try JSONSerialization.data(withJSONObject: try XCTUnwrap(listed["result"]))
        let tools = try JSONDecoder().decode(ListToolsResult.self, from: data).tools
        XCTAssertEqual(ToolsFingerprint.of(tools), fingerprint, "the same list, read back from the wire")
    }

    func testAFingerprintIsTheSameWhicheverWayTheNumbersCame() {
        let written = ToolDefinitionWire(name: "a", description: "b", inputSchema: .object(["maximum": .double(10)]))
        let read = ToolDefinitionWire(name: "a", description: "b", inputSchema: .object(["maximum": .int(10)]))
        XCTAssertEqual(ToolsFingerprint.of([written]), ToolsFingerprint.of([read]))
        let large = ToolDefinitionWire(name: "a", description: "b", inputSchema: .object(["maximum": .double(1e18)]))
        let largeRead = ToolDefinitionWire(name: "a", description: "b", inputSchema: .object(["maximum": .int(1_000_000_000_000_000_000)]))
        XCTAssertEqual(ToolsFingerprint.of([large]), ToolsFingerprint.of([largeRead]), "a whole number however large")
        let other = ToolDefinitionWire(name: "a", description: "b", inputSchema: .object(["maximum": .double(10.5)]))
        XCTAssertNotEqual(ToolsFingerprint.of([written]), ToolsFingerprint.of([other]))
        XCTAssertNotEqual(ToolsFingerprint.of([written, other]), ToolsFingerprint.of([other, written]), "order is the list's")
        XCTAssertNotEqual(ToolsFingerprint.of([ToolDefinitionWire(name: "ab", description: "c", inputSchema: .null)]),
                          ToolsFingerprint.of([ToolDefinitionWire(name: "a", description: "bc", inputSchema: .null)]))
    }
}

/// Plan 96 tier 0: what the tool list is made from, watched.
@MainActor
final class ToolInputsWatchTests: XCTestCase {

    @Observable
    @MainActor
    final class Settings {
        var allowed = false
        var guides: [String] = []
        var unrelated = 0
    }

    private final class Count: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func add() { lock.withLock { value += 1 } }
        var now: Int { lock.withLock { value } }
    }

    private func settled() async throws { try await Task.sleep(for: .milliseconds(120)) }

    func testEachChangeIsToldOnceItSettles() async throws {
        let settings = Settings()
        let count = Count()
        let watch = ToolInputsWatch(settle: .milliseconds(30), read: { _ = settings.allowed; _ = settings.guides },
                                    changed: { count.add() })
        settings.allowed = true
        try await settled()
        XCTAssertEqual(count.now, 1, "a change")
        settings.guides.append("guide_a")
        try await settled()
        XCTAssertEqual(count.now, 2, "watched again after the first")
        settings.allowed = false
        settings.guides = []
        settings.allowed = true
        try await settled()
        XCTAssertEqual(count.now, 3, "a burst is told once")
        settings.unrelated += 1
        try await settled()
        XCTAssertEqual(count.now, 3, "what the list is not made from is not watched")
        watch.stop()
        settings.allowed = false
        try await settled()
        XCTAssertEqual(count.now, 3, "stopped")
    }

    /// The telling is the app's own: it does not carry the reason of whoever changed the value.
    func testTheTellingCarriesNothingOfWhoeverMadeTheChange() async throws {
        let settings = Settings()
        let count = Count()
        let watch = ToolInputsWatch(settle: .milliseconds(30), read: { _ = settings.allowed },
                                    changed: { if Cause.current.why == nil { count.add() } })
        Cause.$current.withValue(Cause(why: "an assistant's")) { settings.allowed = true }
        try await settled()
        XCTAssertEqual(count.now, 1)
        watch.stop()
    }

    /// As a client sends them: `0` and `1` are the first ids most clients use.
    func testARequestIsCancelledByTheIDZeroOrOne() {
        for number in 0...1 {
            XCTAssertEqual(ListSubscriptions.cancelledRequest(Data(#"{"requestId":\#(number)}"#.utf8)), .int(number))
        }
        XCTAssertNil(ListSubscriptions.cancelledRequest(Data(#"{"requestId":1.5}"#.utf8)))
    }
}

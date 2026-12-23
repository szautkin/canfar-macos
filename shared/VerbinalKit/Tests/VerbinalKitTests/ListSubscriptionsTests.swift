// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import Observation
import os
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

    private var service: MCPBridgeService!
    private var client: MCPTestClient!
    /// Whether the person lets notes apply at once: part of `note`'s description.
    private let allowed = OSAllocatedUnfairLock(initialState: false)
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
                let on = allowed.withLock { $0 }
                await gate.pass()
                return on ? "It applies at once." : "It waits for the person."
            })
        client = MCPTestClient(service)
    }

    override func tearDown() async throws {
        await gate.release() // a look still held would keep the bridge from closing
        await client?.close()
        try await super.tearDown()
    }

    private var modernMeta: [String: Any] { MCPTestClient.modernMeta }

    private func send(_ id: Any?, _ method: String, _ params: [String: Any] = [:]) async throws {
        try await client.send(id, method, params)
    }

    /// Nothing more arrives before the answer to a ping sent now.
    private func nothingMore(file: StaticString = #filePath, line: UInt = #line) async throws {
        pings += 1
        let id = "quiet-\(pings)"
        try await send(id, "ping", ["_meta": modernMeta])
        let next = try await client.next(file: file, line: line)
        XCTAssertEqual(next["id"] as? String, id, "nothing came first: \(next)", file: file, line: line)
    }

    private func meta(_ frame: [String: Any]) -> [String: Any]? {
        ((frame["params"] as? [String: Any]) ?? (frame["result"] as? [String: Any]))?["_meta"] as? [String: Any]
    }

    /// Once the connection has closed, a change is not looked into: there is no one to tell.
    func testTheListIsNotComputedOnceTheConnectionHasClosed() async throws {
        let computed = OSAllocatedUnfairLock(initialState: 0)
        let service = MCPBridgeService(
            router: AIToolRouter(tools: [Echo()], auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.4", instructions: ""),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8)),
            toolRule: { _, _ in
                computed.withLock { $0 += 1 }
                return nil
            })
        let client = MCPTestClient(service)
        try await client.initialize()
        await service.toolsMayHaveChanged()
        let before = computed.withLock { $0 }
        XCTAssertGreaterThan(before, 0)
        await client.close()
        await service.toolsMayHaveChanged()
        XCTAssertEqual(computed.withLock { $0 }, before)
    }

    func testAClientListeningAtTheAppIsToldEachChangeOnItsSubscription() async throws {
        try await send(1, "server/discover", ["_meta": modernMeta])
        let discovered = try await client.next()
        let tools = ((discovered["result"] as? [String: Any])?["capabilities"] as? [String: Any])?["tools"] as? [String: Any]
        XCTAssertEqual(tools?["listChanged"] as? Bool, true, "the client learns it may listen for the list")

        try await send(7, ListSubscriptions.method, ["_meta": modernMeta, "notifications": ["toolsListChanged": true]])
        let ack = try await client.next()
        XCTAssertEqual(ack["method"] as? String, ListSubscriptions.acknowledged, "its first message is its confirmation")
        XCTAssertEqual(meta(ack)?[ListSubscriptions.idKey] as? Int, 7)
        XCTAssertEqual((ack["params"] as? [String: Any])?["notifications"] as? [String: Bool], ["toolsListChanged": true])

        try await send(2, "tools/list", ["_meta": modernMeta])
        _ = try await client.next()

        allowed.withLock { $0 = true }
        await service.toolsMayHaveChanged()
        let notice = try await client.next()
        XCTAssertEqual(notice["method"] as? String, ListSubscriptions.toolsChanged)
        XCTAssertEqual(meta(notice)?[ListSubscriptions.idKey] as? Int, 7, "on its subscription")
        XCTAssertNil(meta(notice)?[ListSubscriptions.fingerprintKey], "the fingerprint is for a relay alone")

        await service.toolsMayHaveChanged()
        try await nothingMore()

        try await send(nil, ListSubscriptions.cancelled, ["requestId": 7])
        try await nothingMore() // the cancel has arrived: frames are read in order
        allowed.withLock { $0 = false }
        await service.toolsMayHaveChanged()
        try await nothingMore()
    }

    /// A look at the list that takes long never overwrites a newer one: the looks run one after another,
    /// so the assistant is told the change once, and the list it knows is the newer.
    func testALookAtTheListThatTakesLongNeverOverwritesANewerOne() async throws {
        try await send(7, ListSubscriptions.method, ["_meta": modernMeta, "notifications": ["toolsListChanged": true]])
        _ = try await client.next()
        try await send(2, "tools/list", ["_meta": modernMeta])
        _ = try await client.next()

        await gate.hold()
        let service = try XCTUnwrap(service)
        let slow = Task { await service.toolsMayHaveChanged() } // reads the list as it is, then waits
        try await eventually("the first look is held") { await gate.isHolding }
        allowed.withLock { $0 = true }
        let newer = Task { await service.toolsMayHaveChanged() }
        try await eventually("the newer look is in line behind it") { await service.toolListLooksAsked == 2 }
        await gate.release()
        await slow.value
        await newer.value

        let notice = try await client.next()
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
        let ack = try await client.next()
        XCTAssertEqual(meta(ack)?[ListSubscriptions.idKey] as? String, "quiet")
        XCTAssertEqual((ack["params"] as? [String: Any])?["notifications"] as? [String: Bool], [:], "it agreed to nothing")
        try await send(2, "tools/list", ["_meta": modernMeta])
        _ = try await client.next()
        allowed.withLock { $0 = true }
        await service.toolsMayHaveChanged()
        try await nothingMore()
    }

    func testAClientOnTheOlderHandshakeIsToldPlainly() async throws {
        try await send(1, "initialize", ["protocolVersion": "2025-06-18", "clientInfo": ["name": "older", "version": "1"]])
        _ = try await client.next()
        try await send(nil, "notifications/initialized")
        try await send(2, "tools/list")
        _ = try await client.next()
        allowed.withLock { $0 = true }
        await service.toolsMayHaveChanged()
        let notice = try await client.next()
        XCTAssertEqual(notice["method"] as? String, ListSubscriptions.toolsChanged)
        XCTAssertNil(notice["params"], "the older handshake's notice names nothing")
    }

    func testClosingTheConnectionEndsEachSubscriptionWithItsAnswer() async throws {
        try await send(7, ListSubscriptions.method, ["_meta": modernMeta, "notifications": ["toolsListChanged": true]])
        _ = try await client.next()
        await service.endSubscriptions()
        let ended = try await client.next()
        XCTAssertEqual(ended["id"] as? Int, 7, "the answer to the subscription's request")
        XCTAssertEqual((ended["result"] as? [String: Any])?["resultType"] as? String, "complete")
        XCTAssertEqual(meta(ended)?[ListSubscriptions.idKey] as? Int, 7)
        allowed.withLock { $0 = true }
        await service.toolsMayHaveChanged()
        try await nothingMore()
    }

    /// Plan 96 tier 0: a relay says which list its client last had; the app says when its own is another.
    func testARelaysIntroductionWithAnotherListIsAChange() async throws {
        let introduction = try JSONSerialization.jsonObject(
            with: AgentSession.relayIntroduction(secret: "s", tools: "a list from before")) as? [String: Any]
        try await client.send(try JSONSerialization.data(withJSONObject: try XCTUnwrap(introduction)))
        let notice = try await client.next()
        XCTAssertEqual(notice["method"] as? String, ListSubscriptions.toolsChanged)
        let fingerprint = try XCTUnwrap(meta(notice)?[ListSubscriptions.fingerprintKey] as? String,
                                        "the relay learns which list its client is told of")
        try await send(2, "tools/list", ["_meta": modernMeta])
        let listed = try await client.next()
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

    private let settle = Duration.milliseconds(30)

    /// Long enough for a telling to settle, were there one. Only for "nothing is told": nothing to wait for.
    private func quiet() async throws { try await Task.sleep(for: settle * 4) }

    func testEachChangeIsToldOnceItSettles() async throws {
        let settings = Settings()
        let count = OSAllocatedUnfairLock(initialState: 0)
        let told = { count.withLock { $0 } }
        let watch = ToolInputsWatch(settle: settle, read: { _ = settings.allowed; _ = settings.guides },
                                    changed: { count.withLock { $0 += 1 } })
        defer { watch.stop() }
        settings.allowed = true
        try await eventually("a change is told") { told() == 1 }
        settings.guides.append("guide_a")
        try await eventually("watched again after the first") { told() == 2 }
        settings.allowed = false
        settings.guides = []
        settings.allowed = true
        try await eventually("the burst is told") { told() == 3 }
        try await quiet()
        XCTAssertEqual(told(), 3, "a burst is told once")
        settings.unrelated += 1
        try await quiet()
        XCTAssertEqual(told(), 3, "what the list is not made from is not watched")
        watch.stop()
        settings.allowed = false
        try await quiet()
        XCTAssertEqual(told(), 3, "stopped")
    }

    /// The telling is the app's own: it does not carry the reason of whoever changed the value.
    func testTheTellingCarriesNothingOfWhoeverMadeTheChange() async throws {
        let settings = Settings()
        let whys = OSAllocatedUnfairLock(initialState: [String?]())
        let watch = ToolInputsWatch(settle: settle, read: { _ = settings.allowed },
                                    changed: { whys.withLock { $0.append(Cause.current.why) } })
        defer { watch.stop() }
        Cause.$current.withValue(Cause(why: "an assistant's")) { settings.allowed = true }
        try await eventually("the change is told") { whys.withLock { !$0.isEmpty } }
        XCTAssertEqual(whys.withLock { $0 }, [nil])
    }

    /// As a client sends them: `0` and `1` are the first ids most clients use.
    func testARequestIsCancelledByTheIDZeroOrOne() {
        for number in 0...1 {
            XCTAssertEqual(ListSubscriptions.cancelledRequest(Data(#"{"requestId":\#(number)}"#.utf8)), .int(number))
        }
        XCTAssertNil(ListSubscriptions.cancelledRequest(Data(#"{"requestId":1.5}"#.utf8)))
    }
}

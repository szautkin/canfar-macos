// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import OracleKit
import XCTest
@testable import VerbinalKit

// The world of EventsBridgeOracleTests (plan 96 O6, tier 3): the client, the bridge, and Verbinal — the app's
// own MCPBridgeService over its stream — which quits and starts again, or loses its link while it runs on.

final class BridgeWorld: @unchecked Sendable {
    typealias Item = EventsBridgeOracleTests.Item
    typealias Asking = EventsBridgeOracleTests.Asking
    typealias Told = EventsBridgeOracleTests.Told

    /// A stream the client asked for, and what the model says it is owed so far.
    struct Stream {
        let key: String
        let rawID: Any
        let asking: Asking
        var expected: [Item] = []
        var ended = false
        var cancelledAt: Int?
        /// The bridge confirmed it while Verbinal was away: Verbinal has not served it yet.
        var confirmedByBridge = false
        /// The least its cursor can be, in this launch. No event it matches lies between it and `awayAt`:
        /// every one was told before the link dropped.
        var low: UInt64 = 0
        /// The newest event of this launch when the link dropped.
        var awayAt: UInt64?
        /// The quiet steps while Verbinal was away.
        var quietAway: [Int] = []

        var isOpen: Bool { !ended && cancelledAt == nil }

        init(key: String, rawID: Any = "", asking: Asking) {
            self.key = key
            self.rawID = rawID
            self.asking = asking
        }
    }

    struct Heard {
        var frames: [Transcript.Frame] = []
        var streams: [String: Stream] = [:]
        /// The streams, as they were asked for.
        var order: [String] = []
        /// Each call the client cancelled, and the step it did.
        var cancelledCalls: [String: Int] = [:]
        var reached: Set<String> = []
    }

    static let timing = EventTiming(heartbeats: 20...1_000, heartbeat: 30, nextPollMs: 2_000)
    static let catalogue = EventCatalogue(EventsStreamOracleTests.StreamWorld.catalogue.types + EventCatalogue.bridge)
    static let closing = "CLOSED-BY-THE-ORACLE"
    static let endedWhy = "ENDED-BY-THE-ORACLE"

    static func launchName(_ n: Int) -> String { String(format: "0000be%02x", n) }

    /// The person's answer, as the app's gate gives it.
    actor Gate: AgentSessionGate {
        private var allowed = true
        func isOpen(_ session: UUID) -> Bool { allowed }
        func isAllowed(_ session: UUID) -> Bool { allowed }
        func endedBecause(_ session: UUID) -> String? { allowed ? nil : BridgeWorld.endedWhy }
        func end() { allowed = false }
    }

    /// Every connection of the relay continues its one session, as the app's approvals do.
    struct Continuity: AgentSessionContinuity {
        let session: UUID
        func session(forRelay fingerprint: String, fresh: UUID) -> UUID { session }
    }

    /// Waits until cancelled.
    struct Slow: AITool {
        static let verbClass: VerbClass = .read
        static let agentSafe = true
        let definition = AIToolDefinition.withStaticSchema(
            name: "slow", description: "Waits.", schema: #"{"type":"object","properties":{}}"#)
        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
            try? await Task.sleep(for: .seconds(30))
            return .data(Data("{}".utf8))
        }
    }

    // Verbinal, as the bridge reaches it: under the lock, since the bridge connects from its own actor.
    private let lock = NSLock()
    private var running = true
    private var reachable = true
    private var stream: AgentEventStream
    private var service: MCPBridgeService?
    private var appEnd: InMemoryTransport?
    private var serving: [Task<Void, Never>] = []

    private let gate = Gate()
    private let session = UUID()
    private let other = UUID()
    private let capacity: Int
    private let client: InMemoryTransport
    private let inbox: WireWorld.Inbox
    private let cache: URL
    private let bridge: ResilientBridge
    private var relaying: Task<Void, Never>?

    private var heard = Heard()
    private var step = 0
    private var launches = 0
    /// This launch's events, by token.
    private var told: [Told] = []
    private var allowed = true
    private var requests = 0

    private var head: UInt64 { UInt64(told.count) }
    private var isRunning: Bool { lock.withLock { running } }
    private var attached: Bool { lock.withLock { running && reachable } }
    private var current: AgentEventStream { lock.withLock { stream } }

    private init(capacity: Int) {
        self.capacity = capacity
        stream = AgentEventStream(capacity: capacity, launch: Self.launchName(0))
        cache = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("events-bridge-\(UUID().uuidString).json")
        ToolManifestCache(url: cache).save([])
        let (clientEnd, bridgeEnd) = InMemoryTransport.pair()
        client = clientEnd
        inbox = WireWorld.Inbox(clientEnd)
        let relay = Connector()
        bridge = ResilientBridge(
            client: bridgeEnd, connect: { relay.connect() }, manifest: ToolManifestCache(url: cache),
            configuration: ResilientBridge.Configuration(
                serverName: "Verbinal", serverVersion: "1.4.4", notRunningMessage: "Verbinal is not running.",
                reconnectInterval: .milliseconds(10), patientReconnectInterval: .milliseconds(10),
                handshakeTimeout: .seconds(5), firstConnectGrace: .milliseconds(200),
                eventHeartbeats: Self.timing.heartbeats, eventHeartbeat: Self.timing.heartbeat))
        relay.world = self
    }

    /// The bridge's way to Verbinal, made before the world it reaches.
    private final class Connector: @unchecked Sendable {
        weak var world: BridgeWorld?
        func connect() -> (any MCPTransport)? { world?.connect() }
    }

    /// Runs `history` and gives back what the client heard, with what each stream is owed.
    static func run(_ history: EventsBridgeOracleTests.History) async throws -> Heard {
        let world = BridgeWorld(capacity: history.capacity)
        defer { world.discard() }
        try await world.start()
        for step in history.steps {
            world.step += 1
            switch step {
            case .tell(let told): try await world.tell(told)
            case .open(let asking): try await world.open(asking)
            case .cancel(let n): try await world.cancel(n)
            case .quit: try await world.quit()
            case .launch: try await world.launch()
            case .drop: try await world.drop()
            case .relink: try await world.relink()
            case .quiet: try await world.quiet()
            case .deny: try await world.deny()
            case .cancelledCall: try await world.cancelledCall()
            }
        }
        world.step += 1
        try await world.end(history.ending)
        return world.heard
    }

    // MARK: Verbinal

    fileprivate func connect() -> (any MCPTransport)? {
        lock.lock()
        defer { lock.unlock() }
        guard running, reachable else { return nil }
        let (bridgeEnd, appSide) = InMemoryTransport.pair()
        let service = MCPBridgeService(
            router: AIToolRouter(tools: [Slow()], auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.4"),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8),
                            events: .init(stream: stream, catalogue: Self.catalogue, timing: Self.timing), gate: gate,
                            continuity: Continuity(session: session)))
        self.service = service
        appEnd = appSide
        serving.append(Task { await service.serve(on: appSide) })
        return bridgeEnd
    }

    private func matches(_ asking: Asking, _ told: Told) -> Bool {
        guard !asking.isTheBridges else { return false }
        let read = EventsStreamOracleTests.Read(names: [asking.name], arguments: asking.k.map { ["k": .string($0)] } ?? [:],
                                                limit: 1, cursor: .none)
        guard case .success(let matching) = EventsStreamOracleTests.Model(capacity: capacity).selection(read) else { return false }
        return matching(told.appended)
    }

    /// The bridge lost Verbinal: who is owed `verbinal.closed`, and where each stream's link was.
    private func lost() {
        for key in heard.order where heard.streams[key]!.isOpen {
            heard.streams[key]!.awayAt = head
            if heard.streams[key]!.asking.name == EventsWire.closedEvent {
                heard.streams[key]!.expected.append(.closed)
                heard.reached.insert("verbinal.closed told")
            }
        }
        if !heard.cancelledCalls.isEmpty { heard.reached.insert("a cancelled call, then Verbinal gone") }
    }

    /// The bridge reaches Verbinal again: what each stream is owed for it.
    private func back(sameLaunch: Bool) {
        for key in heard.order where heard.streams[key]!.isOpen {
            var owed = heard.streams[key]!
            defer { heard.streams[key] = owed }
            guard allowed else {
                owed.expected += [.terminated, .complete]
                owed.ended = true
                heard.reached.insert("a stream ended at Verbinal's return")
                continue
            }
            if owed.confirmedByBridge {
                owed.expected.append(.active(truncated: !owed.asking.isTheBridges))
                owed.confirmedByBridge = false
                owed.low = head
                heard.reached.insert("a stream the bridge confirmed, resumed")
            } else if sameLaunch {
                let away = owed.awayAt ?? head
                let oldest = UInt64(max(0, Int(head) - capacity))
                let truncated: Bool? = owed.asking.isTheBridges ? false
                    : away < oldest ? true : owed.low >= oldest ? false : nil
                owed.expected.append(.active(truncated: truncated))
                var low = max(owed.low, oldest)
                let from = max(away, oldest)
                if from < head {
                    for token in (from + 1)...head where matches(owed.asking, told[Int(token) - 1]) {
                        owed.expected.append(.event(current.cursor(at: token)))
                        low = token
                    }
                }
                owed.low = low
                heard.reached.insert(truncated == true ? "a lost link told truncated" : "a lost link resumed, nothing lost")
            } else {
                owed.expected.append(.active(truncated: !owed.asking.isTheBridges))
                owed.low = 0
                heard.reached.insert("a stream resumed in another launch")
            }
            owed.awayAt = nil
            if owed.asking.name == EventsWire.backEvent {
                owed.expected.append(.back)
                heard.reached.insert("verbinal.back told")
            }
        }
    }

    // MARK: Steps

    private func start() async throws {
        relaying = Task { [bridge] in await bridge.run() }
        try await settle()
    }

    private func tell(_ told: Told) async throws {
        guard isRunning else { return try await settle() }
        let whose = told.session.map { $0 == 0 ? session : other }
        let token = await current.append(told.name, ["k": .string(told.k), "f": .bool(false)], session: whose)
        self.told.append(told)
        if attached {
            for key in heard.order where heard.streams[key]!.isOpen && matches(heard.streams[key]!.asking, told) {
                heard.streams[key]!.expected.append(.event(current.cursor(at: token)))
                heard.streams[key]!.low = token
            }
        }
        try await settle()
    }

    private func open(_ asking: Asking) async throws {
        requests += 1
        let rawID: Any = asking.textID ? "stream-\(requests)" : 3000 + requests
        let key = Transcript.key(rawID)!
        var owed = Stream(key: key, rawID: rawID, asking: asking)
        if !attached {
            owed.expected = [.active(truncated: false)]
            owed.confirmedByBridge = true
        } else if allowed {
            owed.expected = [.active(truncated: false)]
            owed.low = head
        } else {
            owed.expected = [.refused(EventsWire.Code.forbidden)]
            owed.ended = true
            heard.reached.insert("a stream refused")
        }
        heard.streams[key] = owed
        heard.order.append(key)
        var params: [String: Any] = ["_meta": meta, "name": asking.name, "cursor": NSNull()]
        if let k = asking.k { params["arguments"] = ["k": k] }
        if let heartbeat = asking.heartbeatMs { params["heartbeatMs"] = heartbeat }
        try await send(["jsonrpc": "2.0", "id": rawID, "method": EventsWire.stream, "params": params])
        try await settle()
    }

    private func cancel(_ n: Int) async throws {
        let live = heard.order.filter { heard.streams[$0]!.isOpen }
        guard n < live.count else { return try await settle() }
        let key = live[n]
        heard.streams[key]!.cancelledAt = step
        if !attached { heard.reached.insert("a stream cancelled while Verbinal is away") }
        try await notify("notifications/cancelled", ["requestId": heard.streams[key]!.rawID, "reason": "done"])
        try await settle()
    }

    private func quit() async throws {
        guard isRunning else { return try await settle() }
        let wasAttached = attached
        let end: InMemoryTransport? = lock.withLock {
            running = false
            reachable = true
            defer { appEnd = nil; service = nil }
            return appEnd
        }
        if wasAttached { lost() }
        await end?.close()
        try await settle()
    }

    private func launch() async throws {
        guard !isRunning else { return try await settle() }
        launches += 1
        let fresh = AgentEventStream(capacity: capacity, launch: Self.launchName(launches))
        lock.withLock {
            stream = fresh
            running = true
            reachable = true
        }
        told = []
        back(sameLaunch: false)
        await bridge.appMayBeBack()
        try await settle()
    }

    private func drop() async throws {
        guard attached else { return try await settle() }
        let end: InMemoryTransport? = lock.withLock {
            reachable = false
            defer { appEnd = nil; service = nil }
            return appEnd
        }
        lost()
        await end?.close()
        try await settle()
    }

    private func relink() async throws {
        guard isRunning, !attached else { return try await settle() }
        lock.withLock { reachable = true }
        back(sameLaunch: true)
        await bridge.appMayBeBack()
        try await settle()
    }

    private func quiet() async throws {
        if !attached {
            for key in heard.order where heard.streams[key]!.isOpen {
                heard.streams[key]!.quietAway.append(step)
                heard.reached.insert("a heartbeat while Verbinal is away")
            }
        }
        try await Task.sleep(for: .milliseconds(longestHeartbeat() * 2 + 20))
        try await settle()
    }

    /// The longest heartbeat a stream still open was granted, in milliseconds.
    private func longestHeartbeat() -> Int {
        heard.order.compactMap { heard.streams[$0] }.filter(\.isOpen)
            .map { min(max($0.asking.heartbeatMs ?? Self.timing.heartbeat, Self.timing.heartbeats.lowerBound),
                       Self.timing.heartbeats.upperBound) }
            .max() ?? 0
    }

    private func deny() async throws {
        guard allowed else { return try await settle() }
        allowed = false
        await gate.end()
        if attached {
            for key in heard.order where heard.streams[key]!.isOpen {
                heard.streams[key]!.expected += [.terminated, .complete]
                heard.streams[key]!.ended = true
                heard.reached.insert("a stream ended with its session")
            }
            let live: MCPBridgeService? = lock.withLock { service }
            await live?.sessionEnded()
        }
        try await settle()
    }

    private func cancelledCall() async throws {
        guard attached, allowed else { return try await settle() }
        requests += 1
        let id = "call-\(requests)"
        try await send(["jsonrpc": "2.0", "id": id, "method": "tools/call",
                        "params": ["_meta": meta, "name": "slow", "arguments": [String: Any]()]])
        try await Task.sleep(for: .milliseconds(30))
        heard.cancelledCalls["s:" + id] = step
        try await notify("notifications/cancelled", ["requestId": id, "reason": "the oracle gave up"])
        try await settle()
    }

    private func end(_ ending: EventsBridgeOracleTests.Ending) async throws {
        guard ending == .personCloses else { return }
        let live = heard.order.filter { heard.streams[$0]!.isOpen }
        if !attached, !live.isEmpty { heard.reached.insert("the person closed it while Verbinal was away") }
        for key in live {
            heard.streams[key]!.expected += [.terminated, .complete]
            heard.streams[key]!.ended = true
        }
        await bridge.stop(Self.closing)
        // Stopped, the bridge reads its client no more: nothing to ping.
        try await settle(pinging: false)
    }

    // MARK: Talking

    private var meta: [String: Any] {
        ["io.modelcontextprotocol/protocolVersion": "2026-07-28",
         "io.modelcontextprotocol/clientInfo": ["name": "oracle", "version": "1"],
         "io.modelcontextprotocol/clientCapabilities": ["extensions": [EventsWire.extensionID: [String: Any]()]]]
    }

    private func send(_ frame: [String: Any]) async throws {
        try await client.send(try JSONSerialization.data(withJSONObject: frame))
    }

    private func notify(_ method: String, _ params: [String: Any]) async throws {
        try await send(["jsonrpc": "2.0", "method": method, "params": params])
    }

    private func request(_ method: String) async throws {
        requests += 1
        let id = "request-\(requests)"
        try await send(["jsonrpc": "2.0", "id": id, "method": method, "params": ["_meta": meta]])
        _ = try await inbox.take { ($0["id"] as? String) == id }
    }

    /// Waits until each stream has heard what it is owed so far, then for a ping's answer, and keeps what
    /// came as this step's.
    private func settle(pinging: Bool = true) async throws {
        for _ in 0..<500 {
            if owedHasArrived() { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        if pinging { try await request("ping") } else { try await Task.sleep(for: .milliseconds(30)) }
        try await Task.sleep(for: .milliseconds(3))
        collect()
    }

    private func owedHasArrived() -> Bool {
        let all = heard.frames + inbox.peek().map { Transcript.Frame(step: step, object: $0) }
        for key in heard.order {
            guard let owed = heard.streams[key], owed.cancelledAt == nil else { continue }
            let mine = all.filter { $0.subscription == key || $0.answers == key }
            if mine.compactMap(Item.init).count < owed.expected.count { return false }
            if owed.quietAway.last == step, !mine.contains(where: { $0.step == step && $0.method == EventsWire.heartbeat }) {
                return false
            }
        }
        return true
    }

    private func collect() {
        for object in inbox.drain() { heard.frames.append(Transcript.Frame(step: step, object: object)) }
    }

    private func discard() {
        let client = client, relaying = relaying, cache = cache
        let serving: [Task<Void, Never>] = lock.withLock { self.serving }
        Task {
            await client.close()
            relaying?.cancel()
            serving.forEach { $0.cancel() }
            try? FileManager.default.removeItem(at: cache)
        }
    }
}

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

// The world of EventsWireOracleTests (plan 96 O6, tier 2): what the client heard, the model of what it is owed,
// and the app's own MCPBridgeService it talks to.

// MARK: - What the client heard

/// Everything the client heard, by step, and what the model says each poll and stream is owed.
struct Transcript {
    struct Frame {
        let step: Int
        let object: [String: Any]

        var method: String? { object["method"] as? String }
        var params: [String: Any]? { object["params"] as? [String: Any] }
        /// The stream a notice names.
        var subscription: String? {
            ((params?["_meta"] as? [String: Any])?[ListSubscriptions.idKey]).flatMap(Transcript.key)
        }
        /// The request an answer answers.
        var answers: String? { method == nil ? object["id"].flatMap(Transcript.key) : nil }
        var result: [String: Any]? { object["result"] as? [String: Any] }
        var isError: Bool { object["error"] != nil }
        var errorCode: Int? { (object["error"] as? [String: Any])?["code"] as? Int }
        var errorMessage: String? { (object["error"] as? [String: Any])?["message"] as? String }
        /// A stream's answer at its end.
        var isComplete: Bool { method == nil && result?["resultType"] as? String == "complete" && result?["events"] == nil }
        var summary: String {
            if let method { return "\(method)\(params?["eventId"].map { " \($0)" } ?? "") at step \(step)" }
            return isError ? "an error \(errorCode ?? 0) at step \(step)" : "an answer at step \(step)"
        }
    }

    struct Poll {
        let key: String
        let allowed: Bool
        let owed: WireModel.PollOwed
        let fromNow: Bool
        let skippedOld: Bool
    }

    struct Stream {
        let allowedAtOpen: Bool
        var owed: WireModel.Opening
        var delivered: [UInt64] = []
        var gap: Bool
        var skippedOld: Bool
        var cancelledAt: Int?
        var quietSteps: [Int] = []
        var ends: Ends = .open
        /// Its session ended once this many events had been told.
        var endedAfterToken: UInt64?
        /// Its end must have come by now: said, or found at a read that must have happened.
        var endDue = false
        /// Gaps owed mid-stream: old events that matched, skipped.
        var liveSkips = 0
    }

    enum Ends: Equatable {
        case open
        case bySession(step: Int, said: Bool)
        case byPerson
        /// Ended unheard: cancelled, or the client hung up.
        case notHeard
    }

    var frames: [Frame] = []
    var polls: [Poll] = []
    var streams: [String: Stream] = [:]
    /// Requests that are neither: pings, discovery.
    var others: Set<String> = []
    var told: [EventsWireOracleTests.Told] = []
    var toldAt: [Date] = []
    /// The newest event's position at the end of each step.
    var headAt: [Int: UInt64] = [:]
    var hungUpAt: Int?
    /// How often the gate counted a use.
    var gateUsed = 0
    /// The heartbeat each stream asked for.
    var asked: [String: Int] = [:]

    func id(_ token: UInt64) -> String { "\(WireWorld.launch).\(token)" }
    func token(_ id: String) -> UInt64? {
        id.hasPrefix(WireWorld.launch + ".") ? UInt64(id.dropFirst(WireWorld.launch.count + 1)) : nil
    }

    static func key(_ value: Any) -> String? {
        if let text = value as? String { return "s:" + text }
        if let number = value as? NSNumber { return "i:" + number.stringValue }
        return nil
    }
}

/// What each poll and stream is owed, from the events told and the session's state alone.
struct WireModel {
    let capacity: Int
    var told: [EventsWireOracleTests.Told] = []
    var head: UInt64 { UInt64(told.count) }
    var floor: UInt64 { UInt64(max(0, told.count - capacity)) }

    enum PollOwed: Equatable {
        case page(tokens: [UInt64], cursor: UInt64, truncated: Bool, hasMore: Bool)
        case refused(Int)
        var refusalCode: Int? { if case .refused(let code) = self { return code } else { return nil } }
    }

    struct Opening: Equatable {
        var refusal: PollOwed?
        var refusalCode: Int? { refusal?.refusalCode }
        var start: UInt64 = 0
        var cursorGap = false
        var heartbeatMs = 0
        var replay: [UInt64] = []
        var replayGap = false
        var replayed: Bool { !replay.isEmpty }
    }

    /// Why `asking` is refused, when it is: the session first, then the request, its event, its arguments.
    func refusal(_ asking: EventsWireOracleTests.Asking, allowed: Bool) -> Int? {
        if !allowed { return EventsWire.Code.forbidden }
        if let most = asking.maxEvents, most < 1 { return JSONRPCErrorCode.invalidParams }
        guard EventsWireOracleTests.names.contains(asking.name) else { return EventsWire.Code.notFound }
        if case .failure = matcher(asking) { return JSONRPCErrorCode.invalidParams }
        return nil
    }

    func matcher(_ asking: EventsWireOracleTests.Asking) -> Result<@Sendable (EventsStreamOracleTests.Appended) -> Bool,
                                                                      EventsStreamOracleTests.Model.Refused> {
        EventsStreamOracleTests.Model(capacity: capacity).selection(
            EventsStreamOracleTests.Read(names: [asking.name], arguments: asking.arguments, limit: 1, cursor: .none))
    }

    /// Where a read from `cursor` starts, and whether that is a gap: nil starts from now.
    func start(_ cursor: String?) -> (start: UInt64, gap: Bool) {
        guard let cursor else { return (head, false) }
        let prefix = WireWorld.launch + "."
        if cursor.hasPrefix(prefix), let token = UInt64(cursor.dropFirst(prefix.count)), token <= head {
            return (max(token, floor), token < floor)
        }
        return (floor, true)
    }

    func matches(_ asking: EventsWireOracleTests.Asking, _ told: EventsWireOracleTests.Told) -> Bool {
        guard case .success(let match) = matcher(asking) else { return false }
        return match(told.appended)
    }

    /// Whether a matching event is skipped for its age.
    func tooOld(_ asking: EventsWireOracleTests.Asking, _ told: EventsWireOracleTests.Told) -> Bool {
        asking.maxAge && told.aged
    }

    func poll(_ asking: EventsWireOracleTests.Asking, cursor: String?, allowed: Bool) -> PollOwed {
        if let code = refusal(asking, allowed: allowed) { return .refused(code) }
        guard cursor != nil else { return .page(tokens: [], cursor: head, truncated: false, hasMore: false) }
        let (start, gap) = self.start(cursor)
        let limit = min(asking.maxEvents ?? 50, 200)
        var tokens: [UInt64] = []
        var truncated = gap
        for token in stride(from: start + 1, through: head, by: 1) where matches(asking, told[Int(token) - 1]) {
            if tooOld(asking, told[Int(token) - 1]) {
                truncated = true
            } else if tokens.count == limit {
                return .page(tokens: tokens, cursor: token - 1, truncated: truncated, hasMore: true)
            } else {
                tokens.append(token)
            }
        }
        return .page(tokens: tokens, cursor: head, truncated: truncated, hasMore: false)
    }

    func open(_ asking: EventsWireOracleTests.Asking, cursor: String?, allowed: Bool) -> Opening {
        var opening = Opening()
        if let code = refusal(asking, allowed: allowed) {
            opening.refusal = .refused(code)
            return opening
        }
        let (start, gap) = self.start(cursor)
        opening.start = start
        opening.cursorGap = gap
        opening.heartbeatMs = min(max(asking.heartbeatMs ?? WireWorld.timing.heartbeat, WireWorld.timing.heartbeats.lowerBound),
                                  WireWorld.timing.heartbeats.upperBound)
        for token in stride(from: start + 1, through: head, by: 1) where matches(asking, told[Int(token) - 1]) {
            if tooOld(asking, told[Int(token) - 1]) { opening.replayGap = true } else { opening.replay.append(token) }
        }
        return opening
    }
}

// MARK: - The world

final class WireWorld: @unchecked Sendable {
    static let launch = "0000beef"
    static let timing = EventTiming(heartbeats: 20...1_000, heartbeat: 30, nextPollMs: 2_000)
    static let why = "ENDED-BY-THE-ORACLE"
    static let closing = "CLOSED-BY-THE-ORACLE"

    /// The person's say over the session.
    actor Gate: AgentSessionGate {
        var allowed: Bool
        var why: String?
        private(set) var used = 0
        init(allowed: Bool) { self.allowed = allowed }
        func isOpen(_ session: UUID) -> Bool { used += 1; return allowed }
        func isAllowed(_ session: UUID) -> Bool { allowed }
        func endedBecause(_ session: UUID) -> String? { allowed ? nil : why }
        func allow() { allowed = true }
        func end() { allowed = false; why = WireWorld.why }
    }

    private struct Open {
        let key: String
        let rawID: Any
        let asking: EventsWireOracleTests.Asking
    }

    let history: EventsWireOracleTests.History
    let stream: AgentEventStream
    let gate: Gate
    let service: MCPBridgeService
    let client: InMemoryTransport
    let inbox: TestInbox
    private let tap: Tap
    var model: WireModel
    var heard = Transcript()
    var step = 0
    var allowed: Bool
    /// Ended unsaid: the stream finds out at its next read.
    var endedUnsaid = false
    private var open: [Open] = []
    private var requests = 0
    private var cursors: [String] = []
    private var serving: Task<Void, Never>?
    private var session = UUID()
    private let other = UUID()

    private init(_ history: EventsWireOracleTests.History) {
        self.history = history
        stream = AgentEventStream(capacity: history.capacity, launch: Self.launch)
        gate = Gate(allowed: history.allowed)
        allowed = history.allowed
        model = WireModel(capacity: history.capacity)
        let (clientEnd, appEnd) = InMemoryTransport.pair()
        client = clientEnd
        inbox = TestInbox(clientEnd)
        let tap = Tap(appEnd)
        self.tap = tap
        service = MCPBridgeService(
            router: AIToolRouter(tools: [], auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.4"),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8),
                             events: .init(stream: stream, catalogue: EventsStreamOracleTests.StreamWorld.catalogue, timing: Self.timing),
                             gate: gate))
        let service = service
        serving = Task { await service.serve(on: tap) }
    }

    /// Runs `history` and gives back what the client heard, with what each poll and stream is owed.
    static func run(_ history: EventsWireOracleTests.History) async throws -> Transcript {
        let world = WireWorld(history)
        do {
            try await world.play(history)
        } catch {
            await world.discard()
            throw error
        }
        await world.discard()
        try world.inbox.requireSound()
        return world.heard
    }

    private func play(_ history: EventsWireOracleTests.History) async throws {
        let world = self
        try await world.discover()
        for step in history.steps {
            world.step += 1
            switch step {
            case .tell(let told): try await world.tell(told)
            case .open(let asking): try await world.open(asking)
            case .poll(let asking): try await world.poll(asking)
            case .cancel(let n): try await world.cancel(n)
            case .personStops(let n): try await world.personStops(n)
            case .quiet: try await world.quiet()
            case .sessionEnds(let said): try await world.sessionEnds(said: said)
            case .allow: try await world.allow()
            }
        }
        world.step += 1
        try await world.end(history.ending)
    }

    // MARK: Steps

    private func discover() async throws {
        let answer = try await request("server/discover", [:])
        let extensions = ((answer["result"] as? [String: Any])?["capabilities"] as? [String: Any])?["extensions"] as? [String: Any]
        guard extensions?[EventsWire.extensionID] != nil else { throw WorldError.notOffered }
        session = await service.session
        try await settle()
    }

    private func tell(_ told: EventsWireOracleTests.Told) async throws {
        let at = told.aged ? Date().addingTimeInterval(-3600) : Date()
        let whose = told.session.map { $0 == 0 ? session : other }
        await stream.append(told.name, ["k": .string(told.k), "f": .bool(told.f)], session: whose, at: at)
        model.told.append(told)
        heard.told.append(told)
        heard.toldAt.append(at)
        let token = model.head
        for stream in open where model.matches(stream.asking, told) {
            switch heard.streams[stream.key]?.ends {
            case .open?:
                if model.tooOld(stream.asking, told) {
                    heard.streams[stream.key]?.gap = true
                    heard.streams[stream.key]?.skippedOld = true
                    heard.streams[stream.key]?.liveSkips += 1
                } else {
                    heard.streams[stream.key]?.delivered.append(token)
                }
            case .bySession(_, false)?:
                // The event wakes it: it finds the session ended, and sends nothing of it.
                heard.streams[stream.key]?.endDue = true
            default:
                break
            }
        }
        try await settle()
    }

    private func open(_ asking: EventsWireOracleTests.Asking) async throws {
        requests += 1
        let rawID: Any = asking.textID ? "stream-\(requests)" : 2000 + requests
        let key = Transcript.key(rawID)!
        let cursor = choose(asking.start)
        let owed = model.open(asking, cursor: cursor, allowed: allowed && !endedUnsaid)
        heard.streams[key] = Transcript.Stream(allowedAtOpen: allowed && !endedUnsaid, owed: owed, delivered: owed.replay,
                                               gap: owed.cursorGap || owed.replayGap, skippedOld: owed.replayGap)
        if owed.refusal == nil { open.append(Open(key: key, rawID: rawID, asking: asking)) }
        heard.asked[key] = asking.heartbeatMs
        try await send(["jsonrpc": "2.0", "id": rawID, "method": EventsWire.stream, "params": params(asking, cursor: cursor)])
        try await settle()
    }

    private func poll(_ asking: EventsWireOracleTests.Asking) async throws {
        let cursor = choose(asking.start)
        let owed = model.poll(asking, cursor: cursor, allowed: allowed && !endedUnsaid)
        requests += 1
        let rawID: Any = asking.textID ? "poll-\(requests)" : 2000 + requests
        let key = Transcript.key(rawID)!
        var skippedOld = false
        if case .page = owed, cursor != nil {
            let (start, _) = model.start(cursor)
            skippedOld = stride(from: start + 1, through: model.head, by: 1).contains {
                model.matches(asking, model.told[Int($0) - 1]) && model.tooOld(asking, model.told[Int($0) - 1])
            }
        }
        heard.polls.append(Transcript.Poll(key: key, allowed: allowed && !endedUnsaid, owed: owed, fromNow: cursor == nil,
                                           skippedOld: skippedOld))
        try await send(["jsonrpc": "2.0", "id": rawID, "method": EventsWire.poll, "params": params(asking, cursor: cursor)])
        _ = try await inbox.take { ($0["id"]).flatMap(Transcript.key) == key }
        try await settle()
    }

    private func cancel(_ n: Int) async throws {
        let live = open.filter { heard.streams[$0.key]?.ends == .open }
        guard n < live.count else { return try await settle() }
        let stream = live[n]
        heard.streams[stream.key]?.cancelledAt = step
        heard.streams[stream.key]?.ends = .notHeard
        try await send(["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": stream.rawID]])
        try await settle()
    }

    private func personStops(_ n: Int) async throws {
        let live = open.filter { heard.streams[$0.key]?.ends == .open }
        guard n < live.count else { return try await settle() }
        let stream = live[n]
        heard.streams[stream.key]?.ends = .byPerson
        heard.streams[stream.key]?.endDue = true
        let id: JSONRPCID = (stream.rawID as? String).map(JSONRPCID.string) ?? .int(stream.rawID as? Int ?? 0)
        await service.endStream(id, because: Self.closing)
        try await settle()
    }

    private func quiet() async throws {
        // Read before the streams owed an end are marked so: those are waited out too.
        let beat = longestHeartbeat()
        for stream in open {
            switch heard.streams[stream.key]?.ends {
            case .open?: heard.streams[stream.key]?.quietSteps.append(step)
            case .bySession(_, false)?: heard.streams[stream.key]?.endDue = true
            default: break
            }
        }
        try await Task.sleep(for: .milliseconds(beat * 2 + 20))
        try await settle()
    }

    /// The longest heartbeat of a stream that may still send, in milliseconds: open, or ended unsaid and not yet
    /// found so. None, 0.
    private func longestHeartbeat() -> Int {
        open.compactMap { heard.streams[$0.key] }.filter {
            if case .bySession(_, false) = $0.ends { return !$0.endDue }
            return $0.ends == .open
        }.map(\.owed.heartbeatMs).max() ?? 0
    }

    private func sessionEnds(said: Bool) async throws {
        guard allowed, !endedUnsaid else { return try await settle() }
        await gate.end()
        allowed = false
        endedUnsaid = !said
        for stream in open where heard.streams[stream.key]?.ends == .open {
            heard.streams[stream.key]?.ends = .bySession(step: step, said: said)
            heard.streams[stream.key]?.endedAfterToken = model.head
            heard.streams[stream.key]?.endDue = said
        }
        if said { await service.sessionEnded() }
        // A said end is sent before the app's call returns: not waited for.
        try await settle(waiting: !said)
    }

    private func allow() async throws {
        // An end found unsaid stays: in the app, asking again finds it first, and says it.
        guard !allowed, !endedUnsaid else { return try await settle() }
        await gate.allow()
        allowed = true
        try await settle()
    }

    private func end(_ ending: EventsWireOracleTests.Ending) async throws {
        if ending != .connectionCloses, endedUnsaid {
            // An end unsaid is found by a heartbeat at the latest.
            let beat = longestHeartbeat()
            for stream in open {
                if case .bySession(_, false)? = heard.streams[stream.key]?.ends { heard.streams[stream.key]?.endDue = true }
            }
            try await Task.sleep(for: .milliseconds(beat * 2 + 20))
            try await settle()
        }
        switch ending {
        case .stays:
            break
        case .personCloses:
            step += 1
            for stream in open where heard.streams[stream.key]?.ends == .open {
                heard.streams[stream.key]?.ends = .byPerson
                heard.streams[stream.key]?.endDue = true
            }
            await service.endSubscriptions(because: Self.closing)
            try await settle()
        case .connectionCloses:
            let beat = longestHeartbeat()
            for stream in open {
                switch heard.streams[stream.key]?.ends {
                case .open?: heard.streams[stream.key]?.ends = .notHeard
                case .bySession(_, false)? where heard.streams[stream.key]?.endDue == false:
                    heard.streams[stream.key]?.ends = .notHeard
                default: break
                }
            }
            collect()
            heard.hungUpAt = step
            await client.close()
            // Once the service has seen the connection gone, whatever it still tries to send is kept, though the
            // closed link could carry none of it to the client.
            await serving?.value
            tap.watch()
            try await Task.sleep(for: .milliseconds(beat * 2 + 20))
            step += 1
            for object in tap.sentSinceWatched() { heard.frames.append(Transcript.Frame(step: step, object: object)) }
            collect()
        }
        heard.gateUsed = await gate.used
    }

    // MARK: Talking

    private func choose(_ start: EventsWireOracleTests.Start) -> String? {
        switch start {
        case .now: return nil
        case .last: return cursors.last ?? stream.cursor(at: 0)
        case .stale(let n): return cursors.count > n + 1 ? cursors[cursors.count - n - 2] : cursors.last ?? stream.cursor(at: 0)
        case .foreign: return "0000dead.\(model.head)"
        case .garbage: return "nowhere"
        case .ahead: return "\(Self.launch).\(model.head + 1)"
        }
    }

    private func params(_ asking: EventsWireOracleTests.Asking, cursor: String?) -> [String: Any] {
        var params: [String: Any] = ["_meta": meta, "name": asking.name, "cursor": cursor ?? NSNull(),
                                     "arguments": asking.arguments.mapValues(Self.plain)]
        if let most = asking.maxEvents { params["maxEvents"] = most }
        if asking.maxAge { params["maxAgeMs"] = 60_000 }
        if let heartbeat = asking.heartbeatMs { params["heartbeatMs"] = heartbeat }
        return params
    }

    private static func plain(_ value: JSONValue) -> Any {
        switch value {
        case .string(let text): return text
        case .bool(let flag): return flag
        case .int(let number): return number
        case .double(let number): return number
        case .null: return NSNull()
        case .array(let items): return items.map(plain)
        case .object(let fields): return fields.mapValues(plain)
        }
    }

    private var meta: [String: Any] { modernMeta(client: "oracle", capabilities: eventsCapability) }

    private func send(_ frame: [String: Any]) async throws {
        try await client.send(try JSONSerialization.data(withJSONObject: frame))
    }

    private func request(_ method: String, _ params: [String: Any]) async throws -> [String: Any] {
        requests += 1
        let id = "request-\(requests)"
        heard.others.insert("s:" + id)
        var params = params
        params["_meta"] = meta
        try await send(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
        return try await inbox.take { ($0["id"] as? String) == id }
    }

    /// Waits until each open stream has heard what it is owed so far, then for a ping's answer: what
    /// the step caused has arrived, and is kept as this step's.
    private func settle(waiting: Bool = true) async throws {
        for _ in 0..<(waiting ? 400 : 0) {
            if owedHasArrived() { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        _ = try await request("ping", [:])
        try await Task.sleep(for: .milliseconds(3))
        collect()
    }

    private func owedHasArrived() -> Bool {
        let frames = inbox.peek()
        for stream in open {
            guard let state = heard.streams[stream.key] else { continue }
            // This step's, not yet kept.
            let new = frames.filter { ($0["params"] as? [String: Any]).flatMap {
                ($0["_meta"] as? [String: Any])?[ListSubscriptions.idKey] }.flatMap(Transcript.key) == stream.key }
            let mine = heard.frames.filter { $0.subscription == stream.key }.map(\.object) + new
            func count(_ method: String) -> Int { mine.filter { $0["method"] as? String == method }.count }
            if mine.isEmpty { return false }
            if state.ends == .notHeard { continue }
            if count(EventsWire.event) < state.delivered.count { return false }
            if state.endDue, count(EventsWire.terminated) == 0 { return false }
            let gaps = mine.dropFirst().filter {
                $0["method"] as? String == EventsWire.active && ($0["params"] as? [String: Any])?["truncated"] as? Bool == true
            }.count
            if gaps < state.liveSkips { return false }
            if state.ends == .open, state.quietSteps.last == step,
               !new.contains(where: { $0["method"] as? String == EventsWire.heartbeat }) { return false }
        }
        return true
    }

    private func collect() {
        for object in inbox.drain() {
            if let cursor = Self.cursor(in: object) { cursors.append(cursor) }
            heard.frames.append(Transcript.Frame(step: step, object: object))
        }
        heard.headAt[step] = model.head
    }

    /// The cursor a frame gives the client: a poll's, or a notice's.
    private static func cursor(in object: [String: Any]) -> String? {
        if let result = object["result"] as? [String: Any], let cursor = result["cursor"] as? String { return cursor }
        if let params = object["params"] as? [String: Any], let cursor = params["cursor"] as? String { return cursor }
        return nil
    }

    enum WorldError: Error { case notOffered }

    private func discard() async {
        await client.close()
        serving?.cancel()
        await serving?.value
        await inbox.stop()
    }

    /// The service's end of the link: what it sends once watched is kept, delivered or not.
    private final class Tap: MCPTransport, @unchecked Sendable {
        private let inner: InMemoryTransport
        private let lock = NSLock()
        private var watching = false
        private var sent: [[String: Any]] = []

        init(_ inner: InMemoryTransport) { self.inner = inner }

        var incoming: AsyncThrowingStream<Data, Error> { inner.incoming }

        func send(_ payload: Data) async throws {
            lock.withLock {
                guard watching else { return }
                sent.append((try? JSONSerialization.jsonObject(with: payload)) as? [String: Any] ?? [:])
            }
            try await inner.send(payload)
        }

        func close() async { await inner.close() }
        func watch() { lock.withLock { watching = true } }
        func sentSinceWatched() -> [[String: Any]] { lock.withLock { sent } }
    }
}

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

/// Plan 96 O6, tier 3: streams of events through the bridge (`Verbinal mcp`), which outlives Verbinal.
/// A client on 2026-07-28 talks to the real `ResilientBridge`; it reaches the app's real
/// `MCPBridgeService`, with the real stream, small, and a catalogue. Verbinal quits and starts again
/// (another launch, its stream new), or the bridge loses its link while Verbinal runs on (the same
/// stream, still told events); the person may end the session or close the connection. What the client
/// heard on each stream is held to what the model says it is owed. The world is in `EventsBridgeWorld.swift`.
final class EventsBridgeOracleTests: XCTestCase {

    // MARK: Histories

    /// An event told: its name, its field `k`, and whose work it was.
    struct Told: Equatable, CustomStringConvertible {
        let name: String
        let k: String
        /// 0: the client's session; 1: another's; nil: the person's or the app's.
        let session: Int?

        var appended: EventsStreamOracleTests.Appended { .init(name: name, k: k, f: false, session: session) }
        var description: String {
            "\(name)(k \(k)\(session.map { $0 == 0 ? ", mine" : ", another's" } ?? ""))"
        }
    }

    /// A stream asked for, from now: one event, maybe its `k`.
    struct Asking: Equatable, CustomStringConvertible {
        let name: String
        var k: String?
        var textID = false
        var heartbeatMs: Int?

        /// Told by the bridge alone, kept nowhere in Verbinal.
        var isTheBridges: Bool { EventsWire.bridgeEvents.contains(name) }
        var description: String {
            var parts = [name]
            if let k { parts.append("k \(k)") }
            if let heartbeatMs { parts.append("heartbeat \(heartbeatMs) ms") }
            if textID { parts.append("a text id") }
            return "a stream of " + parts.joined(separator: ", ")
        }
    }

    enum Step: Equatable, CustomStringConvertible {
        case tell(Told)
        case open(Asking)
        /// The client cancels its `n`th stream still open.
        case cancel(Int)
        /// Verbinal quits.
        case quit
        /// Verbinal starts: another launch, its stream new.
        case launch
        /// The bridge loses its link to Verbinal, which runs on.
        case drop
        /// The bridge can reach Verbinal again.
        case relink
        /// Nothing happens for longer than a heartbeat.
        case quiet
        /// The person ends the session.
        case deny
        /// The client calls a slow tool, and cancels the call before its answer.
        case cancelledCall

        var description: String {
            switch self {
            case .tell(let told): return "tell \(told)"
            case .open(let asking): return "open \(asking)"
            case .cancel(let n): return "cancel stream \(n)"
            case .quit: return "Verbinal quits"
            case .launch: return "Verbinal starts"
            case .drop: return "the link drops"
            case .relink: return "the link is back"
            case .quiet: return "quiet"
            case .deny: return "the person ends the session"
            case .cancelledCall: return "a call, cancelled"
            }
        }
    }

    enum Ending: Equatable, CustomStringConvertible {
        case stays
        /// The person closes the connection, at the bridge.
        case personCloses

        var description: String { self == .stays ? "stays" : "the person closes the connection" }
    }

    struct History: CustomStringConvertible {
        var capacity: Int
        var steps: [Step]
        var ending: Ending = .stays

        var description: String {
            "keeping \(capacity): " + steps.map(\.description).joined(separator: "; ") + "; then it \(ending)"
        }
    }

    /// Where Verbinal is, for the generator: each step made only where it can happen.
    struct Where {
        var running = true
        var reachable = true
        var denied = false
        var streams = 0
    }

    static let names = ["a.one", "a.two", "b.one", EventsWire.closedEvent, EventsWire.backEvent]

    static let told: Gen<Told> = Gen.element(of: ["a.one", "a.two", "b.one"]).flatMap { name in
        Gen.element(of: ["x", "y"]).flatMap { k in
            Gen<Int?>.element(of: [0, 1, nil]).map { Told(name: name, k: k, session: $0) }
        }
    }

    static let asking: Gen<Asking> = Gen.element(of: names).flatMap { name in
        Gen<String?>.weighted([(2, .constant(nil)), (1, .element(of: ["x", "y"]))]).flatMap { k in
            Gen.element(of: [false, true]).flatMap { textID in
                Gen<Int?>.weighted([(3, .constant(nil)), (1, .constant(45))]).map { heartbeat in
                    Asking(name: name, k: EventsWire.bridgeEvents.contains(name) ? nil : k, textID: textID,
                           heartbeatMs: heartbeat)
                }
            }
        }
    }

    static func step(_ now: Where) -> Gen<Step> {
        var choices: [(weight: Int, gen: Gen<Step>)] = [(3, asking.map(Step.open)), (1, .constant(.quiet))]
        if now.running {
            choices += [(5, told.map(Step.tell)), (2, .constant(.quit))]
        } else {
            choices.append((4, .constant(.launch)))
        }
        if now.running, now.reachable { choices += [(2, .constant(.drop)), (1, .constant(.cancelledCall))] }
        if now.running, !now.reachable { choices.append((4, .constant(.relink))) }
        if now.streams > 0 { choices.append((1, Gen.int(0...(now.streams - 1)).map(Step.cancel))) }
        if !now.denied { choices.append((1, .constant(.deny))) }
        return .weighted(choices)
    }

    static func apply(_ now: inout Where, _ step: Step) {
        switch step {
        case .open: now.streams += 1
        case .cancel: now.streams = max(0, now.streams - 1)
        case .quit: now.running = false; now.reachable = true
        case .launch: now.running = true; now.reachable = true
        case .drop: now.reachable = false
        case .relink: now.reachable = true
        case .deny: now.denied = true
        case .tell, .quiet, .cancelledCall: break
        }
    }

    static let histories: Gen<History> = Gen.int(4...8).flatMap { capacity in
        Gen<[Step]>.history(1...14, from: Where(), step: step, apply: apply).flatMap { steps in
            Gen.element(of: [Ending.stays, .personCloses]).map { History(capacity: capacity, steps: steps, ending: $0) }
        }
    }

    static let cases: [OracleCase<History>] = [
        OracleCase("Verbinal quits and starts again: closed, back, and what the new Verbinal tells",
                   History(capacity: 6, steps: [
                    .open(Asking(name: "b.one")), .open(Asking(name: EventsWire.closedEvent, textID: true)),
                    .open(Asking(name: EventsWire.backEvent)), .tell(Told(name: "b.one", k: "x", session: nil)),
                    .quit, .quiet, .launch, .tell(Told(name: "b.one", k: "y", session: 0))]),
                   reaches: ["a stream resumed in another launch", "verbinal.closed told", "verbinal.back told",
                             "a heartbeat while Verbinal is away"]),
        OracleCase("a lost link: what came meanwhile, once and in order",
                   History(capacity: 8, steps: [
                    .open(Asking(name: "a.one", k: "x")), .tell(Told(name: "a.one", k: "x", session: 0)), .drop,
                    .tell(Told(name: "a.one", k: "x", session: 0)), .tell(Told(name: "b.one", k: "x", session: nil)),
                    .tell(Told(name: "a.one", k: "y", session: 0)), .relink,
                    .tell(Told(name: "a.one", k: "x", session: 0))]),
                   reaches: ["a lost link resumed, nothing lost"]),
        OracleCase("a lost link while more came than Verbinal keeps",
                   History(capacity: 4, steps: [
                    .open(Asking(name: "b.one")), .tell(Told(name: "b.one", k: "x", session: nil)), .drop,
                    .tell(Told(name: "b.one", k: "x", session: nil)), .tell(Told(name: "a.two", k: "y", session: nil)),
                    .tell(Told(name: "a.two", k: "y", session: nil)), .tell(Told(name: "a.two", k: "x", session: nil)),
                    .tell(Told(name: "b.one", k: "y", session: nil)), .tell(Told(name: "a.two", k: "x", session: nil)),
                    .relink]),
                   reaches: ["a lost link told truncated"]),
        OracleCase("streams opened while Verbinal is closed",
                   History(capacity: 6, steps: [
                    .quit, .open(Asking(name: "b.one")), .open(Asking(name: EventsWire.backEvent, textID: true)),
                    .quiet, .launch, .tell(Told(name: "b.one", k: "x", session: nil))]),
                   reaches: ["a stream the bridge confirmed, resumed"]),
        OracleCase("the session ends while Verbinal is away",
                   History(capacity: 6, steps: [
                    .open(Asking(name: "b.one")), .open(Asking(name: EventsWire.backEvent)), .quit, .deny, .launch,
                    .tell(Told(name: "b.one", k: "x", session: nil))]),
                   reaches: ["a stream ended at Verbinal's return"]),
        OracleCase("the session ends while Verbinal runs",
                   History(capacity: 6, steps: [
                    .open(Asking(name: "b.one")), .deny, .tell(Told(name: "b.one", k: "x", session: nil)),
                    .open(Asking(name: "b.one"))]),
                   reaches: ["a stream ended with its session", "a stream refused"]),
        OracleCase("a cancelled call, then Verbinal quits",
                   History(capacity: 6, steps: [.cancelledCall, .quit, .launch]),
                   reaches: ["a cancelled call, then Verbinal gone"]),
        OracleCase("a stream cancelled while Verbinal is away",
                   History(capacity: 6, steps: [
                    .open(Asking(name: "b.one")), .open(Asking(name: "b.one", textID: true)), .quit, .cancel(0), .launch,
                    .tell(Told(name: "b.one", k: "x", session: nil))]),
                   reaches: ["a stream cancelled while Verbinal is away"]),
        OracleCase("the person closes the connection while Verbinal is away",
                   History(capacity: 6, steps: [.open(Asking(name: "b.one")), .open(Asking(name: EventsWire.closedEvent)), .quit],
                           ending: .personCloses),
                   reaches: ["the person closed it while Verbinal was away"]),
    ]

    // MARK: Laws

    static let e1 = OracleLaw(
        "E1",
        "A subscription's first message is its confirmation; every later one carries its id; nothing is sent after it ends.",
        authority: "Plan 96 E1, the person, 2026-12-16 (D9). The Events extension (SEP-3415), Push-Based Delivery and "
            + "Cancellation. Here, through the bridge, which outlives Verbinal; and a call cancelled is never answered "
            + "(MCP 2026-07-28, Cancellation: the receiver \"SHOULD NOT send a response for the cancelled request\").",
        limits: ["Tier 3: the bridge, with Verbinal quitting, starting, and its link lost while it runs."])

    static let e3 = OracleLaw(
        "E3",
        "Resumed with its cursor, across the bridge's reconnection to a restarted app, a subscription gets every "
            + "matching event once and in order, or is told truncated: true.",
        authority: "Plan 96 E3, the person, 2026-12-16 (D9). The Events extension (SEP-3415), Cursor Lifecycle: "
            + "truncated is the single gap signal.",
        limits: ["A stream resumed in another launch is told truncated: true, though nothing was missed: neither the "
                 + "bridge nor the new Verbinal can know what the old one told as it quit.",
                 "A stream the bridge confirmed while Verbinal was away starts at Verbinal's return, told truncated: true; "
                 + "the events before are not replayed, since some came before the stream was asked for.",
                 "verbinal.closed and verbinal.back are the bridge's: told once at each loss and each return, never truncated.",
                 "While Verbinal is away the bridge beats for every stream, at the cursor it was told last."])

    static let e6 = OracleLaw(
        "E6",
        "Events reach only subscriptions of an approved session, and stop when it ends.",
        authority: "Plan 96 E6, the person, 2026-12-16 (D9). The Events extension (SEP-3415), Subscription Termination.",
        limits: ["A session that ends while Verbinal is away is found when it is back: each stream ends then, "
                 + "terminated, and verbinal.back is not told."])

    // MARK: Runs

    func testE1ThroughTheBridgeAStreamIsConfirmedFirstAndSilentOnceEnded() async {
        await Oracle.run(Self.e1, in: self, histories: Self.histories, cases: Self.cases, runs: 50, shrinkBudget: 60,
                         describe: \.description) { history, context in
            let heard = try await BridgeWorld.run(history)
            Self.reached(heard, context)
            try Self.checkE1(heard)
        }
    }

    func testE3AStreamGetsEveryEventOnceAcrossVerbinalsRestartsOrIsToldItMissedSome() async {
        await Oracle.run(Self.e3, in: self, histories: Self.histories, cases: Self.cases, runs: 50, shrinkBudget: 60,
                         describe: \.description) { history, context in
            let heard = try await BridgeWorld.run(history)
            Self.reached(heard, context)
            try Self.checkE3(heard)
        }
    }

    func testE6AStreamEndsWithItsSessionThoughVerbinalWasAway() async {
        await Oracle.run(Self.e6, in: self, histories: Self.histories, cases: Self.cases, runs: 50, shrinkBudget: 60,
                         describe: \.description) { history, context in
            let heard = try await BridgeWorld.run(history)
            Self.reached(heard, context)
            try Self.checkE6(heard)
        }
    }

    static func reached(_ heard: BridgeWorld.Heard, _ context: OracleContext) {
        for situation in heard.reached { context.reach(situation) }
    }

    // MARK: Checks

    /// What a stream was told, in order: its frames, but heartbeats.
    enum Item: Equatable, CustomStringConvertible {
        /// nil: either is right.
        case active(truncated: Bool?)
        case event(String)
        case closed
        case back
        case terminated
        case complete
        case refused(Int)

        var isEvent: Bool {
            switch self {
            case .event, .closed, .back: return true
            default: return false
            }
        }

        func fits(_ heard: Item) -> Bool {
            if case .active(nil) = self, case .active = heard { return true }
            return self == heard
        }

        var description: String {
            switch self {
            case .active(let truncated): return truncated.map { "active\($0 ? " truncated" : "")" } ?? "active, truncated or not"
            case .event(let id): return "event \(id)"
            case .closed: return "verbinal.closed"
            case .back: return "verbinal.back"
            case .terminated: return "terminated"
            case .complete: return "its answer"
            case .refused(let code): return "refused \(code)"
            }
        }

        init?(_ frame: Transcript.Frame) {
            switch frame.method {
            case EventsWire.active?: self = .active(truncated: frame.params?["truncated"] as? Bool ?? false)
            case EventsWire.event?:
                switch frame.params?["name"] as? String {
                case EventsWire.closedEvent?: self = .closed
                case EventsWire.backEvent?: self = .back
                default: self = .event(frame.params?["eventId"] as? String ?? "?")
                }
            case EventsWire.terminated?: self = .terminated
            case EventsWire.heartbeat?: return nil
            case nil where frame.isError: self = .refused(frame.errorCode ?? 0)
            case nil: self = .complete
            default: return nil
            }
        }
    }

    static func frames(of key: String, _ heard: BridgeWorld.Heard) -> [Transcript.Frame] {
        heard.frames.filter { $0.subscription == key || $0.answers == key }
    }

    static func items(of key: String, _ heard: BridgeWorld.Heard) -> [Item] {
        frames(of: key, heard).compactMap(Item.init)
    }

    static func checkE1(_ heard: BridgeWorld.Heard) throws {
        for key in heard.order {
            guard let stream = heard.streams[key] else { continue }
            let frames = frames(of: key, heard)
            guard let first = frames.first else {
                // Cancelled or not, it was answered before the step that opened it was over.
                try Oracle.require(false, "A stream is confirmed, or refused", observed: "nothing for \(key)")
                continue
            }
            try Oracle.require(first.method == EventsWire.active || first.isError,
                               "A stream's first message is its confirmation, or its refusal", observed: first.summary)
            if let last = frames.lastIndex(where: { $0.method == nil }) {
                try Oracle.require(last == frames.count - 1, "Nothing comes after a stream's answer",
                                   observed: frames[(last + 1)...].map(\.summary).joined(separator: ", "))
            }
            if let ended = frames.firstIndex(where: { $0.method == EventsWire.terminated }) {
                let after = frames[(ended + 1)...]
                try Oracle.require(after.count == 1 && after.first?.isComplete == true,
                                   "An ended stream is answered, then silent", observed: frames.map(\.summary).joined(separator: ", "))
            }
            if let cancelled = stream.cancelledAt {
                let after = frames.filter { $0.step > cancelled }
                try Oracle.require(after.isEmpty, "Nothing comes for a stream after its cancel",
                                   observed: after.map(\.summary).joined(separator: ", "))
            }
            if !stream.ended, stream.cancelledAt == nil {
                try Oracle.require(!frames.contains { $0.method == nil || $0.method == EventsWire.terminated },
                                   "A stream still open is not ended", observed: frames.map(\.summary).joined(separator: ", "))
            }
        }
        for (call, cancelled) in heard.cancelledCalls.sorted(by: { $0.key < $1.key }) {
            let answers = heard.frames.filter { $0.answers == call && $0.step >= cancelled }
            try Oracle.require(answers.isEmpty, "A call the client cancelled is never answered",
                               observed: answers.map(\.summary).joined(separator: ", "))
        }
    }

    static func checkE3(_ heard: BridgeWorld.Heard) throws {
        for key in heard.order {
            guard let stream = heard.streams[key] else { continue }
            let owed = stream.expected.filter { if case .active = $0 { return true } else { return $0.isEvent } }
            let told = items(of: key, heard).filter { if case .active = $0 { return true } else { return $0.isEvent } }
            let fits = owed.count == told.count && zip(owed, told).allSatisfy { $0.fits($1) }
            try Oracle.require(fits, "Each event that matches, once and in order; each restart, and each gap, told truncated",
                               observed: "\(stream.asking): owed \(owed), told \(told)")
            // While Verbinal is away, the bridge beats at the cursor it told last.
            let frames = frames(of: key, heard)
            for quiet in stream.quietAway {
                let before = frames.filter { $0.step < quiet || ($0.step == quiet && $0.method != EventsWire.heartbeat) }
                let last = before.last { $0.params?["cursor"] is String }?.params?["cursor"] as? String
                let beats = frames.filter { $0.step == quiet && $0.method == EventsWire.heartbeat }
                try Oracle.require(!beats.isEmpty && beats.allSatisfy { $0.params?["cursor"] as? String == last },
                                   "While Verbinal is away, a heartbeat at the cursor the stream was told last",
                                   observed: "\(stream.asking) at step \(quiet): \(beats.map { $0.params?["cursor"] ?? "none" }) after \(last ?? "none")")
            }
        }
    }

    static func checkE6(_ heard: BridgeWorld.Heard) throws {
        for key in heard.order {
            guard let stream = heard.streams[key] else { continue }
            let told = items(of: key, heard)
            if let refusal = stream.expected.first, case .refused = refusal {
                try Oracle.check(told, [refusal], "A stream asked for after the session ended is refused")
                continue
            }
            guard let endedAt = stream.expected.firstIndex(of: .terminated) else { continue }
            // Up to its end, its events; then the end, and nothing.
            let owedEnd = Array(stream.expected[endedAt...])
            let toldEnd = told.firstIndex(of: .terminated).map { Array(told[$0...]) } ?? []
            try Oracle.check(toldEnd, owedEnd, "A stream ends with its session, told so, and is told nothing after")
            let before = told.prefix { $0 != .terminated }.filter(\.isEvent)
            let owedBefore = stream.expected[..<endedAt].filter(\.isEvent)
            try Oracle.check(before, Array(owedBefore), "Nothing reaches a stream once its session ended")
        }
    }

    // MARK: Calibration

    /// The checks reject what a wrong bridge would tell: an event twice, one missing, a restart untold,
    /// a frame after a cancel, an event after the session ended, an answer to a cancelled call.
    func testTheChecksRejectWrongAnswers() throws {
        func frame(_ step: Int, _ object: [String: Any]) -> Transcript.Frame { Transcript.Frame(step: step, object: object) }
        func notice(_ method: String, _ params: [String: Any], _ step: Int = 1) -> Transcript.Frame {
            var params = params
            params["_meta"] = [ListSubscriptions.idKey: "s"]
            return frame(step, ["jsonrpc": "2.0", "method": method, "params": params])
        }
        let active = notice(EventsWire.active, ["cursor": "L.0", "truncated": false, "heartbeatMs": 30])
        let one = notice(EventsWire.event, ["eventId": "L.1", "name": "b.one", "cursor": "L.1"])
        let resumed = notice(EventsWire.active, ["cursor": "M.0", "truncated": true, "heartbeatMs": 30], 3)
        var heard = BridgeWorld.Heard()
        heard.order = ["s:s"]
        var stream = BridgeWorld.Stream(key: "s:s", asking: Asking(name: "b.one"))
        stream.expected = [.active(truncated: false), .event("L.1"), .active(truncated: true)]
        heard.streams["s:s"] = stream

        heard.frames = [active, one, resumed]
        XCTAssertNoThrow(try Self.checkE3(heard), "the right transcript")
        heard.frames = [active, one, one, resumed]
        XCTAssertNotNil(Oracle.rejection { try Self.checkE3(heard) }, "an event twice")
        heard.frames = [active, resumed]
        XCTAssertNotNil(Oracle.rejection { try Self.checkE3(heard) }, "an event missing")
        heard.frames = [active, one, notice(EventsWire.active, ["cursor": "M.0", "truncated": false, "heartbeatMs": 30], 3)]
        XCTAssertNotNil(Oracle.rejection { try Self.checkE3(heard) }, "a restart untold")

        heard.frames = [active, one, resumed]
        heard.streams["s:s"]?.quietAway = [2]
        XCTAssertNotNil(Oracle.rejection { try Self.checkE3(heard) }, "no heartbeat while away")
        heard.frames = [active, one, notice(EventsWire.heartbeat, ["cursor": "L.0"], 2), resumed]
        XCTAssertNotNil(Oracle.rejection { try Self.checkE3(heard) }, "a heartbeat at a cursor not the last")
        heard.frames = [active, one, notice(EventsWire.heartbeat, ["cursor": "L.1"], 2), resumed]
        XCTAssertNoThrow(try Self.checkE3(heard), "a heartbeat at the last cursor")
        heard.streams["s:s"]?.quietAway = []

        heard.streams["s:s"]?.cancelledAt = 2
        heard.frames = [active, one, resumed]
        XCTAssertNotNil(Oracle.rejection { try Self.checkE1(heard) }, "a frame after the cancel")
        heard.frames = [one, active]
        heard.streams["s:s"]?.cancelledAt = nil
        XCTAssertNotNil(Oracle.rejection { try Self.checkE1(heard) }, "an event before the confirmation")

        heard.streams["s:s"]?.expected = [.active(truncated: false), .terminated, .complete]
        heard.streams["s:s"]?.ended = true
        let ended = notice(EventsWire.terminated, ["error": ["code": EventsWire.Code.forbidden]], 2)
        let answer = frame(2, ["jsonrpc": "2.0", "id": "s", "result": ["resultType": "complete"]])
        heard.frames = [active, ended, answer]
        XCTAssertNoThrow(try Self.checkE6(heard))
        XCTAssertNoThrow(try Self.checkE1(heard))
        heard.frames = []
        XCTAssertNotNil(Oracle.rejection { try Self.checkE1(heard) }, "a stream never confirmed")
        heard.frames = [active, ended]
        XCTAssertNotNil(Oracle.rejection { try Self.checkE1(heard) }, "an ended stream never answered")
        heard.frames = [active, ended, answer, answer]
        XCTAssertNotNil(Oracle.rejection { try Self.checkE1(heard) }, "an ended stream answered twice")
        heard.frames = [active, one, ended, answer]
        XCTAssertNotNil(Oracle.rejection { try Self.checkE6(heard) }, "an event after the session ended")
        heard.frames = [active, ended, answer, one]
        XCTAssertNotNil(Oracle.rejection { try Self.checkE1(heard) }, "an event after the answer")

        heard.frames = [frame(3, ["jsonrpc": "2.0", "id": "call-1", "error": ["code": -32000, "message": "closed"]])]
        heard.cancelledCalls = ["s:call-1": 2]
        heard.order = []
        XCTAssertNotNil(Oracle.rejection { try Self.checkE1(heard) }, "an answer to a cancelled call")
    }
}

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

/// Plan 96 O6, tier 2: the Events extension over MCP. A client on 2026-07-28 polls and opens streams
/// of events at the app's own `MCPBridgeService`, and cancels them, while events come, its session is
/// allowed and ends, and the person closes the connection. The world is the real service, the real
/// `AgentEventStream` (small enough that events fall out of it) and a catalogue, with a gate the world
/// opens and closes; what the client heard is held to a model of what each poll and stream is owed.
final class EventsWireOracleTests: XCTestCase {

    // MARK: Histories

    /// An event told: of which name, its field `k`, its flag `f`, whose work it was, and whether it
    /// happened an hour ago.
    struct Told: Equatable, CustomStringConvertible {
        let name: String
        let k: String
        let f: Bool
        /// 0: the client's session; 1: another's; nil: the person's or the app's.
        let session: Int?
        var aged = false

        var appended: EventsStreamOracleTests.Appended { .init(name: name, k: k, f: f, session: session) }
        var description: String {
            "\(name)(k \(k)\(f ? ", f" : "")\(session.map { $0 == 0 ? ", mine" : ", another's" } ?? "")\(aged ? ", an hour ago" : ""))"
        }
    }

    enum Start: Equatable, CustomStringConvertible {
        /// null: from now.
        case now
        /// The cursor the client got last, from any answer or notice.
        case last
        /// The cursor the client got `n` cursors before the last.
        case stale(Int)
        case foreign
        case garbage
        /// This launch's, past the newest event.
        case ahead

        var description: String {
            switch self {
            case .now: return "from now"
            case .last: return "from its last cursor"
            case .stale(let n): return "from the cursor \(n + 1) before its last"
            case .foreign: return "from another launch's cursor"
            case .garbage: return "from a cursor that is none"
            case .ahead: return "from past the newest event"
            }
        }
    }

    struct Asking: Equatable, CustomStringConvertible {
        let name: String
        var arguments: [String: JSONValue] = [:]
        var start: Start = .now
        var maxEvents: Int?
        /// maxAgeMs of a minute.
        var maxAge = false
        var heartbeatMs: Int?
        /// The request's id a text, not a number.
        var textID = false

        var description: String {
            let given = arguments.keys.sorted().map { key -> String in
                switch arguments[key]! {
                case .string(let text): return "\(key) \(text)"
                case .bool(let on): return "\(key) \(on)"
                default: return key
                }
            }
            var parts = [name] + (given.isEmpty ? [] : ["[\(given.joined(separator: ", "))]"]) + [start.description]
            if let maxEvents { parts.append("\(maxEvents) at most") }
            if maxAge { parts.append("none older than a minute") }
            if let heartbeatMs { parts.append("heartbeat \(heartbeatMs) ms") }
            if textID { parts.append("a text id") }
            return parts.joined(separator: ", ")
        }
    }

    enum Step: Equatable, CustomStringConvertible {
        case tell(Told)
        case open(Asking)
        case poll(Asking)
        /// Cancels the `n`th stream open now, as the client counts them.
        case cancel(Int)
        /// The person stops the `n`th stream open now, in Connected Assistants (D4).
        case personStops(Int)
        /// Nothing happens for longer than a heartbeat.
        case quiet
        /// The session ends; `said`: the app says so at once, as when the person ends it.
        case sessionEnds(said: Bool)
        case allow

        var description: String {
            switch self {
            case .tell(let told): return "tell \(told)"
            case .open(let asking): return "open \(asking)"
            case .poll(let asking): return "poll \(asking)"
            case .cancel(let n): return "cancel stream \(n)"
            case .personStops(let n): return "the person stops stream \(n)"
            case .quiet: return "quiet"
            case .sessionEnds(let said): return said ? "the session ends" : "the session ends, unsaid"
            case .allow: return "the person allows the session"
            }
        }
    }

    enum Ending: Equatable, CustomStringConvertible {
        case stays, personCloses, connectionCloses
        var description: String {
            switch self {
            case .stays: return "the connection stays"
            case .personCloses: return "the person closes the connection"
            case .connectionCloses: return "the client hangs up"
            }
        }
    }

    struct History: CustomStringConvertible {
        let capacity: Int
        let allowed: Bool
        let steps: [Step]
        var ending: Ending = .stays
        var description: String {
            "keeping \(capacity), \(allowed ? "allowed" : "not allowed yet"): "
                + steps.map(\.description).joined(separator: "; ") + "; \(ending)"
        }
    }

    static let names = EventsStreamOracleTests.names

    static let told: Gen<Told> = Gen<String>.element(of: names).flatMap { name in
        Gen<String>.element(of: ["x", "y"]).flatMap { k in
            Gen<Bool>.bool.flatMap { f in
                Gen<Int?>.element(of: [0, 0, 1, nil]).flatMap { session in
                    Gen<Bool>.weighted([(5, .constant(false)), (1, .constant(true))]).map {
                        Told(name: name, k: k, f: f, session: session, aged: $0)
                    }
                }
            }
        }
    }

    static let asking: Gen<Asking> = {
        let name = Gen<String>.weighted([(8, .element(of: names)), (1, .constant("a.*")), (1, .constant("c.one"))])
        let k = Gen<JSONValue?>.element(of: [nil, nil, .string("x"), .string("y"), .string("z"), .bool(true)])
        let mine = Gen<JSONValue?>.element(of: [nil, nil, .bool(true), .bool(false), .string("yes")])
        let f = Gen<JSONValue?>.element(of: [nil, nil, .bool(true)])
        let start = Gen<Start>.weighted([(3, .constant(.now)), (5, .constant(.last)), (1, Gen<Int>.int(0...3).map(Start.stale)),
                                         (1, .constant(.foreign)), (1, .constant(.garbage)), (1, .constant(.ahead))])
        let most = Gen<Int?>.weighted([(5, .constant(nil)), (2, .element(of: [1, 2])), (1, .element(of: [0, 500]))])
        let heartbeat = Gen<Int?>.weighted([(4, .constant(nil)), (1, .element(of: [5, 45]))])
        return name.flatMap { name in k.flatMap { k in mine.flatMap { mine in f.flatMap { f in
            start.flatMap { start in most.flatMap { most in heartbeat.flatMap { heartbeat in
                Gen<Bool>.weighted([(4, .constant(false)), (1, .constant(true))]).flatMap { maxAge in
                    Gen<Bool>.bool.map { textID in
                        var arguments: [String: JSONValue] = [:]
                        arguments["k"] = k
                        arguments["mine"] = mine
                        arguments["f"] = f
                        return Asking(name: name, arguments: arguments, start: start, maxEvents: most, maxAge: maxAge,
                                      heartbeatMs: heartbeat, textID: textID)
                    }
                }
            } } }
        } } } }
    }()

    static let histories: Gen<History> = Gen<Int>.int(2...6).flatMap { capacity in
        Gen<Bool>.weighted([(5, .constant(true)), (1, .constant(false))]).flatMap { allowed in
            Gen<Step>.weighted([(6, told.map(Step.tell)), (3, asking.map(Step.open)), (2, asking.map(Step.poll)),
                                (1, Gen<Int>.int(0...2).map(Step.cancel)), (1, Gen<Int>.int(0...1).map(Step.personStops)),
                                (1, .constant(.quiet)),
                                (1, Gen<Bool>.bool.map { Step.sessionEnds(said: $0) }), (1, .constant(.allow))])
                .array(1...16).flatMap { steps in
                    Gen<Ending>.element(of: [.stays, .stays, .personCloses, .connectionCloses]).map {
                        History(capacity: capacity, allowed: allowed, steps: steps, ending: $0)
                    }
                }
        }
    }

    // MARK: The laws

    static let e1 = OracleLaw(
        "E1",
        "A subscription's first message is its confirmation; every later one carries its id; nothing is sent after it ends.",
        authority: "Plan 96 E1, the person, 2026-12-16 (D9). The Events extension (SEP-3415), Push-Based Delivery: "
            + "\"a confirmation notification comes first, every notification carries the subscription ID in _meta\"; "
            + "Cancellation: \"the server MUST stop delivering events\"; Event delivery: an invalid subscription is "
            + "answered with an error and no stream is opened.",
        limits: ["Tier 2: events/stream at the app, one connection, no bridge (tier 3 holds streams across restarts).",
                 "A cancel takes hold when the app reads it: a frame already on its way may still arrive.",
                 "A refused stream is answered with its error alone."])

    static let e2 = OracleLaw(
        "E2",
        "A subscriber gets exactly the events that match its name and arguments: none missing, none extra.",
        authority: "Plan 96 E2, the person, 2026-12-16 (D9). The Events extension (SEP-3415): Poll-Based Delivery "
            + "(\"null = start from now\", maxEvents, hasMore, nextPollMs) and Cursor Lifecycle (truncated is the single "
            + "gap signal; maxAgeMs bounds replay, \"the server SHOULD set truncated: true\").",
        limits: ["Tier 2: events/poll and events/stream, one launch of Verbinal.",
                 "An event's name is one type's, exactly: a family or an unknown name is NotFound.",
                 "A gap is told when the cursor is older than what is kept (E3's), or an event that matches is older "
                    + "than maxAgeMs; a stream tells it in any of its actives."])

    static let e6 = OracleLaw(
        "E6",
        "Events reach only subscriptions of an approved session, and stop when it ends.",
        authority: "Plan 96 E6, the person, 2026-12-16 (D9); D3 and D4. The Events extension (SEP-3415), Subscription "
            + "Termination: \"A server ends a subscription when the principal's access is revoked\", "
            + "notifications/events/terminated with Forbidden.",
        limits: ["A session that ended unsaid is found at the stream's next read: nothing that comes after the end is sent.",
                 "The person closing the connection ends every stream, saying why.",
                 "Listening is not a call: it does not keep a session from ending (the gate is asked, never used)."])

    static let cases: [OracleCase<History>] = [
        OracleCase("a stream from now, its events, a heartbeat, a cancel",
                   History(capacity: 6, allowed: true, steps: [
                    .open(Asking(name: "b.one")), .tell(Told(name: "b.one", k: "x", f: false, session: nil)),
                    .tell(Told(name: "a.one", k: "x", f: false, session: 0)), .quiet, .cancel(0),
                    .tell(Told(name: "b.one", k: "y", f: false, session: nil))]),
                   reaches: ["an event streamed", "a heartbeat", "a stream cancelled"]),
        OracleCase("a stream resumed from a cursor, with what came while it was away",
                   History(capacity: 6, allowed: true, steps: [
                    .poll(Asking(name: "a.one")), .tell(Told(name: "a.one", k: "x", f: false, session: 0)),
                    .tell(Told(name: "a.one", k: "y", f: false, session: 1)),
                    .open(Asking(name: "a.one", start: .last, maxEvents: 1))]),
                   reaches: ["a stream replayed"]),
        OracleCase("a stream resumed from a cursor too old",
                   History(capacity: 2, allowed: true, steps: [
                    .poll(Asking(name: "b.one")), .tell(Told(name: "b.one", k: "x", f: false, session: nil)),
                    .tell(Told(name: "b.one", k: "y", f: false, session: nil)),
                    .tell(Told(name: "b.one", k: "x", f: false, session: nil)), .open(Asking(name: "b.one", start: .last))]),
                   reaches: ["a stream told a gap"]),
        OracleCase("a poll from now, then on, a page at a time",
                   History(capacity: 6, allowed: true, steps: [
                    .tell(Told(name: "b.one", k: "y", f: false, session: nil)),
                    .poll(Asking(name: "b.one")), .tell(Told(name: "b.one", k: "x", f: false, session: nil)),
                    .tell(Told(name: "b.one", k: "y", f: false, session: nil)),
                    .poll(Asking(name: "b.one", start: .last, maxEvents: 1)),
                    .poll(Asking(name: "b.one", start: .last, maxEvents: 1))]),
                   reaches: ["a poll from now", "a poll cut short", "a poll answered with events"]),
        OracleCase("events older than the client wants",
                   History(capacity: 6, allowed: true, steps: [
                    .poll(Asking(name: "b.one")), .tell(Told(name: "b.one", k: "x", f: false, session: nil, aged: true)),
                    .tell(Told(name: "b.one", k: "y", f: false, session: nil)),
                    .poll(Asking(name: "b.one", start: .stale(0), maxAge: true)),
                    .open(Asking(name: "b.one", start: .stale(1), maxAge: true)),
                    .tell(Told(name: "b.one", k: "x", f: true, session: nil, aged: true)),
                    .tell(Told(name: "b.one", k: "y", f: true, session: nil))]),
                   reaches: ["an old event skipped", "an old event skipped while streaming"]),
        OracleCase("a family, and a name there is not",
                   History(capacity: 6, allowed: true, steps: [.open(Asking(name: "a.*")), .poll(Asking(name: "c.one"))]),
                   reaches: ["refused: not found"]),
        OracleCase("an argument the event does not take",
                   History(capacity: 6, allowed: true, steps: [.open(Asking(name: "b.one", arguments: ["f": .bool(true)]))]),
                   reaches: ["refused: invalid"]),
        OracleCase("a session not allowed yet, then allowed",
                   History(capacity: 6, allowed: false, steps: [
                    .open(Asking(name: "b.one")), .poll(Asking(name: "b.one")), .allow, .open(Asking(name: "b.one")),
                    .tell(Told(name: "b.one", k: "x", f: false, session: nil))]),
                   reaches: ["refused: forbidden", "an event streamed"]),
        OracleCase("the session ends, said: at once, not at a heartbeat",
                   History(capacity: 6, allowed: true, steps: [
                    .open(Asking(name: "b.one", heartbeatMs: 5_000)),
                    .open(Asking(name: "a.one", heartbeatMs: 5_000, textID: true)), .sessionEnds(said: true),
                    .tell(Told(name: "b.one", k: "x", f: false, session: nil)), .poll(Asking(name: "b.one"))]),
                   reaches: ["a stream ended with its session", "refused: forbidden"]),
        OracleCase("the session ends unsaid, and an event comes",
                   History(capacity: 6, allowed: true, steps: [
                    .open(Asking(name: "b.one")), .sessionEnds(said: false),
                    .tell(Told(name: "b.one", k: "x", f: false, session: nil))]),
                   reaches: ["a stream ended with its session"]),
        OracleCase("the session ends unsaid, and all is quiet",
                   History(capacity: 6, allowed: true, steps: [.open(Asking(name: "b.one")), .sessionEnds(said: false), .quiet]),
                   reaches: ["a stream ended with its session"]),
        OracleCase("the person closes the connection",
                   History(capacity: 6, allowed: true, steps: [.open(Asking(name: "b.one")), .open(Asking(name: "a.two"))],
                           ending: .personCloses),
                   reaches: ["a stream ended by the person"]),
        OracleCase("the person stops one stream; the other goes on",
                   History(capacity: 6, allowed: true, steps: [
                    .open(Asking(name: "b.one")), .open(Asking(name: "b.one", textID: true)), .personStops(0),
                    .tell(Told(name: "b.one", k: "x", f: false, session: nil))]),
                   reaches: ["a stream ended by the person", "an event streamed"]),
        OracleCase("a heartbeat asked for, outside what Verbinal grants",
                   History(capacity: 6, allowed: true, steps: [.open(Asking(name: "b.one", heartbeatMs: 5)),
                                                               .open(Asking(name: "a.two", heartbeatMs: 5_000))]),
                   reaches: ["a heartbeat granted within bounds"]),
    ]

    func testE1AStreamIsConfirmedFirstNamedAfterAndSilentOnceEnded() async {
        await Oracle.run(Self.e1, in: self, histories: Self.histories, cases: Self.cases, runs: 60, shrinkBudget: 80,
                         describe: \.description) { history, context in
            let heard = try await WireWorld.run(history)
            Self.reached(heard, context)
            try Self.checkE1(heard)
        }
    }

    func testE2ASubscriberGetsExactlyWhatMatches() async {
        await Oracle.run(Self.e2, in: self, histories: Self.histories, cases: Self.cases, runs: 60, shrinkBudget: 80,
                         describe: \.description) { history, context in
            let heard = try await WireWorld.run(history)
            Self.reached(heard, context)
            try Self.checkE2(heard)
        }
    }

    func testE6OnlyAnAllowedSessionHearsAndItsStreamsEndWithIt() async {
        await Oracle.run(Self.e6, in: self, histories: Self.histories, cases: Self.cases, runs: 60, shrinkBudget: 80,
                         describe: \.description) { history, context in
            let heard = try await WireWorld.run(history)
            Self.reached(heard, context)
            try Self.checkE6(heard)
        }
    }

    // MARK: The checks

    /// Where a history got: the same for every law.
    static func reached(_ heard: Transcript, _ context: OracleContext) {
        for poll in heard.polls {
            switch poll.owed {
            case .refused(let code):
                context.reach(code == EventsWire.Code.notFound ? "refused: not found"
                              : code == JSONRPCErrorCode.invalidParams ? "refused: invalid" : "refused: forbidden")
            case .page(let tokens, _, _, let hasMore):
                if poll.fromNow { context.reach("a poll from now") }
                if hasMore { context.reach("a poll cut short") }
                if !tokens.isEmpty { context.reach("a poll answered with events") }
                if poll.skippedOld { context.reach("an old event skipped") }
            }
        }
        for (key, stream) in heard.streams {
            if case .refused(let code)? = stream.owed.refusal {
                context.reach(code == EventsWire.Code.notFound ? "refused: not found"
                              : code == JSONRPCErrorCode.invalidParams ? "refused: invalid" : "refused: forbidden")
                continue
            }
            if !stream.delivered.isEmpty { context.reach("an event streamed") }
            if stream.owed.replayed { context.reach("a stream replayed") }
            if stream.owed.cursorGap { context.reach("a stream told a gap") }
            if stream.skippedOld { context.reach("an old event skipped") }
            if stream.liveSkips > 0 { context.reach("an old event skipped while streaming") }
            if let asked = heard.asked[key], asked != stream.owed.heartbeatMs { context.reach("a heartbeat granted within bounds") }
            if stream.cancelledAt != nil { context.reach("a stream cancelled") }
            if heard.frames.contains(where: { $0.subscription == key && $0.method == EventsWire.heartbeat }) {
                context.reach("a heartbeat")
            }
            switch stream.ends {
            case .bySession: context.reach("a stream ended with its session")
            case .byPerson: context.reach("a stream ended by the person")
            default: break
            }
        }
    }

    static func checkE1(_ heard: Transcript) throws {
        for frame in heard.frames {
            if frame.method?.hasPrefix("notifications/events/") == true, frame.subscription == nil {
                try Oracle.require(false, "Every notice of a stream names it", observed: "\(frame.method!) naming none")
            }
            if let key = frame.subscription ?? frame.answers, heard.streams[key] == nil, !heard.others.contains(key),
               !heard.polls.contains(where: { $0.key == key }) {
                try Oracle.require(false, "Every notice names a stream the client opened", observed: "one for \(key)")
            }
        }
        for (key, stream) in heard.streams {
            let frames = heard.frames.filter { $0.subscription == key || $0.answers == key }
            if case .refused? = stream.owed.refusal {
                try Oracle.require(frames.count == 1 && frames[0].isError, "A refused stream is answered with its error alone",
                                   observed: frames.map(\.summary).joined(separator: ", "))
                continue
            }
            guard let first = frames.first else {
                try Oracle.require(false, "A stream is confirmed", observed: "nothing for \(key)")
                continue
            }
            try Oracle.require(first.method == EventsWire.active, "A stream's first message is its confirmation",
                               observed: first.summary)
            if let ended = frames.firstIndex(where: { $0.method == EventsWire.terminated }) {
                let after = frames[(ended + 1)...]
                try Oracle.require(after.count == 1 && after.first?.isComplete == true,
                                   "An ended stream is answered, then silent", observed: after.map(\.summary).joined(separator: ", "))
            } else {
                try Oracle.require(!frames.contains(where: \.isComplete), "A stream is answered only at its end",
                                   observed: "an answer with no end before it")
            }
            if frames.contains(where: \.isError) {
                try Oracle.require(false, "An open stream is never answered with an error", observed: "an error for \(key)")
            }
            if let cancelled = stream.cancelledAt {
                let late = frames.filter { $0.step > cancelled }
                try Oracle.require(late.isEmpty, "Nothing is sent for a stream after its cancel",
                                   observed: late.map(\.summary).joined(separator: ", "))
            }
            if let hungUp = heard.hungUpAt {
                let late = frames.filter { $0.step > hungUp }
                try Oracle.require(late.isEmpty, "Nothing is sent after the client hangs up",
                                   observed: late.map(\.summary).joined(separator: ", "))
            }
        }
    }

    static func checkE2(_ heard: Transcript) throws {
        for poll in heard.polls {
            let answer = heard.frames.first { $0.answers == poll.key }
            switch poll.owed {
            case .refused(let code):
                try Oracle.check(answer?.errorCode, code, "A poll that cannot be answered is refused, naming why")
            case .page(let tokens, let cursor, let truncated, let hasMore):
                let result = answer?.result
                try Oracle.require(result != nil, "A poll is answered", observed: answer?.summary ?? "nothing")
                let events = (result?["events"] as? [[String: Any]]) ?? []
                try Oracle.check(events.compactMap { $0["eventId"] as? String }, tokens.map(heard.id),
                                 "A poll gets the events that match, each once, in order")
                try Oracle.check(result?["cursor"] as? String, heard.id(cursor), "The next poll starts where this one stopped")
                try Oracle.check(result?["truncated"] as? Bool, truncated, "A gap is told, and only a gap")
                try Oracle.check(result?["hasMore"] as? Bool, hasMore, "More is said when there is more")
                try Oracle.check(result?["nextPollMs"] as? Int, WireWorld.timing.nextPollMs, "A poll says when to poll again")
                try Oracle.check(result?["resultType"] as? String, "complete", "A poll's answer is complete")
                for event in events { try checkEvent(event, heard) }
            }
        }
        for (key, stream) in heard.streams {
            let frames = heard.frames.filter { $0.subscription == key }
            if case .refused(let code)? = stream.owed.refusal {
                try Oracle.check(heard.frames.first { $0.answers == key }?.errorCode, code,
                                 "A stream that cannot be opened is refused, naming why")
                continue
            }
            let events = frames.filter { $0.method == EventsWire.event }
            try Oracle.check(events.compactMap { $0.params?["eventId"] as? String }, stream.delivered.map(heard.id),
                             "A stream gets the events that match, each once, in order")
            for event in events {
                try checkEvent(event.params ?? [:], heard)
                try Oracle.check(event.params?["cursor"] as? String, event.params?["eventId"] as? String,
                                 "An event's cursor is the position after it")
            }
            let actives = frames.filter { $0.method == EventsWire.active }
            if let first = actives.first {
                try Oracle.check(first.params?["cursor"] as? String, heard.id(stream.owed.start), "A stream starts where it was asked to")
                if stream.owed.cursorGap {
                    try Oracle.check(first.params?["truncated"] as? Bool, true, "A cursor older than what is kept is told at once")
                }
                try Oracle.check(first.params?["heartbeatMs"] as? Int, stream.owed.heartbeatMs, "A stream is granted its heartbeat")
            }
            let gapTold = actives.contains { $0.params?["truncated"] as? Bool == true }
            try Oracle.check(gapTold, stream.gap, "A gap is told, and only a gap")
            var lastEvent: UInt64 = stream.owed.start
            for frame in frames {
                if frame.method == EventsWire.event, let id = frame.params?["eventId"] as? String { lastEvent = heard.token(id) ?? lastEvent }
                guard frame.method == EventsWire.heartbeat else { continue }
                let at = (frame.params?["cursor"] as? String).flatMap(heard.token)
                try Oracle.require(at.map { $0 >= lastEvent && $0 <= (heard.headAt[frame.step] ?? 0) } ?? false,
                                   "A heartbeat's cursor is where the stream has looked, at most the newest event",
                                   observed: "\(frame.params?["cursor"] ?? "none") after \(heard.id(lastEvent))")
            }
            for quiet in stream.quietSteps {
                let beats = frames.filter { $0.step == quiet && $0.method == EventsWire.heartbeat }
                try Oracle.require(beats.contains { ($0.params?["cursor"] as? String) == heard.id(heard.headAt[quiet] ?? 0) },
                                   "A quiet stream's heartbeat says it looked up to the newest event",
                                   observed: beats.map(\.summary).joined(separator: ", "))
            }
        }
    }

    static func checkE6(_ heard: Transcript) throws {
        let all = heard.polls.map { ($0.key, $0.allowed, $0.owed.refusalCode) }
            + heard.streams.map { ($0.key, $0.value.allowedAtOpen, $0.value.owed.refusalCode) }
        for (key, allowed, _) in all {
            let answer = heard.frames.first { $0.answers == key && $0.isError }
            if !allowed {
                try Oracle.check(answer?.errorCode, EventsWire.Code.forbidden, "A session not allowed is refused")
                try Oracle.require((answer?.errorMessage ?? "").contains("sessionRequired"),
                                   "A refusal says the session is required", observed: answer?.errorMessage ?? "nothing")
            } else if answer?.errorCode == EventsWire.Code.forbidden {
                try Oracle.require(false, "An allowed session is not refused", observed: answer?.summary ?? "")
            }
        }
        try Oracle.check(heard.gateUsed, 0, "Listening is not a call: it never counts as the session's use")
        for (key, stream) in heard.streams where stream.allowedAtOpen && stream.owed.refusal == nil {
            let frames = heard.frames.filter { $0.subscription == key }
            for event in frames where event.method == EventsWire.event {
                let token = (event.params?["eventId"] as? String).flatMap(heard.token) ?? 0
                if let ended = stream.endedAfterToken, token > ended {
                    try Oracle.require(false, "Nothing that comes after its session ends reaches a stream",
                                       observed: event.summary)
                }
            }
            let ended = frames.first { $0.method == EventsWire.terminated }
            let reason = ((ended?.params?["error"] as? [String: Any])?["data"] as? [String: Any])?["reason"] as? String
            switch stream.ends {
            case .open:
                try Oracle.require(ended == nil, "A stream ends only when its session ends or the person closes it",
                                   observed: ended?.summary ?? "")
            case .bySession(let step, let said):
                try Oracle.require(ended != nil, "A stream ends when its session ends", observed: "it went on")
                if said, let ended {
                    try Oracle.require(ended.step == step, "A stream ends when its session is said to end",
                                       observed: "at step \(ended.step), not \(step)")
                }
                try Oracle.require((reason ?? "").contains(WireWorld.why), "Its end says why", observed: reason ?? "nothing")
                try Oracle.check((ended?.params?["error"] as? [String: Any])?["code"] as? Int, EventsWire.Code.forbidden,
                                 "A stream ends, forbidden")
            case .byPerson:
                try Oracle.require(reason == WireWorld.closing, "A stream the person ends says why", observed: reason ?? "nothing")
            case .notHeard:
                break
            }
        }
    }

    static func checkEvent(_ event: [String: Any], _ heard: Transcript) throws {
        guard let id = event["eventId"] as? String, let token = heard.token(id), token >= 1,
              Int(token) <= heard.told.count else {
            return try Oracle.require(false, "An event names one that happened", observed: "\(event)")
        }
        let told = heard.told[Int(token) - 1]
        try Oracle.check(event["name"] as? String, told.name, "An event is named as it happened")
        let data = event["data"] as? [String: Any]
        try Oracle.check(data?["k"] as? String, told.k, "An event's data is what happened")
        try Oracle.check(data?["f"] as? Bool, told.f, "An event's data is what happened")
        try Oracle.check(data?.count, 2, "An event's data is what happened, and nothing else")
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let when = (event["timestamp"] as? String).flatMap(iso.date)
        let owed = heard.toldAt[Int(token) - 1]
        try Oracle.require(when.map { abs($0.timeIntervalSince(owed)) < 0.002 } ?? false,
                           "An event says when it happened", observed: "\(event["timestamp"] ?? "none") for \(owed)")
    }

    // MARK: Calibration

    func testTheChecksRejectWrongAnswers() async throws {
        let history = History(capacity: 6, allowed: true, steps: [
            .open(Asking(name: "b.one")), .tell(Told(name: "b.one", k: "x", f: false, session: nil)), .cancel(0)])
        let heard = try await WireWorld.run(history)
        XCTAssertNoThrow(try Self.checkE1(heard))
        XCTAssertNoThrow(try Self.checkE2(heard))
        XCTAssertNoThrow(try Self.checkE6(heard))
        let key = heard.streams.keys.first!
        let active = heard.frames.firstIndex { $0.subscription == key && $0.method == EventsWire.active }!
        let event = heard.frames.firstIndex { $0.subscription == key && $0.method == EventsWire.event }!

        var noConfirmation = heard
        noConfirmation.frames.remove(at: active)
        XCTAssertThrowsError(try Self.checkE1(noConfirmation), "an event before any confirmation")

        var afterCancel = heard
        afterCancel.frames.append(Transcript.Frame(step: history.steps.count + 5, object: heard.frames[event].object))
        XCTAssertThrowsError(try Self.checkE1(afterCancel), "a notice after the cancel")

        var afterHangUp = heard
        afterHangUp.streams[key]?.cancelledAt = nil
        afterHangUp.hungUpAt = history.steps.count + 4
        afterHangUp.frames.append(Transcript.Frame(step: history.steps.count + 5, object: heard.frames[event].object))
        XCTAssertNotNil(Oracle.rejection { try Self.checkE1(afterHangUp) }, "a notice after the client hung up")

        var unnamed = heard
        var object = heard.frames[event].object
        var params = object["params"] as! [String: Any]
        params["_meta"] = [String: Any]()
        object["params"] = params
        unnamed.frames[event] = Transcript.Frame(step: heard.frames[event].step, object: object)
        XCTAssertThrowsError(try Self.checkE1(unnamed), "a notice naming no stream")

        var missing = heard
        missing.frames.remove(at: event)
        XCTAssertThrowsError(try Self.checkE2(missing), "an event missing")

        var twice = heard
        twice.frames.insert(heard.frames[event], at: event)
        XCTAssertThrowsError(try Self.checkE2(twice), "an event twice")

        var gap = heard
        object = heard.frames[active].object
        params = object["params"] as! [String: Any]
        params["truncated"] = true
        object["params"] = params
        gap.frames[active] = Transcript.Frame(step: heard.frames[active].step, object: object)
        XCTAssertThrowsError(try Self.checkE2(gap), "a gap told where there is none")

        var afterEnd = heard
        afterEnd.streams[key]?.endedAfterToken = 0
        XCTAssertThrowsError(try Self.checkE6(afterEnd), "an event after the session ended")
    }
}

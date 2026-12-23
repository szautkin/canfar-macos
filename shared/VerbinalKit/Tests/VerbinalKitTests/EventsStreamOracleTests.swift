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

/// Plan 96 O6, tier 1: reading the event stream. A reader names events and arguments and reads on
/// with the cursor each read gives; it gets exactly the events that match, each once, in order — and
/// when the stream no longer keeps some, the read says so. The world is the real `AgentEventStream`,
/// small enough that events fall out of it, and the real `EventCatalogue`'s choosing and filtering.
final class EventsStreamOracleTests: XCTestCase {

    // MARK: Histories

    /// An event appended: of which name, its field `k`, its flag `f`, and whose work it was.
    struct Appended: Equatable, CustomStringConvertible {
        let name: String
        let k: String
        let f: Bool
        /// 0: the reader's session; 1: another's; nil: the person's or the app's.
        let session: Int?

        var description: String {
            "\(name)(k \(k)\(f ? ", f" : "")\(session.map { $0 == 0 ? ", mine" : ", another's" } ?? ""))"
        }
    }

    enum CursorChoice: Equatable, CustomStringConvertible {
        /// The cursor the last read gave.
        case last
        case none
        /// A cursor of another launch of Verbinal.
        case foreign
        /// The cursor a read `n` reads before the last gave.
        case stale(Int)
        /// Not a cursor at all.
        case garbage
        /// Where the stream is now.
        case now
        /// This launch's, past the newest event: none such was given.
        case ahead
        /// This launch's name and a position, joined wrongly.
        case mangled

        var description: String {
            switch self {
            case .now: return "the stream's head"
            case .ahead: return "a cursor past the newest event"
            case .mangled: return "a cursor joined wrongly"
            case .last: return "its cursor"
            case .none: return "no cursor"
            case .foreign: return "another launch's cursor"
            case .stale(let n): return "the cursor of \(n + 1) reads ago"
            case .garbage: return "a cursor that is none"
            }
        }
    }

    struct Read: Equatable, CustomStringConvertible {
        let names: [String]?
        let arguments: [String: JSONValue]
        let limit: Int
        let cursor: CursorChoice
        /// Waits when nothing matches yet; this is appended while it waits.
        var waiting: Appended?
        var waits = false
        /// While it waits, this many events it does not ask for come first: more than the stream keeps.
        var flood = 0

        var description: String {
            let what = names.map { $0.joined(separator: ", ") } ?? "everything"
            let given = arguments.keys.sorted().map { key -> String in
                switch arguments[key]! {
                case .string(let text): return "\(key) \(text)"
                case .bool(let on): return "\(key) \(on)"
                default: return key
                }
            }
            let args = given.isEmpty ? "" : " [\(given.joined(separator: ", "))]"
            let flooded = flood > 0 ? " after \(flood) it does not ask for" : ""
            let wait = waits ? ", waiting\(waiting.map { " while \($0) comes" } ?? "")\(flooded)" : ""
            return "read \(what)\(args), \(limit) at most, \(cursor)\(wait)"
        }
    }

    enum Step: Equatable, CustomStringConvertible {
        case append(Appended)
        case read(Read)

        var description: String {
            switch self {
            case .append(let appended): return "append \(appended)"
            case .read(let read): return read.description
            }
        }
    }

    struct History: CustomStringConvertible {
        let capacity: Int
        let steps: [Step]
        var description: String { "keeping \(capacity): " + steps.map(\.description).joined(separator: "; ") }
    }

    static let names = ["a.one", "a.two", "b.one"]

    static let appended: Gen<Appended> = Gen<String>.element(of: names).flatMap { name in
        Gen<String>.element(of: ["x", "y"]).flatMap { k in
            Gen<Bool>.bool.flatMap { f in
                Gen<Int?>.element(of: [0, 1, nil]).map { Appended(name: name, k: k, f: f, session: $0) }
            }
        }
    }

    static let read: Gen<Read> = {
        let names = Gen<[String]?>.element(of: [nil, ["a.one"], ["a.two"], ["b.one"], ["a.*"], ["a.one", "b.one"],
                                                ["c.one"], ["a.two", "a.*"]])
        let k = Gen<JSONValue?>.element(of: [nil, nil, .string("x"), .string("y"), .string("z"), .string("w"), .bool(true)])
        let mine = Gen<JSONValue?>.element(of: [nil, nil, .bool(true), .bool(false), .string("yes")])
        let f = Gen<JSONValue?>.element(of: [nil, nil, .bool(true), .bool(false)])
        let cursor = Gen<CursorChoice>.weighted([(8, .constant(.last)), (2, .constant(.none)), (1, .constant(.foreign)),
                                                 (1, Gen<Int>.int(0...3).map(CursorChoice.stale)), (1, .constant(.garbage)),
                                                 (2, .constant(.now)), (1, .constant(.ahead)), (1, .constant(.mangled))])
        return names.flatMap { names in k.flatMap { k in mine.flatMap { mine in f.flatMap { f in
            Gen<Int>.int(1...4).flatMap { limit in cursor.flatMap { cursor in
                Gen<Bool>.weighted([(4, .constant(false)), (1, .constant(true))]).flatMap { waits in
                    Gen<Appended?>.weighted([(1, .constant(nil)), (3, appended.map(Optional.some))]).flatMap { waiting in
                        Gen<Int>.weighted([(3, .constant(0)), (1, .constant(7))]).map { flood in
                            var arguments: [String: JSONValue] = [:]
                            arguments["k"] = k
                            arguments["mine"] = mine
                            arguments["f"] = f
                            return Read(names: names, arguments: arguments, limit: limit, cursor: cursor,
                                        waiting: waits ? waiting : nil, waits: waits, flood: waits ? flood : 0)
                        }
                    }
                }
            } }
        } } } }
    }()

    static let histories: Gen<History> = Gen<Int>.int(2...6).flatMap { capacity in
        Gen<Step>.weighted([(3, appended.map(Step.append)), (2, read.map(Step.read))]).array(1...24)
            .map { History(capacity: capacity, steps: $0) }
    }

    // MARK: The law

    static let e2 = OracleLaw(
        "E2",
        "A subscriber gets exactly the events that match its name and arguments: none missing, none extra.",
        authority: "Plan 96 E2, the person, 2026-12-16 (D9). The Events extension (SEP-3415), Cursor Lifecycle: "
            + "\"truncated: true is the single signal that the server started delivery from a position later than "
            + "the cursor the client supplied\"; a page's cursor is where the next one starts; hasMore says read again.",
        limits: ["Tier 1: reading the stream, as list_events does, one launch of Verbinal.",
                 "A reader that reads on with each read's cursor. Events the stream no longer keeps are E3's: the read "
                    + "that would have had them says truncated, and starts at the oldest kept.",
                 "Arguments are those the named events take, of the kinds they take; any other is refused, naming why.",
                 "Without a cursor a read starts at the oldest event kept."])

    static let cases: [OracleCase<History>] = [
        OracleCase("a page cut short, then the rest",
                   History(capacity: 6, steps: [.append(.init(name: "b.one", k: "x", f: false, session: nil)),
                                                .append(.init(name: "a.one", k: "x", f: false, session: 1)),
                                                .append(.init(name: "b.one", k: "y", f: false, session: nil)),
                                                .read(Read(names: ["b.one"], arguments: [:], limit: 1, cursor: .none)),
                                                .read(Read(names: ["b.one"], arguments: [:], limit: 1, cursor: .last))]),
                   reaches: ["a page cut short"]),
        OracleCase("events dropped while the reader was away",
                   History(capacity: 2, steps: [.append(.init(name: "b.one", k: "x", f: false, session: nil)),
                                                .read(Read(names: nil, arguments: [:], limit: 4, cursor: .none)),
                                                .append(.init(name: "b.one", k: "x", f: false, session: nil)),
                                                .append(.init(name: "b.one", k: "y", f: false, session: nil)),
                                                .append(.init(name: "b.one", k: "x", f: true, session: nil)),
                                                .read(Read(names: nil, arguments: [:], limit: 4, cursor: .last))]),
                   reaches: ["a gap told"]),
        OracleCase("another session's work, by default not mine",
                   History(capacity: 6, steps: [.append(.init(name: "a.one", k: "x", f: false, session: 1)),
                                                .append(.init(name: "a.one", k: "x", f: false, session: 0)),
                                                .read(Read(names: ["a.one"], arguments: [:], limit: 4, cursor: .none))]),
                   reaches: ["another's work left out"]),
        OracleCase("a family and an argument only one of its events takes",
                   History(capacity: 6, steps: [.append(.init(name: "a.two", k: "y", f: true, session: nil)),
                                                .append(.init(name: "a.one", k: "y", f: false, session: 0)),
                                                .read(Read(names: ["a.*"], arguments: ["f": .bool(true)], limit: 4,
                                                           cursor: .none))]),
                   reaches: ["an argument one event takes"]),
        OracleCase("a value only one of the named events takes",
                   History(capacity: 6, steps: [.append(.init(name: "a.one", k: "x", f: false, session: 0)),
                                                .read(Read(names: ["a.one", "a.two"], arguments: ["k": .string("z")],
                                                           limit: 4, cursor: .none))]),
                   reaches: ["a value one event takes"]),
        OracleCase("an argument no named event takes",
                   History(capacity: 6, steps: [.read(Read(names: ["b.one"], arguments: ["f": .bool(true)], limit: 4,
                                                           cursor: .none))]),
                   reaches: ["a read refused"]),
        OracleCase("an argument that takes any text",
                   History(capacity: 6, steps: [.append(.init(name: "b.one", k: "x", f: false, session: nil)),
                                                .read(Read(names: ["b.one"], arguments: ["k": .string("w")], limit: 4,
                                                           cursor: .none))]),
                   reaches: ["any text taken"]),
        OracleCase("from the stream's head, and past it",
                   History(capacity: 6, steps: [.append(.init(name: "b.one", k: "x", f: false, session: nil)),
                                                .read(Read(names: nil, arguments: ["mine": .bool(false)], limit: 4, cursor: .now)),
                                                .append(.init(name: "b.one", k: "y", f: false, session: nil)),
                                                .read(Read(names: nil, arguments: ["mine": .bool(false)], limit: 4, cursor: .last)),
                                                .read(Read(names: nil, arguments: ["mine": .bool(false)], limit: 4, cursor: .ahead))]),
                   reaches: ["from the head", "a gap told"]),
        OracleCase("waiting, then the event comes",
                   History(capacity: 6, steps: [.read(Read(names: ["b.one"], arguments: [:], limit: 2, cursor: .none)),
                                                .read(Read(names: ["b.one"], arguments: [:], limit: 2, cursor: .last,
                                                           waiting: .init(name: "b.one", k: "x", f: false, session: nil),
                                                           waits: true))]),
                   reaches: ["a wait woken"]),
        OracleCase("waiting, and only another event comes",
                   History(capacity: 6, steps: [.read(Read(names: ["b.one"], arguments: [:], limit: 2, cursor: .none,
                                                           waiting: .init(name: "a.two", k: "x", f: false, session: nil),
                                                           waits: true)),
                                                .read(Read(names: nil, arguments: ["mine": .bool(false)], limit: 4,
                                                           cursor: .last))]),
                   reaches: ["a wait run out"]),
        OracleCase("waiting while the stream fills with what is not asked for, then the event comes",
                   History(capacity: 3, steps: [.read(Read(names: ["b.one"], arguments: [:], limit: 2, cursor: .none)),
                                                .read(Read(names: ["b.one"], arguments: [:], limit: 2, cursor: .last,
                                                           waiting: .init(name: "b.one", k: "x", f: false, session: nil),
                                                           waits: true, flood: 7))]),
                   reaches: ["a wait woken", "a flood waited through"]),
        OracleCase("waiting while the stream fills with what is not asked for, and the wait runs out",
                   History(capacity: 3, steps: [.read(Read(names: ["b.one"], arguments: [:], limit: 2, cursor: .none,
                                                           waiting: .init(name: "a.two", k: "x", f: false, session: nil),
                                                           waits: true, flood: 7))]),
                   reaches: ["a wait run out", "a flood waited through"]),
        OracleCase("another launch's cursor",
                   History(capacity: 6, steps: [.append(.init(name: "b.one", k: "x", f: false, session: nil)),
                                                .read(Read(names: nil, arguments: [:], limit: 4, cursor: .foreign))]),
                   reaches: ["a gap told"]),
    ]

    func testE2AReaderGetsExactlyTheEventsThatMatch() async {
        await Oracle.run(Self.e2, in: self, histories: Self.histories, cases: Self.cases, runs: 150, shrinkBudget: 200,
                         describe: \.description) { history, context in
            try await StreamWorld(history).run(context)
        }
    }

    // MARK: The model

    /// What a read is owed, from the events appended alone.
    struct Model {
        let capacity: Int
        var appended: [Appended] = []
        static let reader = 0

        var head: UInt64 { UInt64(appended.count) }
        /// The position before the oldest event kept.
        var floor: UInt64 { UInt64(max(0, appended.count - capacity)) }

        /// What each name's arguments are, as the catalogue says them.
        static let takes: [String: Set<String>] = ["a.one": ["k", "mine", "f"], "a.two": ["k", "mine"], "b.one": ["k"]]

        enum Owed: Equatable {
            case page(tokens: [UInt64], cursor: UInt64, truncated: Bool, hasMore: Bool)
            case refused(String)
        }

        /// Which events `read` asks for, or why it is refused.
        func selection(_ read: Read) -> Result<@Sendable (Appended) -> Bool, Refused> {
            let chosen: [String]
            if let names = read.names {
                var picked: [String] = []
                for name in names {
                    let found = name.hasSuffix(".*") ? EventsStreamOracleTests.names.filter { $0.hasPrefix(String(name.dropLast(1))) }
                                                     : EventsStreamOracleTests.names.filter { $0 == name }
                    if found.isEmpty { return .failure(Refused(why: "no event \(name)")) }
                    picked += found.filter { !picked.contains($0) }
                }
                chosen = picked
            } else {
                chosen = EventsStreamOracleTests.names
            }
            for (name, value) in read.arguments {
                guard chosen.contains(where: { Self.takes[$0]!.contains(name) }) else { return .failure(Refused(why: "argument \(name)")) }
                switch name {
                case "k":
                    // a.one takes x and y; a.two takes z too; b.one any text. A type matches no value it does not take.
                    guard case .string(let text) = value else { return .failure(Refused(why: "k's value")) }
                    let takes = chosen.contains("b.one") ? [text] : chosen.contains("a.two") ? ["x", "y", "z"] : ["x", "y"]
                    guard takes.contains(text) else { return .failure(Refused(why: "k's value")) }
                default: guard case .bool = value else { return .failure(Refused(why: "\(name)'s value")) }
                }
            }
            let arguments = read.arguments
            return .success { event in
                guard chosen.contains(event.name) else { return false }
                let takes = Self.takes[event.name]!
                if takes.contains("k"), case .string(let k)? = arguments["k"], k != event.k { return false }
                if takes.contains("mine") {
                    let byDefault = event.name == "a.one"
                    let mine: Bool
                    if case .bool(let on)? = arguments["mine"] { mine = on } else { mine = byDefault }
                    if mine, event.session != Self.reader { return false }
                }
                if takes.contains("f"), case .bool(true)? = arguments["f"], !event.f { return false }
                return true
            }
        }

        struct Refused: Error { let why: String }

        func owed(_ read: Read, cursor token: UInt64?, valid: Bool) -> Owed {
            let matches: @Sendable (Appended) -> Bool
            switch selection(read) {
            case .failure(let refused): return .refused(refused.why)
            case .success(let chosen): matches = chosen
            }
            var start = floor
            var truncated = false
            if let token, valid, token <= head {
                start = max(token, floor)
                truncated = token < floor
            } else if valid == false || token != nil {
                truncated = true
            }
            let after = appended.enumerated().filter { UInt64($0.offset + 1) > start && matches($0.element) }
                .map { UInt64($0.offset + 1) }
            let limit = max(1, read.limit)
            if after.count > limit {
                return .page(tokens: Array(after.prefix(limit)), cursor: after[limit] - 1, truncated: truncated, hasMore: true)
            }
            return .page(tokens: after, cursor: head, truncated: truncated, hasMore: false)
        }

        /// What a waiting read is owed when it is answered: the events after `cursor` that match and are
        /// kept — and a gap told only when it was told at first (`gap`), or one that matches was dropped.
        /// What it does not ask for, coming while it waits, is no gap.
        func owedAfterWait(_ read: Read, from cursor: UInt64, gap: Bool) -> Owed {
            guard case .success(let matches) = selection(read) else { return owed(read, cursor: cursor, valid: true) }
            let positions = appended.indices.map { UInt64($0 + 1) }
            let after = positions.filter { $0 > max(cursor, floor) && matches(appended[Int($0) - 1]) }
            let lost = positions.contains { $0 > cursor && $0 <= floor && matches(appended[Int($0) - 1]) }
            let limit = max(1, read.limit)
            if after.count > limit {
                return .page(tokens: Array(after.prefix(limit)), cursor: after[limit] - 1, truncated: gap || lost, hasMore: true)
            }
            return .page(tokens: after, cursor: head, truncated: gap || lost, hasMore: false)
        }
    }

    // MARK: The world

    final class StreamWorld {
        let history: History
        let stream: AgentEventStream
        var model: Model
        let sessions = [UUID(), UUID()]
        /// The cursors reads gave, the last last.
        var cursors: [String] = []

        static let catalogue = EventCatalogue([
            EventType("a.one", "One.", arguments: [
                EventArgument("k", .equals("k"), "Its k.", values: ["x", "y"]),
                EventArgument("mine", .mine, "Mine.", byDefault: true),
                EventArgument("f", .onlyTrue("f"), "Flagged only."),
            ], fields: [EventField("k", .word(["x", "y"]), "k"), EventField("f", .boolean, "f")]),
            EventType("a.two", "Two.", arguments: [
                EventArgument("k", .equals("k"), "Its k.", values: ["x", "y", "z"]),
                EventArgument("mine", .mine, "Mine."),
            ], fields: [EventField("k", .word(["x", "y"]), "k"), EventField("f", .boolean, "f")]),
            EventType("b.one", "Three.", arguments: [EventArgument("k", .equals("k"), "Its k, any text.")],
                      fields: [EventField("k", .word(["x", "y"]), "k"), EventField("f", .boolean, "f")]),
        ])

        init(_ history: History) {
            self.history = history
            stream = AgentEventStream(capacity: history.capacity, launch: "0000abcd")
            model = Model(capacity: history.capacity)
        }

        func run(_ context: OracleContext) async throws {
            for step in history.steps {
                switch step {
                case .append(let appended): await append(appended)
                case .read(let read): try await self.read(read, context)
                }
            }
        }

        /// What comes while `read` waits that it does not ask for: as many as it says, all the same.
        func flood(_ read: Read) -> [Appended] {
            guard read.flood > 0, case .success(let matches) = model.selection(read) else { return [] }
            let candidates = EventsStreamOracleTests.names.flatMap { name in
                [Appended(name: name, k: "x", f: false, session: 1), Appended(name: name, k: "y", f: false, session: nil)]
            }
            guard let other = candidates.first(where: { !matches($0) }) else { return [] }
            return Array(repeating: other, count: read.flood)
        }

        func append(_ appended: Appended) async {
            await stream.append(appended.name, ["k": .string(appended.k), "f": .bool(appended.f)],
                                session: appended.session.map { sessions[$0] })
            model.appended.append(appended)
        }

        /// All of `events`, with no one else getting a turn between them.
        func append(together events: [Appended]) async {
            let sessions = sessions
            await stream.append(together: events.map { event in
                (event.name, ["k": .string(event.k), "f": .bool(event.f)], event.session.map { sessions[$0] })
            })
            model.appended += events
        }

        /// Waits, at most 10 s, until the read waits — or has already answered, which the checks then judge.
        func untilWaiting(or answer: Answer) async throws {
            for _ in 0..<5_000 {
                if await stream.waitingReaders > 0 { return }
                if await answer.isGiven { return }
                try await Task.sleep(for: .milliseconds(2))
            }
            // Not a law's breach: the history cannot go on.
            throw CancellationError()
        }

        func read(_ read: Read, _ context: OracleContext) async throws {
            let cursor: String?
            switch read.cursor {
            case .last: cursor = cursors.last
            case .none: cursor = nil
            case .foreign: cursor = "0000dcba.\(model.head)"
            case .stale(let n): cursor = cursors.count > n + 1 ? cursors[cursors.count - n - 2] : cursors.last
            case .garbage: cursor = "nowhere"
            case .now: cursor = stream.cursor(at: await stream.head)
            case .ahead: cursor = "0000abcd.\(model.head + 1)"
            case .mangled: cursor = "0000abcd..\(model.head)"
            }
            // The model's own position for the stream's head: not what the stream says it is.
            let token = read.cursor == .now ? model.head
                : cursor.flatMap { $0.hasPrefix("0000abcd.") ? UInt64($0.dropFirst(9)) : nil }
            let valid = cursor == nil || token != nil
            let before = model.owed(read, cursor: token, valid: valid)

            let types: [EventType]
            let filter: @Sendable (EventOccurrence) -> Bool
            do {
                types = try Self.catalogue.select(read.names)
                filter = try Self.catalogue.filter(types, arguments: read.arguments, session: sessions[Model.reader])
            } catch {
                if case .refused = before {} else {
                    try Oracle.require(false, "A read the events take is answered", observed: "refused: \(error)")
                }
                context.reach("a read refused")
                return
            }
            if case .refused(let why) = before {
                try Oracle.require(false, "A read with \(why) is refused, saying why", observed: "answered")
            }

            var page: EventPage
            var owed = before
            if read.waits, case .page(let tokens, let firstCursor, let firstTruncated, _) = before, tokens.isEmpty {
                // Whether what comes is what the reader waits for: the model's say.
                var probe = model
                if let comes = read.waiting { probe.appended.append(comes) }
                let wakes: Bool
                if case .page(let then, _, _, _) = probe.owed(read, cursor: firstCursor, valid: true) { wakes = !then.isEmpty } else { wakes = false }
                let stream = stream
                let others = flood(read)
                if !others.isEmpty { context.reach("a flood waited through") }
                if wakes, let comes = read.waiting {
                    let answer = Answer()
                    // Its wait is far longer than it is given to answer in: only the event can answer it.
                    let waiting = Task {
                        await answer.give(await stream.read(after: cursor, limit: read.limit, waiting: 30, matching: filter))
                    }
                    defer { waiting.cancel() }
                    try await untilWaiting(or: answer)
                    for other in others { await append(other) }
                    await append(comes)
                    // Timed from the event, not from the waiting before it.
                    let came = ContinuousClock.now
                    page = try await answer.within(.seconds(1), else: waiting)
                    try Oracle.require(ContinuousClock.now - came < .milliseconds(1500),
                                       "A waiting reader is woken by the event it waits for", observed: "it was slow to wake")
                    owed = model.owedAfterWait(read, from: firstCursor, gap: firstTruncated)
                    context.reach("a wait woken")
                } else {
                    // What comes is not waited for: it is there first, and the wait runs out — with what else
                    // comes while it waits.
                    if let comes = read.waiting { await append(comes) }
                    let first = model.owed(read, cursor: token, valid: valid)
                    let answer = Answer()
                    // With a flood, the wait is ended here once it has all come, so that its time cannot run
                    // out half-way through it.
                    let waiting = Task {
                        await answer.give(await stream.read(after: cursor, limit: read.limit, waiting: others.isEmpty ? 0.05 : 30,
                                                            matching: filter))
                    }
                    defer { waiting.cancel() }
                    if !others.isEmpty {
                        try await untilWaiting(or: answer)
                        await append(together: others)
                        waiting.cancel()
                    }
                    page = try await answer.within(.seconds(1), else: waiting)
                    owed = first
                    if case .page(let tokens, let looked, let gap, _) = first, tokens.isEmpty {
                        owed = model.owedAfterWait(read, from: looked, gap: gap)
                    }
                    context.reach("a wait run out")
                }
            } else {
                page = await stream.read(after: cursor, limit: read.limit, matching: filter)
            }
            guard case .page(let tokens, let cursorToken, let truncated, let hasMore) = owed else { return }
            try Oracle.check(page.events.map(\.token), tokens, "The events that match, each once, in order")
            try Oracle.check(page.truncated, truncated, "A gap is told, and only a gap")
            try Oracle.check(page.hasMore, hasMore, "More is said when there is more")
            try Oracle.check(page.cursor, "0000abcd.\(cursorToken)", "The next read starts where this one stopped")
            cursors.append(page.cursor)

            if hasMore { context.reach("a page cut short") }
            if truncated { context.reach("a gap told") }
            if read.arguments["f"] == .bool(true), read.names == ["a.*"] { context.reach("an argument one event takes") }
            if read.arguments["k"] == .string("z") { context.reach("a value one event takes") }
            if read.arguments["k"] == .string("w") { context.reach("any text taken") }
            if read.cursor == .now { context.reach("from the head") }
            let others = model.appended.enumerated().contains { offset, event in
                UInt64(offset + 1) > model.floor && event.name == "a.one" && event.session == 1
            }
            if others, read.arguments["mine"] == nil, read.names?.contains("a.one") ?? true {
                context.reach("another's work left out")
            }
        }
    }

    // MARK: Calibration

    func testTheModelAgreesWithTheExtensionsCursorRules() {
        var model = Model(capacity: 2)
        for k in ["x", "y", "x"] { model.appended.append(Appended(name: "b.one", k: k, f: false, session: nil)) }
        let all = Read(names: nil, arguments: [:], limit: 4, cursor: .none)
        XCTAssertEqual(model.owed(all, cursor: nil, valid: true), .page(tokens: [2, 3], cursor: 3, truncated: false, hasMore: false),
                       "no cursor: from the oldest kept, no gap told")
        XCTAssertEqual(model.owed(all, cursor: 0, valid: true), .page(tokens: [2, 3], cursor: 3, truncated: true, hasMore: false),
                       "a cursor before what is kept: a gap")
        XCTAssertEqual(model.owed(all, cursor: 1, valid: true), .page(tokens: [2, 3], cursor: 3, truncated: false, hasMore: false),
                       "a cursor at the edge: no gap")
        XCTAssertEqual(model.owed(all, cursor: nil, valid: false), .page(tokens: [2, 3], cursor: 3, truncated: true, hasMore: false),
                       "another launch's: a gap")
        let one = Read(names: nil, arguments: [:], limit: 1, cursor: .none)
        XCTAssertEqual(model.owed(one, cursor: 1, valid: true), .page(tokens: [2], cursor: 2, truncated: false, hasMore: true))
        XCTAssertEqual(model.owed(Read(names: ["b.one"], arguments: ["mine": .bool(true)], limit: 1, cursor: .none),
                                  cursor: nil, valid: true), .refused("argument mine"))
    }
}

/// A waiting read's answer, when it comes.
actor Answer {
    private var page: EventPage?
    private var waiter: CheckedContinuation<Void, Never>?

    var isGiven: Bool { page != nil }

    func give(_ page: EventPage) {
        self.page = page
        wake()
    }

    private func wake() {
        waiter?.resume()
        waiter = nil
    }

    /// The answer, within `time`; past it the read is cancelled, and that is a violation: a waiting
    /// reader is answered, at the latest when its wait is over.
    func within(_ time: Duration, else reading: Task<Void, Never>) async throws -> EventPage {
        if page == nil {
            let timeout = Task {
                try? await Task.sleep(for: time)
                if !Task.isCancelled { self.wake() }
            }
            await withCheckedContinuation { waiter = $0 }
            timeout.cancel()
        }
        guard let page else {
            reading.cancel()
            try Oracle.require(false, "A waiting reader is answered, at the latest when its wait is over",
                               observed: "no answer in \(time)")
            throw CancellationError()
        }
        return page
    }
}

private extension AgentEventStream {
    /// Appends `events` with no one else getting a turn between them.
    func append(together events: [(String, [String: JSONValue], UUID?)]) {
        for (name, data, session) in events { append(name, data, session: session) }
    }

    /// Appends `count` events with no one else getting a turn between them.
    func flood(_ name: String, count: Int) {
        for _ in 0..<count { append(name, [:], session: nil) }
    }
}

/// The stream's bounds, apart from the oracle.
final class AgentEventStreamTests: XCTestCase {
    func testAWaitingReaderWhoseReadIsCancelledIsAnsweredAtOnce() async throws {
        let stream = AgentEventStream(capacity: 4, launch: "0000abcd")
        let answer = Answer()
        let reading = Task { await answer.give(await stream.read(after: nil, limit: 4, waiting: 30) { _ in true }) }
        for _ in 0..<2000 where await stream.waitingReaders == 0 { try await Task.sleep(for: .milliseconds(1)) }
        let waiting = await stream.waitingReaders
        XCTAssertEqual(waiting, 1)
        reading.cancel()
        // Answered within 5 s, not its 30: or `within` fails the test.
        let page = try await answer.within(.seconds(5), else: reading)
        XCTAssertTrue(page.events.isEmpty)
        let left = await stream.waitingReaders
        XCTAssertEqual(left, 0, "no reader left waiting")
    }

    func testALaunchIsEightHexDigits() {
        for _ in 0..<200 {
            let launch = AgentEventStream.newLaunch()
            XCTAssertEqual(launch.count, 8, launch)
            XCTAssertNotNil(UInt32(launch, radix: 16), launch)
        }
    }

    func testAStreamKeepsAtLeastOneEvent() async {
        let stream = AgentEventStream(capacity: 0, launch: "0000abcd")
        XCTAssertEqual(stream.capacity, 1)
        await stream.append("b.one", [:], session: nil)
        await stream.append("b.one", [:], session: nil)
        let page = await stream.read(after: nil, limit: 10) { _ in true }
        XCTAssertEqual(page.events.map(\.token), [2], "the newest kept")
    }

    /// Events leave the stream between the one that wakes a reader and its read: it starts after them.
    func testAGapThatComesWhileAReaderWakesIsWhereItStarts() async throws {
        let stream = AgentEventStream(capacity: 2, launch: "0000abcd")
        let answer = Answer()
        let reading = Task { await answer.give(await stream.read(after: nil, limit: 4, waiting: 30) { _ in true }) }
        for _ in 0..<2000 where await stream.waitingReaders == 0 { try await Task.sleep(for: .milliseconds(1)) }
        await stream.flood("b.one", count: 5)
        let page = try await answer.within(.seconds(5), else: reading)
        XCTAssertTrue(page.truncated)
        XCTAssertEqual(page.events.map(\.token), [4, 5])
        XCTAssertEqual(page.start, stream.cursor(at: 3), "the oldest kept, not where it asked from")
    }

    /// An argument two events take, each its own values.
    func testASharedArgumentIsReadByEachEventsOwnValues() throws {
        let catalogue = EventCatalogue([
            EventType("a.one", "", arguments: [EventArgument("k", .equals("k"), "", values: ["x"])], fields: []),
            EventType("a.two", "", arguments: [EventArgument("k", .onlyTrue("k"), "")], fields: []),
        ])
        let matches = try catalogue.filter(catalogue.types, arguments: ["k": .string("x")], session: nil)
        XCTAssertFalse(matches(EventOccurrence(token: 1, name: "a.two", timestamp: Date(), data: [:], session: nil)),
                       "a.two does not take a text: none of its events")
        XCTAssertThrowsError(try catalogue.filter(catalogue.types, arguments: ["k": .int(1)], session: nil)) { error in
            XCTAssertEqual(error as? EventReadError, .notAValue(argument: "k", expected: "one of x, or true or false"))
        }
    }
}

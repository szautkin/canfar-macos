// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import OracleKit
import VerbinalKit
import XCTest
@testable import Verbinal

/// Plan 96 O6, tier 1: what happens in the app, as `list_events` tells it. The world is the real
/// session-log hub with its sources — a request ledger, the activity bar's registry, the change and
/// decision logs, a proposal store and its event log, the sign-in's observers — driven as calls drive
/// them, under a session's cause; and the real tool, read by two sessions and the person. Every word a
/// person or a service could have written is planted as CANARY.
@MainActor
final class AppEventsOracleTests: XCTestCase {

    // MARK: Histories

    enum Answer: CustomStringConvertible {
        case status(Int)
        case error(URLError.Code)
        var description: String {
            switch self {
            case .status(let status): "HTTP \(status)"
            case .error(let code): "URLError \(code.rawValue)"
            }
        }
    }

    enum Ending: String { case succeed, fail, abandon }

    enum Resolution: CustomStringConvertible {
        case applied(ApplyActor), rejected, withdrawn, failed
        var description: String {
            switch self {
            case .applied(let by): "applied by \(by.rawValue)"
            case .rejected: "rejected"
            case .withdrawn: "withdrawn"
            case .failed: "failed"
            }
        }
    }

    enum CursorChoice: String { case last, none, now, foreign, garbage }

    struct Read: CustomStringConvertible {
        /// 0 or 1: a session's; nil: a reader with no session.
        let reader: Int?
        let names: [String]?
        let arguments: [String: JSONValue]
        let cursor: CursorChoice
        let limit: Int
        /// It waits, and this happens while it does.
        var during: Step?

        var description: String {
            let who = reader.map { "session \($0 == 0 ? "A" : "B")" } ?? "no session"
            let args = arguments.keys.sorted().map { key -> String in
                switch arguments[key]! {
                case .string(let text): "\(key) \(text)"
                case .bool(let on): "\(key) \(on)"
                case .int(let n): "\(key) \(n)"
                default: key
                }
            }
            let given = args.isEmpty ? "" : " [\(args.joined(separator: ", "))]"
            let wait = during.map { ", waiting while: \($0)" } ?? ""
            return "\(who) reads \(names?.joined(separator: ", ") ?? "everything")\(given), \(limit) at most, cursor \(cursor)\(wait)"
        }
    }

    indirect enum Step: CustomStringConvertible {
        case request(Int?, url: Int, Answer)
        /// A request made for task #n's work: while it is on the bar, or after (plan 97 tier 2).
        case work(task: Int, url: Int, Answer)
        /// A session's call of a tool, which asks a service: one of Verbinal's tools, or a guide tool, whose
        /// name is the person's words (plan 97 tier 2).
        case call(Int, tool: String, url: Int, Answer)
        case begin(Int?, TaskKind)
        case pause(task: Int, by: Initiator)
        case resume(task: Int)
        case end(task: Int, Ending)
        /// Counted, n of n: what the registry applies at once.
        case count(task: Int, Int)
        case change(Int?, kind: String, failed: Bool)
        case decision(Int?, Decision.Rule)
        case propose(Int?, kind: String)
        case resolve(proposal: Int, Resolution)
        case hints(set: Int, UIHintDismissal)
        case auth(signedIn: Bool)
        case read(Read)

        var description: String {
            func by(_ session: Int?) -> String { session.map { $0 == 0 ? "A" : "B" } ?? "the person" }
            switch self {
            case .request(let session, let url, let answer): return "\(by(session)) asks \(services[url]): \(answer)"
            case .work(let task, let url, let answer): return "task #\(task)'s work asks \(services[url]): \(answer)"
            case .call(let session, let tool, let url, let answer):
                return "\(by(session)) calls \(tool), which asks \(services[url]): \(answer)"
            case .begin(let session, let kind): return "\(by(session)) begins \(kind.rawValue) work"
            case .pause(let task, let who): return "task #\(task) paused by \(who.rawValue)"
            case .resume(let task): return "task #\(task) resumed"
            case .end(let task, let ending): return "task #\(task) ends: \(ending.rawValue)"
            case .count(let task, let n): return "task #\(task) counts \(n) of \(n)"
            case .change(let session, let kind, let failed): return "\(by(session)) \(failed ? "fails at" : "makes") \(kind)"
            case .decision(let session, let rule): return "decision \(rule.rawValue) in \(by(session))'s work"
            case .propose(let session, let kind): return "\(by(session)) proposes \(kind)"
            case .resolve(let proposal, let how): return "proposal #\(proposal) \(how)"
            case .hints(let set, let how): return "hint set s\(set) gone: \(how.rawValue)"
            case .auth(let signedIn): return signedIn ? "the person signs in" : "the person signs out"
            case .read(let read): return read.description
            }
        }
    }

    struct History: CustomStringConvertible {
        let capacity: Int
        let steps: [Step]
        var description: String { "keeping \(capacity): " + steps.map(\.description).joined(separator: "; ") }
    }

    nonisolated static let urls = ["https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/argus/sync",
                       "https://ws-uv.canfar.net/skaha/v1/session",
                       "https://vizier.cds.unistra.fr/viz-bin/votable"]
    nonisolated static let services = urls.map { RequestService.of(URL(string: $0)).id }
    static let answers: [Answer] = [.status(200), .status(200), .status(404), .status(503), .status(500), .status(401),
                                    .error(.timedOut), .error(.cancelled)]
    static let changeKinds = ["delete_session", "vospace_mkdir"]
    /// Verbinal's own tools, and a guide tool: its name is the person's.
    static let ownTools = ["search_observations", "list_sessions"]
    static let tools = ownTools + ["canary_guide"]
    static let sessionChoice = Gen<Int?>.element(of: [0, 0, 1, nil])

    static let event: Gen<Step> = Gen<Step>.weighted([
        (4, sessionChoice.flatMap { who in Gen<Int>.int(0...2).flatMap { url in
            Gen<Answer>.element(of: answers).map { Step.request(who, url: url, $0) } } }),
        (2, sessionChoice.flatMap { who in Gen<TaskKind>.element(of: [.launch, .download, .storage]).map { Step.begin(who, $0) } }),
        (2, Gen<Int>.int(0...3).flatMap { task in Gen<Int>.int(0...2).flatMap { url in
            Gen<Answer>.element(of: answers).map { Step.work(task: task, url: url, $0) } } }),
        (1, Gen<Int>.int(0...1).flatMap { who in Gen<String>.element(of: tools).flatMap { tool in
            Gen<Int>.int(0...2).flatMap { url in Gen<Answer>.element(of: answers).map { Step.call(who, tool: tool, url: url, $0) } } } }),
        (1, Gen<Int>.int(0...3).flatMap { task in Gen<Initiator>.element(of: [.person, .assistant]).map { Step.pause(task: task, by: $0) } }),
        (1, Gen<Int>.int(0...3).map { Step.resume(task: $0) }),
        (2, Gen<Int>.int(0...3).flatMap { task in Gen<Ending>.element(of: [.succeed, .fail, .abandon]).map { Step.end(task: task, $0) } }),
        (1, Gen<Int>.int(0...3).flatMap { task in Gen<Int>.int(1...300).map { Step.count(task: task, $0) } }),
        (2, sessionChoice.flatMap { who in Gen<String>.element(of: changeKinds).flatMap { kind in
            Gen<Bool>.bool.map { Step.change(who, kind: kind, failed: $0) } } }),
        (1, sessionChoice.flatMap { who in Gen<Decision.Rule>.element(of: Decision.Rule.allCases).map { Step.decision(who, $0) } }),
        (2, sessionChoice.flatMap { who in Gen<String>.element(of: changeKinds).map { Step.propose(who, kind: $0) } }),
        (2, Gen<Int>.int(0...3).flatMap { proposal in
            Gen<Resolution>.element(of: [.applied(.person), .applied(.autoApply), .rejected, .withdrawn, .failed])
                .map { Step.resolve(proposal: proposal, $0) } }),
        (1, Gen<Int>.int(1...2).flatMap { set in Gen<UIHintDismissal>.element(of: [.closed, .timedOut, .escape])
            .map { Step.hints(set: set, $0) } }),
        (1, Gen<Bool>.bool.map { Step.auth(signedIn: $0) }),
    ])

    static let nameChoices: [[String]?] = [nil, nil, ["request.finished"], ["service.*"], ["activity.*"], ["change.made"],
                                           ["decision.made", "signin.changed"], ["proposal.*"], ["hints.dismissed"],
                                           ["proposal.applied", "activity.finished"], ["nothing.*"]]
    nonisolated static let argumentChoices: [(String, JSONValue)] = [
        ("mine", .bool(false)), ("mine", .bool(false)), ("mine", .bool(true)), ("mine", .string("yes")),
        ("service", .string(services[0])), ("service", .string(services[2])),
        ("startedBy", .string("person")), ("startedBy", .string("assistant")), ("startedBy", .string("robot")),
        ("failedOnly", .bool(true)), ("kind", .string("delete_session")), ("kind", .string("launch")),
        ("rule", .string("heldForPerson")), ("rule", .string("nope")), ("set", .string("s1")),
        ("task", .int(1)), ("task", .int(2)), ("task", .string("one")),
    ]

    static let read: Gen<Read> = Gen<Int?>.element(of: [0, 0, 1, nil]).flatMap { reader in
        Gen<[String]?>.element(of: nameChoices).flatMap { names in
            Gen<Int>.int(0...(argumentChoices.count - 1)).array(0...2).flatMap { picked in
                Gen<CursorChoice>.weighted([(8, .constant(.last)), (2, .constant(.none)), (2, .constant(.now)),
                                            (1, .constant(.foreign)), (1, .constant(.garbage))]).flatMap { cursor in
                    Gen<Int>.int(1...5).flatMap { limit in
                        Gen<Step?>.weighted([(6, .constant(nil)), (1, event.map(Optional.some))]).map { during in
                            var arguments: [String: JSONValue] = [:]
                            for index in picked { arguments[argumentChoices[index].0] = argumentChoices[index].1 }
                            return Read(reader: reader, names: names, arguments: arguments, cursor: cursor, limit: limit,
                                        during: during)
                        }
                    }
                }
            }
        }
    }

    static let histories: Gen<History> = Gen<Int>.int(3...12).flatMap { capacity in
        Gen<Step>.weighted([(5, event), (2, read.map(Step.read))]).array(1...24).map { History(capacity: capacity, steps: $0) }
    }

    static func reads(_ names: [String]?, by reader: Int? = 0, _ arguments: [String: JSONValue] = [:],
                      cursor: CursorChoice = .last, limit: Int = 5, during: Step? = nil) -> Step {
        .read(Read(reader: reader, names: names, arguments: arguments, cursor: cursor, limit: limit, during: during))
    }

    // MARK: The laws

    static let e2 = OracleLaw(
        "E2",
        "A subscriber gets exactly the events that match its name and arguments: none missing, none extra.",
        authority: "Plan 96 E2 and D3 (a), the person, 2026-12-16: by default a session hears what its own calls caused "
            + "for services, activity, changes and proposals, and everything else; an argument widens it. The Events "
            + "extension (SEP-3415): truncated is the one signal of events skipped; a page's cursor is where the next starts.",
        limits: ["Tier 1: list_events over the stream the session log's hub feeds, one launch of Verbinal.",
                 "What happened is what the sources say: the ledger's records, the registry's tasks, the store's proposals.",
                 "Without a cursor a read starts at the oldest event kept; `now` at the newest."])

    static let e5 = OracleLaw(
        "E5",
        "A payload holds ids, states, numbers and the app's own words, never text a service or another person wrote.",
        authority: "Plan 96 E5 and D6 (a), the person, 2026-12-16: events can wake an assistant while the person is away; "
            + "names and messages stay with the tools that read them.",
        limits: ["Tier 1's sources. Every free text they carry — a reason, a name, a label, a stage, a message, a summary, "
                    + "a sentence, a subject, a failure, the person's user name — is planted as CANARY.",
                 "Each payload is held to its type's declared fields, their kinds and their words."])

    static let e2Cases: [OracleCase<History>] = [
        OracleCase("another session's request, by default not mine",
                   History(capacity: 12, steps: [.request(1, url: 1, .status(200)), .request(0, url: 0, .status(200)),
                                                 reads(["request.finished"], cursor: .none),
                                                 reads(["request.finished"], ["mine": .bool(false)], cursor: .none)]),
                   reaches: ["another's work left out", "everyone's work"]),
        OracleCase("a service failing, then back",
                   History(capacity: 12, steps: [.request(nil, url: 1, .status(503)), .request(nil, url: 1, .status(500)),
                                                 .request(nil, url: 1, .status(503)), .request(nil, url: 1, .status(200)),
                                                 reads(["service.*"], cursor: .none)]),
                   reaches: ["a service failing", "a service back"]),
        OracleCase("a service failing by timeouts",
                   History(capacity: 12, steps: [.request(nil, url: 2, .error(.timedOut)), .request(nil, url: 2, .error(.timedOut)),
                                                 .request(nil, url: 2, .error(.timedOut)), reads(["service.failing"], cursor: .none)]),
                   reaches: ["a service failing"]),
        OracleCase("work paused, resumed and ended",
                   History(capacity: 12, steps: [.begin(0, .download), .pause(task: 0, by: .person), .resume(task: 0),
                                                 .end(task: 0, .fail), reads(["activity.*"], cursor: .none)]),
                   reaches: ["activity paused", "activity resumed", "activity finished"]),
        OracleCase("work counted",
                   History(capacity: 12, steps: [.begin(0, .download), .count(task: 0, 120), .pause(task: 0, by: .assistant),
                                                 .end(task: 0, .succeed), reads(["activity.*"], cursor: .none)]),
                   reaches: ["a count told"]),
        OracleCase("my proposal, from arrival to applied",
                   History(capacity: 12, steps: [.propose(0, kind: "delete_session"), .resolve(proposal: 0, .failed),
                                                 .resolve(proposal: 0, .applied(.person)), reads(["proposal.*"], cursor: .none)]),
                   reaches: ["a proposal applied"]),
        OracleCase("the sign-in renewed, by a decision",
                   History(capacity: 12, steps: [.auth(signedIn: true), .decision(nil, .signedInAgain),
                                                 reads(["signin.changed"], cursor: .none)]),
                   reaches: ["a sign-in told"]),
        OracleCase("a change's kind, read among every event",
                   History(capacity: 12, steps: [.change(0, kind: "delete_session", failed: false), .begin(0, .launch),
                                                 reads(nil, ["kind": .string("delete_session")], cursor: .none)]),
                   reaches: ["a value one event takes"]),
        OracleCase("from now",
                   History(capacity: 12, steps: [.change(0, kind: "vospace_mkdir", failed: false),
                                                 reads(["change.made"], cursor: .now),
                                                 .change(0, kind: "vospace_mkdir", failed: true), reads(["change.made"])]),
                   reaches: ["from now"]),
        OracleCase("a wait woken by the event",
                   History(capacity: 12, steps: [reads(["proposal.*"], cursor: .now, during: .propose(0, kind: "vospace_mkdir"))]),
                   reaches: ["a wait woken"]),
        OracleCase("events dropped while away",
                   History(capacity: 3, steps: [reads(nil, ["mine": .bool(false)], cursor: .now),
                                                .hints(set: 1, .closed), .hints(set: 2, .escape), .auth(signedIn: true),
                                                .auth(signedIn: false), reads(nil, ["mine": .bool(false)])]),
                   reaches: ["a gap told"]),
        OracleCase("an argument the named events do not take",
                   History(capacity: 12, steps: [reads(["signin.changed"], ["mine": .bool(false)], cursor: .none)]),
                   reaches: ["a read refused"]),
        // Plan 97 tier 2 (D3 a): what an operation's events say, from the QA review of 2026-12-17.
        OracleCase("a line's requests, named by its kind and counted at its end",
                   History(capacity: 12, steps: [.begin(0, .download), .work(task: 0, url: 1, .status(200)),
                                                 .work(task: 0, url: 0, .status(200)),
                                                 .work(task: 0, url: 1, .status(503)), .end(task: 0, .succeed),
                                                 .work(task: 0, url: 0, .status(200)),
                                                 reads(["request.finished", "activity.finished"], cursor: .none)]),
                   reaches: ["a request for a line on the bar", "a line's requests counted"]),
        OracleCase("a call's tool named, a guide tool's not",
                   History(capacity: 12, steps: [.call(0, tool: "search_observations", url: 0, .status(200)),
                                                 .call(0, tool: "canary_guide", url: 0, .status(200)),
                                                 reads(["request.finished"], cursor: .none)]),
                   reaches: ["a tool named", "a guide tool not named"]),
        OracleCase("one line of the bar, by its number",
                   History(capacity: 12, steps: [.begin(0, .download), .begin(0, .launch), .end(task: 1, .succeed),
                                                 .end(task: 0, .fail), reads(["activity.*"], ["task": .int(1)], cursor: .none)]),
                   reaches: ["one line read"]),
    ]

    static let e5Cases: [OracleCase<History>] = [
        OracleCase("every source, read by everyone",
                   History(capacity: 40, steps: [.request(0, url: 1, .status(401)), .begin(0, .storage),
                                                 .pause(task: 0, by: .assistant), .resume(task: 0), .end(task: 0, .fail),
                                                 .change(1, kind: "delete_session", failed: true),
                                                 .decision(0, .heldForPerson), .propose(0, kind: "vospace_mkdir"),
                                                 .resolve(proposal: 0, .failed), .resolve(proposal: 0, .rejected),
                                                 .hints(set: 1, .timedOut), .auth(signedIn: true),
                                                 .decision(nil, .signInLost), .begin(1, .download),
                                                 .work(task: 1, url: 2, .error(.timedOut)),
                                                 .call(0, tool: "canary_guide", url: 0, .status(200)),
                                                 .call(1, tool: "list_sessions", url: 1, .status(200)), .end(task: 1, .succeed),
                                                 reads(nil, ["mine": .bool(false)], cursor: .none, limit: 5),
                                                 reads(nil, ["mine": .bool(false)], limit: 5),
                                                 reads(nil, ["mine": .bool(false)], limit: 5),
                                                 reads(nil, ["mine": .bool(false)], limit: 5),
                                                 reads(nil, ["mine": .bool(false)], limit: 5)]),
                   reaches: ["request told", "activity told", "change told", "decision told", "proposal told", "hints told",
                             "signin told", "a request for a line on the bar", "a tool named", "a guide tool not named"]),
    ]

    func testE2AReaderGetsExactlyTheEventsThatMatch() async {
        await Oracle.run(Self.e2, in: self, histories: Self.histories, cases: Self.e2Cases, runs: 100, shrinkBudget: 150,
                         describe: \.description) { history, context in
            try await World(history, checking: .e2).run(context)
        }
    }

    func testE5APayloadHoldsNoOutsideWords() async {
        await Oracle.run(Self.e5, in: self, histories: Self.histories, cases: Self.e5Cases, runs: 100, shrinkBudget: 150,
                         describe: \.description) { history, context in
            try await World(history, checking: .e5).run(context)
        }
    }

    // MARK: The model

    /// An event that happened, as the model expects it told: its name, the data it knows, whose work it was.
    struct Expected {
        let name: String
        let key: [String: JSONValue]
        let session: Int?
        /// The step it happened in began, and ended.
        let from: Date
        var to = Date.distantFuture
    }

    /// What each event takes, said again apart from the catalogue: plan 96's table and D3 (a).
    enum Takes {
        case equals(String, field: String, values: [String]?)
        case mine
        case onlyTrue(String, field: String)
        /// A whole number: a line of the activity bar (plan 97 tier 2).
        case number(String, field: String)

        var name: String {
            switch self {
            case .equals(let name, _, _), .onlyTrue(let name, _), .number(let name, _): name
            case .mine: "mine"
            }
        }

        func accepts(_ value: JSONValue) -> Bool {
            switch self {
            case .equals(_, _, let values):
                guard case .string(let text) = value else { return false }
                return values?.contains(text) ?? true
            case .mine, .onlyTrue:
                if case .bool = value { return true }
                return false
            case .number:
                if case .int = value { return true }
                return false
            }
        }
    }

    static let initiators = ["person", "assistant", "app"]
    static let taskKinds = ["discovery", "launch", "session", "compute", "storage", "download", "research", "answer", "analysis"]
    static let rules = ["appliedAtOnce", "heldForPerson", "retried", "notRetried", "stoppedWaiting", "signedInAgain",
                        "signInKept", "signInLost", "serviceMoved", "syncWoken"]

    static let table: [(String, [Takes])] = {
        let service = Takes.equals("service", field: "service", values: nil)
        let startedBy = Takes.equals("startedBy", field: "startedBy", values: initiators)
        let activity: [Takes] = [.equals("kind", field: "kind", values: taskKinds), .number("task", field: "task"), .mine]
        let proposal: [Takes] = [.equals("kind", field: "kind", values: nil), .mine]
        return [
            ("request.finished", [service, startedBy, .mine, .onlyTrue("failedOnly", field: "failed")]),
            ("service.failing", [service]), ("service.recovered", [service]),
            ("activity.started", activity), ("activity.paused", activity), ("activity.resumed", activity),
            ("activity.finished", activity),
            ("change.made", [.equals("kind", field: "kind", values: nil), startedBy, .mine]),
            ("decision.made", [.equals("rule", field: "rule", values: rules)]),
            ("proposal.arrived", proposal), ("proposal.applied", proposal), ("proposal.rejected", proposal),
            ("proposal.withdrawn", proposal), ("proposal.failed", proposal), ("proposal.expired", proposal),
            ("hints.dismissed", [.equals("set", field: "set", values: nil)]),
            ("signin.changed", []),
        ]
    }()

    enum Owed {
        case page(tokens: [Int], cursor: Int, truncated: Bool, hasMore: Bool)
        case refused(String)
    }

    static func owed(_ read: Read, events: [Expected], capacity: Int, after token: Int?, valid: Bool) -> Owed {
        let takes = Dictionary(uniqueKeysWithValues: table)
        var chosen: [String] = []
        for name in read.names ?? table.map(\.0) {
            let found = name.hasSuffix(".*") ? table.map(\.0).filter { $0.hasPrefix(String(name.dropLast(1))) } : takes[name].map { _ in [name] } ?? []
            if found.isEmpty { return .refused("no event \(name)") }
            chosen += found.filter { !chosen.contains($0) }
        }
        for (name, value) in read.arguments {
            let declared = chosen.flatMap { takes[$0]! }.filter { $0.name == name }
            if declared.isEmpty { return .refused("argument \(name)") }
            if !declared.contains(where: { $0.accepts(value) }) { return .refused("\(name)'s value") }
        }
        func matches(_ event: Expected) -> Bool {
            guard chosen.contains(event.name) else { return false }
            for take in takes[event.name]! {
                switch take {
                case .equals(let name, let field, _):
                    if let wanted = read.arguments[name], event.key[field] != wanted { return false }
                case .mine:
                    var on = true
                    if case .bool(let given)? = read.arguments["mine"] { on = given }
                    if on, read.reader == nil || event.session != read.reader { return false }
                case .onlyTrue(let name, let field):
                    if case .bool(true)? = read.arguments[name], event.key[field] != .bool(true) { return false }
                case .number(let name, let field):
                    if let wanted = read.arguments[name], event.key[field] != wanted { return false }
                }
            }
            return true
        }
        let head = events.count
        let floor = max(0, head - capacity)
        var start = floor
        var truncated = false
        if let token, valid, token <= head {
            start = max(token, floor)
            truncated = token < floor
        } else if !valid {
            truncated = true
        }
        let after = (start..<head).filter { matches(events[$0]) }.map { $0 + 1 }
        if after.count > read.limit {
            return .page(tokens: Array(after.prefix(read.limit)), cursor: after[read.limit] - 1, truncated: truncated, hasMore: true)
        }
        return .page(tokens: after, cursor: head, truncated: truncated, hasMore: false)
    }

    // MARK: The world

    enum Checking { case e2, e5 }

    @MainActor
    final class World {
        let history: History
        let checking: Checking
        let sessions = [UUID(), UUID()]
        let ledger = RequestLedger()
        let changes = ChangeLog()
        let decisions = DecisionLog()
        let registry = TaskRegistry()
        let log = EventLog()
        let auth = Observers<AuthLifecycleController.Event>()
        let store: InMemoryProposalStore
        let stream: AgentEventStream
        let hub: AppEventHub
        let directory: URL

        var expected: [Expected] = []
        var tasks: [(handle: TaskHandle, kind: TaskKind, session: Int?, state: TaskProgress, links: [String: JSONValue],
                     cause: Cause, by: Initiator)] = []
        /// What each task has counted, by its number.
        var counts: [Int: Int] = [:]
        /// The requests made for each task while on the bar, and those that failed, by its number.
        var made: [Int: (all: Int, failed: Int)] = [:]

        /// What an activity event of task `i` names besides its state: its cause's links, its count.
        func said(_ i: Int) -> [String: JSONValue] {
            var said = tasks[i].links
            if let n = counts[tasks[i].handle.id] { said["done"] = .int(n); said["total"] = .int(n) }
            return said
        }
        /// When the step under way began.
        var stepFrom = Date()
        /// The task numbers causes are planted with.
        var planted = 900
        var proposals: [(id: UUID, kind: String, session: Int?, pending: Bool)] = []
        var cursor: String?
        static let launch = "0000feed"

        init(_ history: History, checking: Checking) {
            self.history = history
            self.checking = checking
            directory = FileManager.default.temporaryDirectory.appendingPathComponent("events-\(UUID().uuidString)")
            store = InMemoryProposalStore(eventLog: log)
            stream = AgentEventStream(capacity: history.capacity, launch: Self.launch)
            hub = AppEventHub(store: SessionLogStore(directory: directory),
                              sources: .init(requests: ledger, changes: changes, decisions: decisions, proposals: log.observers,
                                             tasks: registry.events, auth: auth),
                              stream: stream,
                              header: { session, client in
                                  SessionLogHeader(session: session, client: client, opened: Date(), app: "?", buildCommit: nil,
                                                   macOS: "?", endpoints: [:], overridden: [], autoApply: false, signedIn: false)
                              })
        }

        deinit { try? FileManager.default.removeItem(at: directory) }

        func run(_ context: OracleContext) async throws {
            for step in history.steps {
                if case .read(let read) = step {
                    try await self.read(read, context)
                } else {
                    await perform(step, context)
                }
            }
        }

        // MARK: Doing

        /// An assistant's work is its call's, and links a proposal being applied and the task it runs in —
        /// a change only a task: one applying a proposal is told by its apply.
        func cause(_ session: Int?, proposal: Bool = true) -> (Cause, Initiator) {
            guard let session else { return (Cause(), .person) }
            planted += 1
            return (Cause(why: "CANARY why of \(session)", session: sessions[session], call: UUID(),
                          proposal: proposal ? UUID() : nil, task: planted), .assistant)
        }

        /// The ids an event of work under `cause` names, as the session log links them.
        func links(_ cause: Cause) -> [String: JSONValue] {
            var links: [String: JSONValue] = [:]
            links["call"] = cause.call.map { .string($0.uuidString) }
            links["proposal"] = cause.proposal.map { .string($0.uuidString) }
            links["task"] = cause.task.map(JSONValue.int)
            return links
        }

        func expect(_ name: String, _ key: [String: JSONValue], _ session: Int?) {
            expected.append(Expected(name: name, key: key, session: session, from: stepFrom))
        }

        /// A request under `cause`, answered as `answer`, and the events it is told by: `more` is what its data
        /// says besides its record and links. Whether it failed.
        func request(_ url: Int, _ answer: Answer, cause: Cause, by: Initiator, session: Int?,
                     more: [String: JSONValue] = [:], _ context: OracleContext) async -> Bool {
            let service = RequestService.of(URL(string: AppEventsOracleTests.urls[url])).id
            let wasFailing = ledger.isFailing(service)
            await Initiator.$current.withValue(by) {
                await Cause.$current.withValue(cause) {
                    _ = try? await ledger.send(URLRequest(url: URL(string: AppEventsOracleTests.urls[url])!)) { request in
                        switch answer {
                        case .status(let status):
                            return (Data("CANARY body".utf8),
                                    HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
                        case .error(let code):
                            throw URLError(code, userInfo: [NSLocalizedDescriptionKey: "CANARY failure"])
                        }
                    }
                }
            }
            guard let record = ledger.recent(1).last, let outcome = record.outcome else { return false }
            var key: [String: JSONValue] = ["request": .int(record.id), "service": .string(service),
                                            "outcome": .string(outcome.rawValue),
                                            "failed": .bool(outcome != .ok && outcome != .cancelled),
                                            "startedBy": .string(by.rawValue)]
            var code: [String: JSONValue] = [:]
            switch answer {
            case .status(let status): code["status"] = .int(status)
            case .error(let error): code["error"] = .int(error.rawValue)
            }
            key.merge(code) { $1 }
            key.merge(links(cause)) { $1 }
            key.merge(more) { $1 }
            expect("request.finished", key, session)
            context.reach("request told")
            switch (wasFailing, ledger.isFailing(service)) {
            case (false, true):
                expect("service.failing", ["service": .string(service), "request": .int(record.id)].merging(code) { $1 }, nil)
            case (true, false):
                expect("service.recovered", ["service": .string(service), "request": .int(record.id)], nil)
            default: break
            }
            return outcome != .ok && outcome != .cancelled
        }

        func perform(_ step: Step, _ context: OracleContext) async {
            // Steps apart by more than a timestamp's millisecond, so a time from another step shows.
            try? await Task.sleep(for: .milliseconds(3))
            stepFrom = Date()
            let first = expected.count
            defer { for index in first..<expected.count { expected[index].to = Date() } }
            switch step {
            case .request(let session, let url, let answer):
                let (cause, by) = cause(session)
                _ = await request(url, answer, cause: cause, by: by, session: session, context)
            case .work(let index, let url, let answer):
                guard !tasks.isEmpty else { return }
                let i = index % tasks.count
                var cause = tasks[i].cause
                cause.task = tasks[i].handle.id
                // While on the bar, a request names its line's kind of work, and is counted for its end.
                let onTheBar = tasks[i].state == .running || tasks[i].state == .paused
                let failed = await request(url, answer, cause: cause, by: tasks[i].by, session: tasks[i].session,
                                           more: onTheBar ? ["taskKind": .string(tasks[i].kind.rawValue)] : [:], context)
                guard onTheBar else { return }
                made[tasks[i].handle.id, default: (0, 0)].all += 1
                if failed { made[tasks[i].handle.id, default: (0, 0)].failed += 1 }
                context.reach("a request for a line on the bar")
            case .call(let session, let tool, let url, let answer):
                var (cause, by) = cause(session)
                cause.proposal = nil
                await hub.callBegan(sessions[session], call: cause.call!, tool: tool)
                let own = AppEventsOracleTests.ownTools.contains(tool)
                _ = await request(url, answer, cause: cause, by: by, session: session,
                                  more: own ? ["tool": .string(tool)] : [:], context)
                context.reach(own ? "a tool named" : "a guide tool not named")
            case .begin(let session, let kind):
                let (cause, by) = cause(session)
                let handle = registry.begin(kind, "CANARY label", by: by, why: "CANARY why", cause: cause,
                                            pausing: .init(pause: { _ in }, resume: { _ in }))
                handle.stage("CANARY stage")
                // The task names itself; its cause's call and proposal.
                let linked = links(cause).filter { $0.key != "task" }
                tasks.append((handle, kind, session, .running, linked, cause, by))
                expect("activity.started", ["task": .int(handle.id), "kind": .string(kind.rawValue),
                                            "progress": .string("running"), "startedBy": .string(by.rawValue)]
                                            .merging(linked) { $1 }, session)
                context.reach("activity told")
            case .pause(let index, let by):
                guard !tasks.isEmpty else { return }
                let i = index % tasks.count
                _ = registry.pause(tasks[i].handle.id, by: by, why: "CANARY pause")
                guard tasks[i].state == .running else { return }
                tasks[i].state = .paused
                expect("activity.paused", ["task": .int(tasks[i].handle.id), "kind": .string(tasks[i].kind.rawValue),
                                           "progress": .string("paused"), "by": .string(by.rawValue)]
                                           .merging(said(i)) { $1 }, tasks[i].session)
            case .resume(let index):
                guard !tasks.isEmpty else { return }
                let i = index % tasks.count
                _ = registry.resume(tasks[i].handle.id, by: .person, why: "CANARY resume")
                guard tasks[i].state == .paused else { return }
                tasks[i].state = .running
                expect("activity.resumed", ["task": .int(tasks[i].handle.id), "kind": .string(tasks[i].kind.rawValue),
                                            "progress": .string("running"), "by": .string("person")]
                                            .merging(said(i)) { $1 }, tasks[i].session)
            case .end(let index, let ending):
                guard !tasks.isEmpty else { return }
                let i = index % tasks.count
                let progress: TaskProgress
                switch ending {
                case .succeed: tasks[i].handle.succeed("CANARY note"); progress = .succeeded
                case .fail: tasks[i].handle.fail("CANARY failure"); progress = .failed
                case .abandon: tasks[i].handle.abandon(); progress = .cancelled
                }
                guard tasks[i].state == .running || tasks[i].state == .paused else { return }
                tasks[i].state = progress
                let counted = made[tasks[i].handle.id] ?? (0, 0)
                expect("activity.finished", ["task": .int(tasks[i].handle.id), "kind": .string(tasks[i].kind.rawValue),
                                             "progress": .string(progress.rawValue), "requests": .int(counted.all),
                                             "failedRequests": .int(counted.failed)].merging(said(i)) { $1 },
                       tasks[i].session)
            case .count(let index, let n):
                guard !tasks.isEmpty else { return }
                let i = index % tasks.count
                tasks[i].handle.count(n, of: n)
                guard tasks[i].state == .running || tasks[i].state == .paused else { return }
                counts[tasks[i].handle.id] = n
            case .change(let session, let kind, let failed):
                let (cause, by) = cause(session, proposal: false)
                // An assistant's change is tracked by a task of its own, not the one its cause ran in.
                let task = session.map { _ in planted + 1000 }
                Initiator.$current.withValue(by) {
                    Cause.$current.withValue(cause) {
                        if failed {
                            changes.failed(kind, "CANARY what", because: "CANARY failure", task: task)
                        } else {
                            changes.done(kind, "CANARY what", task: task)
                        }
                    }
                }
                var key: [String: JSONValue] = ["kind": .string(kind), "outcome": .string(failed ? "failed" : "done"),
                                                "startedBy": .string(by.rawValue)]
                key.merge(links(cause)) { $1 }
                key["task"] = task.map(JSONValue.int) ?? key["task"]
                expect("change.made", key, session)
                context.reach("change told")
            case .decision(let session, let rule):
                let (cause, by) = cause(session)
                Initiator.$current.withValue(by) {
                    decisions.record(rule, "CANARY sentence", subject: "CANARY subject", cause: cause)
                }
                expect("decision.made", ["rule": .string(rule.rawValue), "startedBy": .string(by.rawValue)]
                                            .merging(links(cause)) { $1 }, session)
                context.reach("decision told")
                let state: String? = switch rule {
                case .signedInAgain: "renewed"
                case .signInLost: "expired"
                case .signInKept: "offline"
                default: nil
                }
                if let state {
                    expect("signin.changed", ["state": .string(state)], nil)
                    context.reach("a sign-in told")
                    context.reach("signin told")
                }
            case .propose(let session, let kind):
                let origin: OperationOrigin = session.map { .external(clientID: "client \($0)") } ?? .user
                let proposal = PendingProposal(toolName: kind, kind: kind, summary: "CANARY summary", payload: Data(),
                                               origin: origin, why: "CANARY why", session: session.map { sessions[$0] })
                _ = await store.enqueue(proposal)
                proposals.append((proposal.id, kind, session, true))
                expect("proposal.arrived", ["proposal": .string(proposal.id.uuidString), "kind": .string(kind),
                                            "origin": .string(AuditOrigin.from(origin).tag)], session)
                context.reach("proposal told")
            case .resolve(let index, let how):
                guard !proposals.isEmpty else { return }
                let i = index % proposals.count
                let (id, kind, session, pending) = proposals[i]
                var key: [String: JSONValue] = ["proposal": .string(id.uuidString), "kind": .string(kind)]
                let name: String
                switch how {
                case .applied(let by):
                    _ = await store.markApplied(id, by: by)
                    key["appliedBy"] = .string(by.rawValue)
                    name = "proposal.applied"
                case .rejected:
                    _ = await store.markRejected(id)
                    name = "proposal.rejected"
                case .withdrawn:
                    _ = await store.withdraw(id)
                    name = "proposal.withdrawn"
                case .failed:
                    _ = await store.markApplyFailed(id, reason: "CANARY reason")
                    name = "proposal.failed"
                }
                guard pending else { return }
                if case .failed = how {} else { proposals[i].pending = false }
                expect(name, key, session)
                if case .applied = how { context.reach("a proposal applied") }
            case .hints(let set, let how):
                await log.append(.hintsDismissed(set: "s\(set)", how: how.rawValue))
                expect("hints.dismissed", ["set": .string("s\(set)"), "how": .string(how.rawValue)], nil)
                context.reach("hints told")
            case .auth(let signedIn):
                auth.notify(signedIn ? .signedIn("CANARY person") : .signedOut)
                expect("signin.changed", ["state": .string(signedIn ? "signedIn" : "signedOut")], nil)
                context.reach("signin told")
            case .read:
                break
            }
            await hub.settle()
        }

        // MARK: Reading

        struct Page: Decodable {
            let events: [Item]
            let cursor: String
            let truncated: Bool
            let hasMore: Bool
            struct Item: Decodable {
                let eventId: String
                let name: String
                let timestamp: String
                let data: [String: JSONValue]
            }
        }

        func read(_ read: Read, _ context: OracleContext) async throws {
            let given: String?
            switch read.cursor {
            case .last: given = cursor
            case .none: given = nil
            case .now: given = "now"
            case .foreign: given = "0000beef.\(expected.count)"
            case .garbage: given = "elsewhere"
            }
            let token: Int? = switch read.cursor {
            case .now: expected.count
            case .last: cursor.flatMap { Int($0.dropFirst(Self.launch.count + 1)) }
            default: nil
            }
            let valid = read.cursor != .foreign && read.cursor != .garbage
            let first = AppEventsOracleTests.owed(read, events: expected, capacity: history.capacity, after: token, valid: valid)

            var arguments: [String: Any] = ["max_events": read.limit]
            if let names = read.names { arguments["events"] = names }
            if !read.arguments.isEmpty {
                arguments["arguments"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(read.arguments))
            }
            if let given { arguments["cursor"] = given }
            let toolContext = AIToolContext(origin: .external(clientID: "oracle"), proposals: store, budget: ProposalBudget(),
                                            eventStream: stream, session: read.reader.map { sessions[$0] })

            var owed = first
            let result: ToolResult
            if let during = read.during, case .page(let tokens, let next, let gap, _) = first, tokens.isEmpty {
                arguments["wait_seconds"] = 0.3
                let body = try JSONSerialization.data(withJSONObject: arguments)
                let waiting = Task { await ListEventsTool().invoke(arguments: body, context: toolContext) }
                for _ in 0..<2000 where await stream.waitingReaders == 0 { try await Task.sleep(for: .milliseconds(1)) }
                await perform(during, context)
                result = await waiting.value
                // Owed: what came, read from where the first look stopped, any gap told.
                if case .page(let then, let cursor, let more, let hasMore) = AppEventsOracleTests.owed(
                    read, events: expected, capacity: history.capacity, after: next, valid: true) {
                    owed = .page(tokens: then, cursor: cursor, truncated: gap || more, hasMore: hasMore)
                    if !then.isEmpty { context.reach("a wait woken") }
                }
            } else {
                result = await ListEventsTool().invoke(arguments: try JSONSerialization.data(withJSONObject: arguments),
                                                       context: toolContext)
                if let during = read.during { await perform(during, context) }
            }

            switch (owed, result) {
            case (.refused, .failed(.invalidArgument)):
                context.reach("a read refused")
                return
            case (.refused(let why), _):
                try Oracle.require(checking != .e2, "A read with \(why) is refused, saying why", observed: "\(result)")
                return
            case (.page, .data(let bytes)):
                let page = try JSONDecoder().decode(Page.self, from: bytes)
                cursor = page.cursor
                if checking == .e2 { try checkMatching(page, owed, read, context) } else { try checkWords(page) }
            case (.page, _):
                try Oracle.require(false, "A read the events take is answered", observed: "\(result)")
            }
        }

        func checkMatching(_ page: Page, _ owed: Owed, _ read: Read, _ context: OracleContext) throws {
            guard case .page(let tokens, let next, let truncated, let hasMore) = owed else { return }
            try Oracle.check(page.events.map(\.eventId), tokens.map { "\(Self.launch).\($0)" },
                             "The events that match, each once, in order")
            for (item, token) in zip(page.events, tokens) {
                let wanted = expected[token - 1]
                try Oracle.check(item.name, wanted.name, "Event \(token) is told by its name")
                let told = wanted.key.filter { item.data[$0.key] != $0.value }
                try Oracle.require(told.isEmpty, "Event \(token) (\(wanted.name)) says what happened",
                                   observed: "\(told.keys.sorted()) differ: \(item.data)")
                // What it may leave out, it leaves out only when there is none: an id it links, a code.
                let optional = AppEventCatalogue.catalogue.types.first { $0.name == wanted.name }?.fields
                    .filter { !$0.required }.map(\.name) ?? []
                let wrong = optional.filter { item.data[$0] != wanted.key[$0] }
                try Oracle.require(wrong.isEmpty, "Event \(token) (\(wanted.name)) names what it links to, and nothing else",
                                   observed: "\(wrong.sorted()) differ: \(item.data)")
                let iso = ISO8601DateFormatter()
                iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                let at = iso.date(from: item.timestamp)
                // Told to the millisecond: within its step, give or take one. Steps are 3 ms apart.
                try Oracle.require(at.map { $0 >= wanted.from.addingTimeInterval(-0.001) && $0 <= wanted.to.addingTimeInterval(0.001) }
                                       ?? false,
                                   "Event \(token) (\(wanted.name)) is told at the time it happened",
                                   observed: "\(item.timestamp), the step ran \(iso.string(from: wanted.from)) to \(iso.string(from: wanted.to))")
            }
            try Oracle.check(page.truncated, truncated, "A gap is told, and only a gap")
            try Oracle.check(page.hasMore, hasMore, "More is said when there is more")
            try Oracle.check(page.cursor, "\(Self.launch).\(next)", "The next read starts where this one stopped")

            if truncated { context.reach("a gap told") }
            if read.cursor == .now, page.events.isEmpty { context.reach("from now") }
            if read.arguments["kind"] == .string("delete_session"), read.names == nil { context.reach("a value one event takes") }
            if read.arguments["task"] != nil, !tokens.isEmpty { context.reach("one line read") }
            let mine = read.arguments["mine"]
            let others = expected.contains { $0.session != nil && $0.session != read.reader && $0.name == "request.finished" }
            if mine == nil, others, read.names == ["request.finished"] { context.reach("another's work left out") }
            if mine == .bool(false), tokens.contains(where: { expected[$0 - 1].session != read.reader }) {
                context.reach("everyone's work")
            }
            for token in tokens {
                switch expected[token - 1].name {
                case "service.failing": context.reach("a service failing")
                case "service.recovered": context.reach("a service back")
                case "activity.paused": context.reach("activity paused")
                case "activity.resumed": context.reach("activity resumed")
                case "activity.finished": context.reach("activity finished")
                    if expected[token - 1].key["done"] != nil { context.reach("a count told") }
                    if expected[token - 1].key["requests"] != .int(0) { context.reach("a line's requests counted") }
                default: break
                }
            }
        }

        /// E5: each payload holds its type's declared fields, of their kinds and words, and no CANARY.
        func checkWords(_ page: Page) throws {
            for item in page.events {
                guard let type = AppEventCatalogue.catalogue.types.first(where: { $0.name == item.name }) else {
                    try Oracle.require(false, "Every event told is one of the catalogue's", observed: item.name)
                    return
                }
                let text = String(decoding: try JSONEncoder().encode(item.data), as: UTF8.self)
                try Oracle.require(!text.localizedCaseInsensitiveContains("canary"),
                                   "\(item.name)'s data holds no word a person or a service wrote", observed: text)
                let declared = Set(type.fields.map(\.name))
                try Oracle.require(Set(item.data.keys).isSubset(of: declared), "\(item.name) holds only its declared fields",
                                   observed: "\(Set(item.data.keys).subtracting(declared).sorted())")
                for field in type.fields {
                    guard let value = item.data[field.name] else {
                        try Oracle.require(!field.required, "\(item.name) always has \(field.name)", observed: text)
                        continue
                    }
                    let fits: Bool = switch (field.kind, value) {
                    case (.id, .string(let id)): !id.isEmpty && !id.contains(" ")
                    case (.word(let words), .string(let word)): words.contains(word)
                    case (.integer, .int): true
                    case (.number, .int), (.number, .double): true
                    case (.boolean, .bool): true
                    default: false
                    }
                    try Oracle.require(fits, "\(item.name)'s \(field.name) is \(field.kind)", observed: "\(value)")
                }
            }
        }
    }
}

/// `list_events` beyond reading: what it says the events are, and the reads it refuses.
final class ListEventsToolTests: XCTestCase {
    private func call(_ arguments: [String: Any], stream: AgentEventStream? = AgentEventStream()) async throws -> ToolResult {
        let context = AIToolContext(origin: .external(clientID: "tests"), proposals: InMemoryProposalStore(),
                                    budget: ProposalBudget(), eventStream: stream, session: UUID())
        return await ListEventsTool().invoke(arguments: try JSONSerialization.data(withJSONObject: arguments), context: context)
    }

    func testDescribeListsEveryEventWithItsArgumentsAndData() async throws {
        guard case .data(let bytes) = try await call(["describe": true]) else { return XCTFail("describe is answered") }
        let types = try XCTUnwrap(try JSONSerialization.jsonObject(with: bytes) as? [String: Any])["types"] as? [[String: Any]]
        let names = try XCTUnwrap(types).compactMap { $0["name"] as? String }
        XCTAssertEqual(names, AppEventCatalogue.catalogue.types.filter(\.kept).map(\.name), "what it can read")
        XCTAssertEqual(Set(names).count, names.count, "each event once")
        for type in try XCTUnwrap(types) {
            let arguments = try XCTUnwrap(type["arguments"] as? [String: Any], "\(type["name"]!)")
            let data = try XCTUnwrap(type["data"] as? [String: Any], "\(type["name"]!)")
            XCTAssertEqual(arguments["type"] as? String, "object")
            XCTAssertEqual(data["type"] as? String, "object")
            XCTAssertFalse((type["description"] as? String ?? "").isEmpty)
            let fields = try XCTUnwrap(data["properties"] as? [String: Any])
            XCTAssertFalse(fields.isEmpty, "\(type["name"]!) has data")
            for required in data["required"] as? [String] ?? [] { XCTAssertNotNil(fields[required], required) }
        }
        // Each schema says exactly what the catalogue declares: no field more, each of its kind and words.
        for (type, declared) in zip(try XCTUnwrap(types), AppEventCatalogue.catalogue.types.filter(\.kept)) {
            let data = try XCTUnwrap(type["data"] as? [String: Any])
            let arguments = try XCTUnwrap(type["arguments"] as? [String: Any])
            XCTAssertEqual(data["additionalProperties"] as? Bool, false, declared.name)
            XCTAssertEqual(arguments["additionalProperties"] as? Bool, false, declared.name)
            XCTAssertEqual(Set(data["required"] as? [String] ?? []), Set(declared.fields.filter(\.required).map(\.name)))
            let fields = try XCTUnwrap(data["properties"] as? [String: [String: Any]])
            XCTAssertEqual(Set(fields.keys), Set(declared.fields.map(\.name)), declared.name)
            for field in declared.fields {
                let schema = try XCTUnwrap(fields[field.name])
                XCTAssertFalse((schema["description"] as? String ?? "").isEmpty, field.name)
                switch field.kind {
                case .id: XCTAssertEqual(schema["type"] as? String, "string", field.name)
                case .word(let words):
                    XCTAssertEqual(schema["type"] as? String, "string", field.name)
                    XCTAssertEqual(schema["enum"] as? [String], words, field.name)
                case .integer: XCTAssertEqual(schema["type"] as? String, "integer", field.name)
                case .number: XCTAssertEqual(schema["type"] as? String, "number", field.name)
                case .boolean: XCTAssertEqual(schema["type"] as? String, "boolean", field.name)
                }
            }
            let takes = try XCTUnwrap(arguments["properties"] as? [String: [String: Any]])
            XCTAssertEqual(Set(takes.keys), Set(declared.arguments.map(\.name)), declared.name)
            for argument in declared.arguments {
                let schema = try XCTUnwrap(takes[argument.name])
                XCTAssertFalse((schema["description"] as? String ?? "").isEmpty, argument.name)
                switch argument.test {
                case .mine, .onlyTrue:
                    XCTAssertEqual(schema["type"] as? String, "boolean", argument.name)
                    XCTAssertEqual(schema["default"] as? Bool, argument.byDefault, argument.name)
                case .equals:
                    XCTAssertEqual(schema["type"] as? String, "string", argument.name)
                    XCTAssertEqual(schema["enum"] as? [String], argument.values, argument.name)
                case .number:
                    XCTAssertEqual(schema["type"] as? String, "integer", argument.name)
                }
            }
        }
        let request = try XCTUnwrap(types?.first { $0["name"] as? String == "request.finished" })
        let mine = try XCTUnwrap(((request["arguments"] as? [String: Any])?["properties"] as? [String: Any])?["mine"] as? [String: Any])
        XCTAssertEqual(mine["default"] as? Bool, true, "a session hears its own requests by default (D3)")
    }

    func testAWaitOrAPageBeyondItsBoundsIsRefusedSayingWhy() async throws {
        for arguments: [String: Any] in [["wait_seconds": 41], ["wait_seconds": -1], ["max_events": 0], ["max_events": 201]] {
            guard case .failed(.invalidArgument(let why)) = try await call(arguments) else {
                XCTFail("\(arguments) is refused"); continue
            }
            XCTAssertTrue(why.contains("wait_seconds") || why.contains("max_events"), why)
        }
        guard case .data = try await call(["wait_seconds": 0, "max_events": 200]) else { return XCTFail("the bounds are taken") }
    }

    /// What only the bridge tells is pushed on a stream and kept nowhere: `list_events` refuses it, saying
    /// where it is told (plan 96 tier 3).
    func testTheBridgesOwnEventsAreRefusedSayingWhereTheyAreTold() async throws {
        XCTAssertEqual(AppEventCatalogue.catalogue.types.filter { !$0.kept }.map(\.name), ["verbinal.closed", "verbinal.back"])
        for names in [["verbinal.closed"], ["verbinal.back"], ["verbinal.*"], ["request.finished", "verbinal.back"]] {
            guard case .failed(.invalidArgument(let why)) = try await call(["events": names]) else {
                XCTFail("\(names) is refused"); continue
            }
            XCTAssertTrue(why.contains("events/stream"), why)
        }
    }

    func testAConnectionWithoutEventsSaysSo() async throws {
        guard case .failed(.backendError(let why)) = try await call([:], stream: nil) else { return XCTFail("refused") }
        XCTAssertTrue(why.contains("no events"), why)
    }
}

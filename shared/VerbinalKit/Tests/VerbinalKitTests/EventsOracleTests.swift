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

// MARK: - Histories

/// Something the tool list is made from, changed.
enum ToolChange: Equatable, CustomStringConvertible {
    /// The person allows the kind of change `note` makes, or has it wait for them.
    case allow(Bool)
    /// A description written over `echo`'s own, or none.
    case describe(String?)
    /// A guide tool added, or removed.
    case guide(String, Bool)

    var description: String {
        switch self {
        case .allow(let on): return on ? "notes allowed" : "notes wait"
        case .describe(let text): return text.map { "echo described \"\($0)\"" } ?? "echo's own description"
        case .guide(let name, let added): return "\(name) \(added ? "added" : "removed")"
        }
    }
}

/// What the client does, or what happens to Verbinal, in one step of a history.
enum ListenStep: Equatable, CustomStringConvertible {
    /// A client on 2026-07-28 opens `subscriptions/listen`, asking for the tool list's changes or for
    /// nothing, with a number or a text for its id.
    case listen(tools: Bool, textID: Bool)
    /// The client cancels the `n`th subscription it has open.
    case cancel(Int)
    case change(ToolChange)
    /// The client asks for the tool list.
    case list
    /// Verbinal quits.
    case quit
    /// Verbinal starts.
    case launch

    var description: String {
        switch self {
        case .listen(let tools, let textID): return "listen\(tools ? " for the tools" : " for nothing")\(textID ? " (text id)" : "")"
        case .cancel(let n): return "cancel #\(n)"
        case .change(let change): return change.description
        case .list: return "list"
        case .quit: return "quit"
        case .launch: return "launch"
        }
    }
}

struct ListenHistory: CustomStringConvertible {
    /// 2026-07-28, or the older `initialize` handshake.
    let modern: Bool
    /// Verbinal is running when the client connects.
    let running: Bool
    let steps: [ListenStep]
    /// The person closes the connection at the end.
    let closes: Bool

    init(modern: Bool, running: Bool, _ steps: [ListenStep], closes: Bool = false) {
        self.modern = modern
        self.running = running
        self.steps = steps
        self.closes = closes
    }

    var description: String {
        "\(modern ? "2026-07-28" : "initialize"), Verbinal \(running ? "running" : "closed"): "
            + steps.map(\.description).joined(separator: "; ") + (closes ? "; the person closes it" : "")
    }
}

// MARK: - What the client sees

/// What the client received that concerns its subscriptions and the tool list.
enum Seen: Hashable, Comparable, CustomStringConvertible {
    /// `notifications/subscriptions/acknowledged`, with whether it agreed to the tool list.
    case ack(String, tools: Bool)
    /// `notifications/tools/list_changed` for subscription `id`.
    case changed(String)
    /// `notifications/tools/list_changed` with no subscription: the older handshake's.
    case plain
    /// The answer to a `subscriptions/listen`: its end.
    case ended(String)
    /// An error answering a `subscriptions/listen`.
    case refused(String)
    /// Something else naming a subscription, or a confirmation of what was not asked.
    case other(String)

    var description: String {
        switch self {
        case .ack(let id, let tools): return "confirmed \(id)\(tools ? " for the tools" : " for nothing")"
        case .changed(let id): return "tools changed, for \(id)"
        case .plain: return "tools changed"
        case .ended(let id): return "ended \(id)"
        case .refused(let id): return "refused \(id)"
        case .other(let what): return what
        }
    }

    static func < (a: Seen, b: Seen) -> Bool { a.description < b.description }

    var isNotice: Bool {
        switch self {
        case .changed, .plain: return true
        default: return false
        }
    }
}

/// What happened, in order: the client's own acts, and what it received.
enum Heard: Equatable, CustomStringConvertible {
    case asked(String, tools: Bool)
    case cancelled(String)
    case seen(Seen)
    /// A step is over: everything it caused has arrived.
    case settled

    var description: String {
        switch self {
        case .asked(let id, let tools): return "asked \(id)\(tools ? " for the tools" : " for nothing")"
        case .cancelled(let id): return "cancelled \(id)"
        case .seen(let seen): return seen.description
        case .settled: return "—"
        }
    }
}

// MARK: - The model

/// What the tool list is made of, as the model knows it: the list differs exactly when this does.
struct ToolInputs: Equatable {
    var allowed = false
    var echo: String?
    var guides: Set<String> = []

    mutating func apply(_ change: ToolChange) {
        switch change {
        case .allow(let on): allowed = on
        case .describe(let text): echo = text
        case .guide(let name, let added): if added { guides.insert(name) } else { guides.remove(name) }
        }
    }
}

/// A list the client may have: the empty one the bridge keeps before it has seen any, or the app's.
enum KnownList: Equatable {
    case empty
    case list(ToolInputs)
}

/// What a client is owed (plan 96 E2). It knows nothing of the code: a change of the list is a change of
/// what the list is made of, against the last list the client got or was told of.
struct ListenModel {
    let modern: Bool
    var running = false
    var inputs = ToolInputs()
    /// The last list the client got or was told of: the bridge's knowledge, kept across a restart.
    var seen: KnownList?
    /// What the client is given while Verbinal is closed: the last list given while it ran, else none.
    var saved = KnownList.empty
    /// The list the running app last published to this connection.
    var published: KnownList?
    /// Open subscriptions, as they opened: id and whether it asked for the tool list.
    var open: [(id: String, tools: Bool)] = []

    init(modern: Bool) { self.modern = modern }

    /// One change of the list owes each subscription that asked a notice; a client on the older
    /// handshake, which has no subscriptions, a plain one; anyone else nothing.
    var owed: [Seen] {
        if modern { return open.filter(\.tools).map { .changed($0.id) } }
        return [.plain]
    }

    /// Verbinal starts: a list other than the client's last is a change.
    mutating func launch() -> [Seen] {
        running = true
        let current = KnownList.list(inputs)
        published = current
        guard let seen, seen != current else { return [] }
        self.seen = current
        return owed
    }

    mutating func quit() {
        running = false
        published = nil
    }

    mutating func change(_ change: ToolChange) -> [Seen] {
        inputs.apply(change)
        guard running else { return [] }
        let current = KnownList.list(inputs)
        guard current != published else { return [] }
        published = current
        seen = current
        return owed
    }

    mutating func list() {
        if running {
            seen = .list(inputs)
            saved = .list(inputs)
        } else {
            seen = saved
        }
    }
}

// MARK: - The oracle

/// Plan 96 O6, tier 0: an assistant listening for its tool list's changes is told each one, and only
/// those, across Verbinal quitting and starting again. The world is the real thing: a client, the bridge
/// an assistant launches (`ResilientBridge`), and the app's MCP service (`MCPBridgeService`) with a tool
/// list made from a permission, a description and guide tools, as the app's is.
final class EventsOracleTests: XCTestCase {

    static let e1 = OracleLaw(
        "E1",
        "A subscription's first message is its confirmation; every later one carries its id; nothing is sent "
            + "after it ends.",
        authority: "Plan 96 E1, the person, 2026-12-16 (D9). MCP 2026-07-28, Subscriptions: \"The server MUST send "
            + "notifications/subscriptions/acknowledged as the first message carrying the subscription's ID … and "
            + "MUST NOT send any notification on the subscription before it\"; a cancelled request gets nothing more.",
        limits: ["Tier 0: subscriptions/listen, whose one kind Verbinal offers is toolsListChanged.",
                 "A subscription is confirmed before the step that opened it ends: a confirmation that never comes "
                    + "breaks it too."])

    static let e2 = OracleLaw(
        "E2",
        "A subscriber gets exactly the events that match its name and arguments: none missing, none extra.",
        authority: "Plan 96 E2, the person, 2026-12-16 (D9). MCP 2026-07-28, Subscriptions: \"The server MUST NOT "
            + "send notification types the client has not requested\"; Claude Code keeps the tools it fetched last "
            + "until told the list changed.",
        limits: ["Tier 0: the tool list. It has changed when the list the client would get differs from the last one "
                    + "it got or was told of, Verbinal's restarts included.",
                 "A client on the older handshake has no subscriptions: it is owed each change as that handshake "
                    + "tells it, a plain notifications/tools/list_changed.",
                 "A change while Verbinal is closed is a new version of the app: settings change only while it runs."])

    static let change: Gen<ListenStep> = Gen<ToolChange>.oneOf([
        Gen<Bool>.bool.map(ToolChange.allow),
        Gen<String?>.element(of: [nil, "Echo, said again.", "Echo, the third way."]).map(ToolChange.describe),
        Gen<String>.element(of: ["guide_a", "guide_b"]).flatMap { name in Gen<Bool>.bool.map { ToolChange.guide(name, $0) } },
    ]).map(ListenStep.change)

    /// What the generator knows: the client's handshake, whether Verbinal runs, how many are open.
    struct Drawn {
        let modern: Bool
        var running: Bool
        var open = 0
    }

    static func steps(modern: Bool, running: Bool) -> Gen<[ListenStep]> {
        Gen<[ListenStep]>.history(1...12, from: Drawn(modern: modern, running: running), step: { (drawn: Drawn) in
            var choices: [(weight: Int, gen: Gen<ListenStep>)] = [
                (4, change),
                (2, Gen.constant(.list)),
                (drawn.running ? 1 : 2, Gen.constant(drawn.running ? .quit : .launch)),
            ]
            if drawn.modern {
                choices.append((3, Gen<Bool>.bool.flatMap { tools in Gen<Bool>.bool.map { ListenStep.listen(tools: tools, textID: $0) } }))
            }
            if drawn.open > 0 { choices.append((1, Gen<Int>.int(0...(drawn.open - 1)).map(ListenStep.cancel))) }
            return Gen<ListenStep>.weighted(choices)
        }, apply: { drawn, step in
            switch step {
            case .listen: drawn.open += 1
            case .cancel: drawn.open -= 1
            case .quit: drawn.running = false
            case .launch: drawn.running = true
            default: break
            }
        })
    }

    static let histories: Gen<ListenHistory> = Gen<Bool>.bool.flatMap { modern in
        Gen<Bool>.bool.flatMap { running in
            steps(modern: modern, running: running).flatMap { steps in
                Gen<Bool>.bool.map { ListenHistory(modern: modern, running: running, steps, closes: $0) }
            }
        }
    }

    static let cases: [OracleCase<ListenHistory>] = [
        OracleCase("listening, the person allows a kind of change",
                   ListenHistory(modern: true, running: true, [.listen(tools: true, textID: false), .change(.allow(true))]),
                   reaches: ["a change told to a subscriber"]),
        OracleCase("Verbinal starts again with its list as it was",
                   ListenHistory(modern: false, running: true, [.list, .quit, .launch]),
                   reaches: ["a restart with the list as it was"]),
        OracleCase("a guide tool added while Verbinal was closed",
                   ListenHistory(modern: true, running: true, [.listen(tools: true, textID: true), .list, .quit,
                                                              .change(.guide("guide_a", true)), .launch]),
                   reaches: ["a restart with another list"]),
        OracleCase("listening for nothing",
                   ListenHistory(modern: true, running: true, [.listen(tools: false, textID: false), .change(.allow(true))]),
                   reaches: ["a change no one asked for"]),
        OracleCase("the list given while Verbinal was closed, then it starts",
                   ListenHistory(modern: true, running: false, [.listen(tools: true, textID: false), .list, .launch]),
                   reaches: ["a restart with another list"]),
        OracleCase("the person closes the connection",
                   ListenHistory(modern: true, running: true, [.listen(tools: true, textID: false)], closes: true),
                   reaches: ["a subscription closed by the server"]),
        OracleCase("cancelled, then the list changes",
                   ListenHistory(modern: true, running: true, [.listen(tools: true, textID: false), .cancel(0),
                                                              .change(.guide("guide_b", true))]),
                   reaches: ["a change no one asked for"]),
        OracleCase("a description written over echo's, then taken back",
                   ListenHistory(modern: true, running: true, [.listen(tools: true, textID: false),
                                                              .change(.describe("Echo, said again.")), .change(.describe(nil))]),
                   reaches: ["a change told to a subscriber"]),
        OracleCase("the older handshake, a permission changed",
                   ListenHistory(modern: false, running: true, [.change(.allow(true)), .change(.allow(true))]),
                   reaches: ["a change told plainly"]),
    ]

    func testE1ASubscriptionIsConfirmedFirstAndNamedAfter() async {
        await Oracle.run(Self.e1, in: self, histories: Self.histories, cases: Self.cases, runs: 60, shrinkBudget: 150,
                         describe: \.description) { history, context in
            let heard = try await ListenWorld.run(history)
            try Self.checkE1(heard)
            _ = Self.owed(history, context: context)
        }
    }

    func testE2ASubscriberGetsExactlyWhatItAskedFor() async {
        await Oracle.run(Self.e2, in: self, histories: Self.histories, cases: Self.cases, runs: 60, shrinkBudget: 150,
                         describe: \.description) { history, context in
            let heard = try await ListenWorld.run(history)
            try Self.checkE2(heard, history: history, context: context)
        }
    }

    // MARK: Checks

    /// E1, over everything heard in order.
    static func checkE1(_ heard: [Heard]) throws {
        var asked: [String: Bool] = [:]
        var waiting: Set<String> = []
        var open: Set<String> = []
        for item in heard {
            switch item {
            case .asked(let id, let tools):
                asked[id] = tools
                waiting.insert(id)
            case .cancelled(let id):
                open.remove(id)
            case .settled:
                try Oracle.require(waiting.isEmpty, "Every subscription is confirmed",
                                   observed: "unconfirmed: \(waiting.sorted())")
            case .seen(let seen):
                switch seen {
                case .ack(let id, let tools):
                    try Oracle.require(waiting.contains(id), "A confirmation comes once, first, for a subscription asked for",
                                       observed: "\(seen)")
                    try Oracle.require(asked[id] == tools, "A confirmation names what was asked", observed: "\(seen)")
                    waiting.remove(id)
                    open.insert(id)
                case .changed(let id):
                    try Oracle.require(open.contains(id), "A notice carries the id of an open, confirmed subscription",
                                       observed: "\(seen)")
                case .ended(let id):
                    try Oracle.require(open.contains(id), "A subscription ends once, after its confirmation", observed: "\(seen)")
                    open.remove(id)
                case .refused(let id):
                    try Oracle.require(false, "A subscription's first message is its confirmation", observed: "refused \(id)")
                case .other(let what):
                    try Oracle.require(false, "Nothing else names a subscription", observed: what)
                case .plain:
                    break
                }
            }
        }
    }

    /// E2, step by step, against the model.
    static func checkE2(_ heard: [Heard], history: ListenHistory, context: OracleContext? = nil) throws {
        let steps = Self.steps(heard)
        let owed = Self.owed(history, context: context)
        try Oracle.check(steps.count, owed.count, "Every step settles")
        for (got, due) in zip(steps, owed) {
            try Oracle.check(got.filter(\.isNotice).sorted(), due.sorted(), "The tool list's notices are those owed")
        }
    }

    /// What each step owes the client, the start first, by the model; and the situations the history reaches.
    static func owed(_ history: ListenHistory, context: OracleContext? = nil) -> [[Seen]] {
        var model = ListenModel(modern: history.modern)
        var owed: [[Seen]] = [history.running ? model.launch() : []]
        var ids = 0
        for step in history.steps {
            switch step {
            case .listen(let tools, let textID):
                ids += 1
                model.open.append((ListenWorld.id(ids, text: textID), tools))
                owed.append([])
            case .cancel(let n):
                if n < model.open.count { model.open.remove(at: n) }
                owed.append([])
            case .change(let change):
                let before = model.published
                let notices = model.change(change)
                if let context, model.running {
                    if model.published == before {
                        context.reach("a change that changes nothing")
                    } else if notices.contains(where: { if case .changed = $0 { return true } else { return false } }) {
                        context.reach("a change told to a subscriber")
                    } else if notices.contains(.plain) {
                        context.reach("a change told plainly")
                    } else {
                        context.reach("a change no one asked for")
                    }
                }
                owed.append(notices)
            case .list:
                model.list()
                owed.append([])
            case .quit:
                model.quit()
                owed.append([])
            case .launch:
                let before = model.seen
                let notices = model.launch()
                if let context, let before {
                    context.reach(before == .list(model.inputs) ? "a restart with the list as it was" : "a restart with another list")
                }
                owed.append(notices)
            }
        }
        if history.closes {
            if !model.open.isEmpty { context?.reach("a subscription closed by the server") }
            owed.append([])
        }
        return owed
    }

    /// What arrived in each step, the start first.
    static func steps(_ heard: [Heard]) -> [[Seen]] {
        var steps: [[Seen]] = []
        var current: [Seen] = []
        for item in heard {
            switch item {
            case .seen(let seen): current.append(seen)
            case .settled:
                steps.append(current)
                current = []
            default: break
            }
        }
        return steps
    }

    // MARK: Calibrations

    func testE1ChecksRejectWrongAnswers() {
        let right: [Heard] = [.asked("1", tools: true), .seen(.ack("1", tools: true)), .settled,
                              .seen(.changed("1")), .settled, .cancelled("1"), .settled]
        XCTAssertNil(Oracle.rejection { try Self.checkE1(right) }, "the right answer passes")
        Oracle.calibrate("E1: a notice before the confirmation") {
            try Self.checkE1([.asked("1", tools: true), .seen(.changed("1")), .seen(.ack("1", tools: true)), .settled])
        }
        Oracle.calibrate("E1: no confirmation") { try Self.checkE1([.asked("1", tools: true), .settled]) }
        Oracle.calibrate("E1: a confirmation of what was not asked") {
            try Self.checkE1([.asked("1", tools: true), .seen(.ack("1", tools: false)), .settled])
        }
        Oracle.calibrate("E1: refused") { try Self.checkE1([.asked("1", tools: true), .seen(.refused("1")), .settled]) }
        Oracle.calibrate("E1: a notice after it was cancelled") {
            try Self.checkE1([.asked("1", tools: true), .seen(.ack("1", tools: true)), .settled, .cancelled("1"),
                              .seen(.changed("1")), .settled])
        }
        Oracle.calibrate("E1: a notice for a subscription never asked for") {
            try Self.checkE1([.seen(.changed("7")), .settled])
        }
        Oracle.calibrate("E1: ended twice") {
            try Self.checkE1([.asked("1", tools: true), .seen(.ack("1", tools: true)), .settled,
                              .seen(.ended("1")), .seen(.ended("1")), .settled])
        }
    }

    func testE2ChecksRejectWrongAnswers() {
        let listening = ListenHistory(modern: true, running: true, [.listen(tools: true, textID: false), .change(.allow(true))])
        let right: [Heard] = [.settled, .asked("1001", tools: true), .seen(.ack("1001", tools: true)), .settled,
                              .seen(.changed("1001")), .settled]
        XCTAssertNil(Oracle.rejection { try Self.checkE2(right, history: listening) }, "the right answer passes")
        Oracle.calibrate("E2: a change not told") {
            try Self.checkE2([.settled, .asked("1001", tools: true), .seen(.ack("1001", tools: true)), .settled, .settled],
                             history: listening)
        }
        Oracle.calibrate("E2: told twice") {
            try Self.checkE2([.settled, .asked("1001", tools: true), .seen(.ack("1001", tools: true)), .settled,
                              .seen(.changed("1001")), .seen(.changed("1001")), .settled], history: listening)
        }
        Oracle.calibrate("E2: told plainly, on 2026-07-28") {
            try Self.checkE2([.settled, .asked("1001", tools: true), .seen(.ack("1001", tools: true)), .settled,
                              .seen(.plain), .settled], history: listening)
        }
        let restart = ListenHistory(modern: false, running: true, [.list, .quit, .launch])
        Oracle.calibrate("E2: told of a restart that changed nothing") {
            try Self.checkE2([.settled, .settled, .settled, .seen(.plain), .settled], history: restart)
        }
        XCTAssertNil(Oracle.rejection { try Self.checkE2([.settled, .settled, .settled, .settled], history: restart) })
        let unasked = ListenHistory(modern: true, running: true, [.listen(tools: false, textID: false), .change(.allow(true))])
        Oracle.calibrate("E2: told what it did not ask for") {
            try Self.checkE2([.settled, .asked("1001", tools: false), .seen(.ack("1001", tools: false)), .settled,
                              .seen(.changed("1001")), .settled], history: unasked)
        }
        // The model itself.
        var model = ListenModel(modern: true)
        _ = model.launch()
        model.open = [("1", true)]
        XCTAssertEqual(model.change(.allow(false)), [], "a setting written as it was is no change")
        XCTAssertEqual(model.change(.allow(true)), [.changed("1")])
        model.list()
        model.quit()
        XCTAssertEqual(model.launch(), [], "the same list after a restart")
        model.quit()
        _ = model.change(.guide("guide_a", true))
        XCTAssertEqual(model.launch(), [.changed("1")], "a guide added while closed")
    }
}

// MARK: - The world

/// One history, run: a client on its own end, the bridge it launched, and the app — made anew each time it
/// starts, with what the tool list is made from kept across, as the app keeps its settings.
final class ListenWorld: @unchecked Sendable {

    /// The two tools, and what the person changes.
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

    private let lock = NSLock()
    private var inputs = ToolInputs()
    private var running = false
    private var service: MCPBridgeService?
    private var appEnd: Tap?
    private var serving: [Task<Void, Never>] = []

    private let client: InMemoryTransport
    private let bridge: ResilientBridge
    private let inbox: Inbox
    private let cache: URL
    private let modern: Bool
    private var relaying: Task<Void, Never>?
    private var heard: [Heard] = []
    private var listened: [String] = []
    private var pings = 0
    private var requests = 0

    static func id(_ n: Int, text: Bool) -> String { text ? "listen-\(n)" : "\(1000 + n)" }

    private init(modern: Bool) {
        self.modern = modern
        cache = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("events-oracle-\(UUID().uuidString).json")
        ToolManifestCache(url: cache).save([])
        let (clientEnd, bridgeEnd) = InMemoryTransport.pair()
        client = clientEnd
        inbox = Inbox(clientEnd)
        let relay = Connector()
        bridge = ResilientBridge(
            client: bridgeEnd, connect: { relay.connect() }, manifest: ToolManifestCache(url: cache),
            configuration: ResilientBridge.Configuration(
                serverName: "Verbinal", serverVersion: "1.4.4", notRunningMessage: "Verbinal is not running.",
                instructions: AgentSession.instructions, reconnectInterval: .milliseconds(10),
                patientReconnectInterval: .milliseconds(10), handshakeTimeout: .seconds(5),
                firstConnectGrace: .milliseconds(50)))
        relay.world = self
    }

    /// The bridge's way to the app, made before the world it reaches.
    private final class Connector: @unchecked Sendable {
        weak var world: ListenWorld?
        func connect() -> (any MCPTransport)? { world?.connect() }
    }

    /// Runs `history` and gives back what was heard.
    static func run(_ history: ListenHistory) async throws -> [Heard] {
        let world = ListenWorld(modern: history.modern)
        defer { world.discard() }
        try await world.start(running: history.running)
        var listens = 0
        for step in history.steps {
            switch step {
            case .listen(let tools, let textID):
                listens += 1
                try await world.listen(id(listens, text: textID), tools: tools)
            case .cancel(let n):
                try await world.cancel(n)
            case .change(let change):
                try await world.change(change)
            case .list:
                try await world.list()
            case .quit:
                try await world.quit()
            case .launch:
                try await world.launch()
            }
        }
        if history.closes { try await world.close() }
        return world.heard
    }

    // MARK: The app

    fileprivate func connect() -> (any MCPTransport)? {
        lock.lock()
        defer { lock.unlock() }
        guard running else { return nil }
        let (bridgeEnd, appSide) = InMemoryTransport.pair()
        let tap = Tap(appSide)
        let service = MCPBridgeService(
            router: AIToolRouter(tools: [Echo(), Note()], auditSink: CapturingAuditSink()),
            identity: .init(name: "Verbinal", version: "1.4.4", instructions: AgentSession.instructions),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8)),
            aiGuide: AIGuideResolver(
                adjustments: { [weak self] in self?.adjustments() ?? .none },
                guideBody: { [weak self] name in self?.current().guides.contains(name) == true ? "Read me." : nil }),
            toolRule: { [weak self] _, verbClass in
                guard verbClass == .semanticWrite, let self else { return nil }
                return self.current().allowed ? "It applies at once." : "It waits for the person."
            })
        self.service = service
        appEnd = tap
        serving.append(Task { await service.serve(on: tap) })
        return bridgeEnd
    }

    private func current() -> ToolInputs { lock.withLock { inputs } }

    private func adjustments() -> AIGuideResolver.Adjustments {
        let now = current()
        let schema = AIToolDefinition.withStaticSchema(name: "_", description: "_",
                                                       schema: #"{"type":"object","properties":{}}"#).inputSchema
        return .init(descriptionOverrides: now.echo.map { ["echo": $0] } ?? [:],
                     guideTools: now.guides.sorted().map { AIToolDefinition(name: $0, description: "A guide: \($0).", inputSchema: schema) })
    }

    // MARK: Steps

    private func start(running: Bool) async throws {
        lock.withLock { self.running = running }
        relaying = Task { await bridge.run() }
        if !modern {
            try await request("initialize", ["protocolVersion": "2025-06-18", "clientInfo": ["name": "oracle", "version": "1"]])
            try await notify("notifications/initialized", [:])
        }
        try await settle()
    }

    private func listen(_ id: String, tools: Bool) async throws {
        listened.append(id)
        heard.append(.asked(id, tools: tools))
        let rawID: Any = Int(id) ?? id
        try await send(["jsonrpc": "2.0", "id": rawID, "method": "subscriptions/listen",
                        "params": ["_meta": meta, "notifications": tools ? ["toolsListChanged": true] : [:]] as [String: Any]])
        try await settle()
    }

    private func cancel(_ n: Int) async throws {
        let open = openIDs()
        guard n < open.count else { return try await settle() }
        let id = open[n]
        heard.append(.cancelled(id))
        let rawID: Any = Int(id) ?? id
        try await notify("notifications/cancelled", ["requestId": rawID, "reason": "done listening"])
        try await settle()
    }

    /// The subscriptions the client has open, as it counts them: asked for, not cancelled, not ended.
    private func openIDs() -> [String] {
        var open: [String] = []
        for item in heard {
            switch item {
            case .asked(let id, _): open.append(id)
            case .cancelled(let id): open.removeAll { $0 == id }
            case .seen(.ended(let id)), .seen(.refused(let id)): open.removeAll { $0 == id }
            default: break
            }
        }
        return open
    }

    private func change(_ change: ToolChange) async throws {
        let live: MCPBridgeService? = lock.withLock {
            inputs.apply(change)
            return running ? service : nil
        }
        await live?.toolsMayHaveChanged()
        try await settle()
    }

    private func list() async throws {
        try await request("tools/list", modern ? ["_meta": meta] : [:])
        try await settle()
    }

    private func quit() async throws {
        let end: Tap? = lock.withLock {
            running = false
            defer { appEnd = nil; service = nil }
            return appEnd
        }
        await end?.close()
        try await settle()
    }

    private func launch() async throws {
        lock.withLock { running = true }
        await bridge.appMayBeBack()
        try await settle()
    }

    private func close() async throws {
        await bridge.stop("The person closed this connection.")
        try await Task.sleep(for: .milliseconds(30))
        collect()
        heard.append(.settled)
    }

    // MARK: Talking

    private var meta: [String: Any] {
        ["io.modelcontextprotocol/protocolVersion": "2026-07-28",
         "io.modelcontextprotocol/clientInfo": ["name": "oracle", "version": "1"],
         "io.modelcontextprotocol/clientCapabilities": [String: Any]()]
    }

    private func send(_ frame: [String: Any]) async throws {
        try await client.send(try JSONSerialization.data(withJSONObject: frame))
    }

    private func notify(_ method: String, _ params: [String: Any]) async throws {
        try await send(["jsonrpc": "2.0", "method": method, "params": params])
    }

    /// Sends a request and waits for its answer.
    private func request(_ method: String, _ params: [String: Any]) async throws {
        requests += 1
        let id = "request-\(requests)"
        try await send(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
        _ = try await inbox.take { ($0["id"] as? String) == id }
    }

    /// Waits until everything the step caused has arrived: a ping answered after it, by the app when it is
    /// running (the frames before the ping's answer, on each link, came first).
    private func settle() async throws {
        for _ in 0..<500 {
            pings += 1
            let id = "settle-\(pings)"
            try await send(["jsonrpc": "2.0", "id": id, "method": "ping", "params": modern ? ["_meta": meta] : [:]])
            _ = try await inbox.take { ($0["id"] as? String) == id }
            let (shouldRun, tap) = lock.withLock { (running, appEnd) }
            if !shouldRun || tap?.saw(id) == true {
                collect()
                heard.append(.settled)
                return
            }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw WorldError.neverReconnected
    }

    enum WorldError: Error { case neverReconnected, noAnswer }

    /// Takes what arrived and keeps what concerns subscriptions and the tool list.
    private func collect() {
        for frame in inbox.drain() {
            if let seen = Self.seen(frame, listened: Set(listened)) { heard.append(.seen(seen)) }
        }
    }

    static func seen(_ frame: [String: Any], listened: Set<String>) -> Seen? {
        let params = frame["params"] as? [String: Any]
        let tag = ((params?["_meta"] as? [String: Any])?["io.modelcontextprotocol/subscriptionId"]).flatMap(text)
        if let method = frame["method"] as? String {
            switch method {
            case "notifications/subscriptions/acknowledged":
                let filter = params?["notifications"] as? [String: Any] ?? [:]
                guard let tag else { return .other("a confirmation naming no subscription") }
                let tools = filter["toolsListChanged"] as? Bool == true
                let others = filter.keys.filter { $0 != "toolsListChanged" }
                if !others.isEmpty { return .other("a confirmation of \(others.sorted())") }
                return .ack(tag, tools: tools)
            case "notifications/tools/list_changed":
                return tag.map(Seen.changed) ?? .plain
            default:
                return tag.map { .other("\(method) for \($0)") }
            }
        }
        guard let id = frame["id"].flatMap(text), listened.contains(id) else { return nil }
        if frame["error"] != nil { return .refused(id) }
        let result = frame["result"] as? [String: Any]
        let named = ((result?["_meta"] as? [String: Any])?["io.modelcontextprotocol/subscriptionId"]).flatMap(text)
        return named == id ? .ended(id) : .other("an end of \(id) naming \(named ?? "nothing")")
    }

    private static func text(_ value: Any) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private func discard() {
        let (tap, tasks) = lock.withLock { () -> (Tap?, [Task<Void, Never>]) in
            running = false
            return (appEnd, serving)
        }
        let bridge = bridge, client = client, relaying = relaying, cache = cache
        Task {
            await bridge.stop("done")
            await tap?.close()
            await client.close()
            relaying?.cancel()
            for task in tasks { task.cancel() }
            try? FileManager.default.removeItem(at: cache)
        }
    }

    // MARK: Plumbing

    /// Everything the client received, in order.
    private final class Inbox: @unchecked Sendable {
        private let lock = NSLock()
        private var frames: [[String: Any]] = []
        private var taken: Set<Int> = []

        init(_ transport: InMemoryTransport) {
            _ = Task {
                for try await frame in transport.incoming {
                    if let object = (try? JSONSerialization.jsonObject(with: frame)) as? [String: Any] {
                        self.lock.withLock { self.frames.append(object) }
                    }
                }
            }
        }

        /// Waits up to 5 s for an answer that matches; it stays in the inbox, in its place.
        func take(_ matches: @escaping ([String: Any]) -> Bool) async throws -> [String: Any] {
            for _ in 0..<1000 {
                if let hit = lock.withLock({ frames.first(where: matches) }) { return hit }
                try await Task.sleep(for: .milliseconds(5))
            }
            throw WorldError.noAnswer
        }

        /// Everything that arrived since the last drain.
        func drain() -> [[String: Any]] {
            lock.withLock {
                defer { frames.removeAll() }
                return frames
            }
        }
    }

    /// The app's end of a link, noting the pings that reached it.
    private final class Tap: MCPTransport, @unchecked Sendable {
        let incoming: AsyncThrowingStream<Data, Error>
        private let inner: InMemoryTransport
        private let noting = NotedPings()

        init(_ inner: InMemoryTransport) {
            self.inner = inner
            var continuation: AsyncThrowingStream<Data, Error>.Continuation!
            incoming = AsyncThrowingStream { continuation = $0 }
            let out = continuation!
            let noted = noting
            Task {
                do {
                    for try await frame in inner.incoming {
                        if let object = (try? JSONSerialization.jsonObject(with: frame)) as? [String: Any],
                           object["method"] as? String == "ping", let id = object["id"] as? String {
                            noted.insert(id)
                        }
                        out.yield(frame)
                    }
                    out.finish()
                } catch {
                    out.finish(throwing: error)
                }
            }
        }

        func saw(_ id: String) -> Bool { noting.contains(id) }
        func send(_ payload: Data) async throws { try await inner.send(payload) }
        func close() async { await inner.close() }
    }

    private final class NotedPings: @unchecked Sendable {
        private let lock = NSLock()
        private var ids: Set<String> = []
        func insert(_ id: String) { lock.withLock { _ = ids.insert(id) } }
        func contains(_ id: String) -> Bool { lock.withLock { ids.contains(id) } }
    }
}

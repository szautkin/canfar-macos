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

/// Plan 97 O7, tier 0: whose work the storage sync does. The world is the real sync model and sync,
/// watching a real collection (saved queries), over a VOSpace in memory that notes, at each call, the
/// cause and the initiator the request ledger would record, and the sync's line on the bar then.
/// Assistants and the person change the collection, each under a cause of its own, and ask for syncs.
@MainActor
final class SyncAttributionOracleTests: XCTestCase {

    // MARK: Histories

    enum Who: String { case assistant, person }

    enum Step: CustomStringConvertible {
        /// Who saves this many queries: an assistant, applying its proposal, or the person.
        case change(Who, items: Int)
        /// Who asks for a sync, once nothing runs: sync_storage, or Sync Now.
        case ask(Who)
        /// Who asks for a sync; while it runs, `then` saves queries: they go after it, in its loop.
        case askThenChange(Who, then: Who, items: Int)
        /// A change wakes a sync; while it runs, `then` saves queries: they go after it, in its loop.
        case changeThenChange(Who, items: Int, then: Who, more: Int)
        /// Everything settles.
        case settle

        var description: String {
            switch self {
            case .change(let who, let items): "the \(who.rawValue) saves \(items) queries"
            case .ask(let who): "the \(who.rawValue) asks for a sync"
            case .askThenChange(let who, let then, let items):
                "the \(who.rawValue) asks for a sync; while it runs, the \(then.rawValue) saves \(items) queries"
            case .changeThenChange(let who, let items, let then, let more):
                "the \(who.rawValue) saves \(items) queries; while their sync runs, the \(then.rawValue) saves \(more)"
            case .settle: "everything settles"
            }
        }
    }

    struct History: CustomStringConvertible {
        let steps: [Step]
        var description: String { steps.map(\.description).joined(separator: "; ") }
    }

    static let who = Gen.element(of: [Who.assistant, .person])
    static let items = Gen.int(1...7)
    static let step: Gen<Step> = .weighted([
        (4, who.flatMap { who in items.map { Step.change(who, items: $0) } }),
        (2, who.map(Step.ask)),
        (1, who.flatMap { who in SyncAttributionOracleTests.who.flatMap { then in items.map { Step.askThenChange(who, then: then, items: $0) } } }),
        (1, who.flatMap { who in items.flatMap { first in SyncAttributionOracleTests.who.flatMap { then in
            items.map { Step.changeThenChange(who, items: first, then: then, more: $0) } } } }),
        (2, .constant(.settle)),
    ])
    static let histories: Gen<History> = step.array(1...6).map(History.init)

    static let cases: [OracleCase<History>] = [
        OracleCase("an assistant's change wakes the sync (the QA review of 2026-12-17, 4.3)",
                   History(steps: [.change(.assistant, items: 2), .settle]),
                   reaches: ["a sync woken by an assistant's change"]),
        OracleCase("an assistant's change big enough for the bar",
                   History(steps: [.change(.assistant, items: 6), .settle]),
                   reaches: ["a sync woken by an assistant's change", "on the bar"]),
        OracleCase("a change made while a sync runs goes after it, in its loop",
                   History(steps: [.changeThenChange(.assistant, items: 6, then: .person, more: 2)]),
                   reaches: ["a change queued behind a sync"]),
        OracleCase("sync_storage, with the person's change queued behind it",
                   History(steps: [.askThenChange(.assistant, then: .person, items: 6)]),
                   reaches: ["an assistant's ask", "a change queued behind a sync", "on the bar"]),
        OracleCase("the person's change, then their Sync Now",
                   History(steps: [.change(.person, items: 1), .ask(.person)]),
                   reaches: ["a sync woken by the person's change", "the person's ask"]),
    ]

    // MARK: The laws

    static let f1 = OracleLaw(
        "F1",
        "Work the app starts on its own carries the app's cause, whoever's change woke it; work someone asked for "
            + "keeps the asker's cause.",
        authority: "Plan 97 F1 and D1 (a), the person, 2026-12-17.",
        limits: ["The storage sync: a run woken by a change, and what a running sync takes on after it, are the app's; "
                 + "a run asked for (Sync Now, sync_storage) is its asker's, but for what it writes by the app's own rules.",
                 "What the request ledger records is the cause and initiator at the call: they are read there."])

    static let f2 = OracleLaw(
        "F2",
        "A request made for a line of the activity bar names that line.",
        authority: "Plan 97 F2, the person, 2026-12-17.",
        limits: ["The storage sync's line, from when it is on the bar until it ends."])

    static let f3 = OracleLaw(
        "F3",
        "`mine` holds only what this session's own calls did, never later work the app did by its rules.",
        authority: "Plan 97 F3, the person, 2026-12-17.",
        limits: ["`mine` is decided by the session of the cause a request records: here, an assistant's session is "
                 + "on a request only while its own sync_storage runs."])

    func testF1TheSyncIsTheAppsUnlessAskedFor() async {
        await Oracle.run(Self.f1, in: self, histories: Self.histories, cases: Self.cases, runs: 20, shrinkBudget: 30,
                         describe: \.description) { history, context in
            try Self.checkF1(try await World(history).run(context))
        }
    }

    func testF2ARequestNamesTheSyncsLine() async {
        await Oracle.run(Self.f2, in: self, histories: Self.histories, cases: Self.cases, runs: 20, shrinkBudget: 30,
                         describe: \.description) { history, context in
            try Self.checkF2(try await World(history).run(context))
        }
    }

    func testF3MineIsOnlyTheSessionsOwnCalls() async {
        await Oracle.run(Self.f3, in: self, histories: Self.histories, cases: Self.cases, runs: 20, shrinkBudget: 30,
                         describe: \.description) { history, context in
            try Self.checkF3(try await World(history).run(context))
        }
    }

    // MARK: What was seen

    /// Who acts, and under which cause: a step's own, tagged by its `why`.
    struct Tag: Sendable, CustomStringConvertible {
        let by: Initiator
        let cause: Cause
        var description: String { "\(by.rawValue) \(cause.why ?? "-")" }
    }

    /// A call to storage, as the ledger would record it, and the sync's line on the bar then.
    struct Call: Sendable, CustomStringConvertible {
        let what: String
        let by: Initiator
        let cause: Cause
        let bar: Int?
        var description: String {
            "\(what) by \(by.rawValue), why \(cause.why ?? "-"), session \(cause.session == nil ? "-" : "set"), "
                + "call \(cause.call == nil ? "-" : "set"), proposal \(cause.proposal == nil ? "-" : "set"), "
                + "task \(cause.task.map(String.init) ?? "-"), on the bar \(bar.map(String.init) ?? "-")"
        }
    }

    enum Entry: Sendable {
        case call(Call)
        /// A run of the sync began.
        case began
        case askBegan(Tag)
        case askEnded
    }

    final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [Entry] = []
        func add(_ entry: Entry) { lock.withLock { entries.append(entry) } }
        var all: [Entry] { lock.withLock { entries } }
    }

    /// Each call with whose work it is: the asker's in the first run its ask began, else the app's.
    struct Owned {
        let call: Call
        let asker: Tag?
    }

    struct Seeing {
        let owned: [Owned]
        /// Each ask whose own run ran, and the calls of that run.
        let asks: [(tag: Tag, calls: [Call])]
        let session: UUID
        let tags: Set<String>
    }

    static func owned(_ entries: [Entry], session: UUID, tags: Set<String>) -> Seeing {
        var owned: [Owned] = [], asks: [(tag: Tag, calls: [Call])] = []
        var asker: Tag?, runs = 0, calls: [Call] = []
        for entry in entries {
            switch entry {
            case .askBegan(let tag): asker = tag; runs = 0; calls = []
            case .began: if asker != nil { runs += 1 }
            case .askEnded:
                if let asker, runs > 0 { asks.append((asker, calls)) }
                asker = nil
            case .call(let call):
                let theirs = asker != nil && runs <= 1
                owned.append(Owned(call: call, asker: theirs ? asker : nil))
                if theirs, runs == 1 { calls.append(call) }
            }
        }
        return Seeing(owned: owned, asks: asks, session: session, tags: tags)
    }

    // MARK: The checks

    static func isApps(_ call: Call, _ seeing: Seeing) -> Bool {
        call.by == .app && call.cause.session == nil && call.cause.call == nil && call.cause.proposal == nil
            && !seeing.tags.contains(call.cause.why ?? "")
    }

    static func isAskers(_ call: Call, _ tag: Tag) -> Bool {
        call.by == tag.by && call.cause.session == tag.cause.session && call.cause.call == tag.cause.call
            && call.cause.proposal == nil && call.cause.why == tag.cause.why
    }

    /// F1: each call is the app's, or, in a run asked for, its asker's; and each ask's run is its asker's.
    static func checkF1(_ seeing: Seeing) throws {
        for item in seeing.owned {
            if let asker = item.asker {
                try Oracle.require(isApps(item.call, seeing) || isAskers(item.call, asker),
                                   "A call of a run the \(asker) asked for is theirs, or the app's own",
                                   observed: item.call.description)
            } else {
                try Oracle.require(isApps(item.call, seeing), "A call of a run no one asked for is the app's",
                                   observed: item.call.description)
            }
        }
        for ask in seeing.asks {
            try Oracle.require(ask.calls.contains { isAskers($0, ask.tag) }, "The run the \(ask.tag) asked for is theirs",
                               observed: ask.calls.map(\.description).joined(separator: "; "))
        }
    }

    /// F2: each call names the sync's line on the bar, when it has one, and no other.
    static func checkF2(_ seeing: Seeing) throws {
        for item in seeing.owned {
            try Oracle.check(item.call.cause.task, item.call.bar, "The task a call records is the sync's line on the bar: "
                             + item.call.description)
        }
    }

    /// F3: the assistant's session is on a call only in the run its own sync_storage began.
    static func checkF3(_ seeing: Seeing) throws {
        for item in seeing.owned where item.call.cause.session == seeing.session {
            try Oracle.require(item.asker?.by == .assistant && item.asker?.cause.session == seeing.session,
                               "Only the assistant's own sync_storage is its", observed: item.call.description)
        }
    }

    // MARK: The world

    /// The person's VOSpace, noting each call as the ledger would.
    struct Witness: StorageRemote {
        let base: StorageSyncTests.FakeVOSpace
        let seen: Seen
        let bar: @Sendable () async -> Int?

        private func note(_ what: String) async {
            let cause = Cause.current, by = Initiator.current
            seen.add(.call(Call(what: what, by: by, cause: cause, bar: await bar())))
        }
        func list(_ folder: String) async throws -> [StorageItem]? { await note("list \(folder)"); return try await base.list(folder) }
        func read(_ path: String) async throws -> Data { await note("read \(path)"); return try await base.read(path) }
        func write(_ data: Data, to path: String) async throws { await note("write \(path)"); try await base.write(data, to: path) }
        func isPublic(_ folder: String) async throws -> Bool { await note("isPublic \(folder)"); return try await base.isPublic(folder) }
        func hasHome() async throws -> Bool { await note("hasHome"); return try await base.hasHome() }
        func delete(_ path: String) async throws { await note("delete \(path)"); try await base.delete(path) }
    }

    @MainActor
    final class World {
        static let folder = ".verbinal/queries"
        let history: History
        let remote = StorageSyncTests.FakeVOSpace()
        let seen = Seen()
        let savedFile = "test-attribution-\(UUID().uuidString).json"
        /// Its changes are its own: none reaches the app's log.
        lazy var saved = SavedQueryStore(fileName: savedFile, changes: ChangeLog())
        let decisions = DecisionLog()
        lazy var model = StorageSyncModel(tasks: TaskRegistry(), decisions: decisions)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("attribution-\(UUID().uuidString)")
        let session = UUID()
        var sync: StorageSync!
        var made = 0
        var tags: Set<String> = []
        var lastChange = Date.distantPast
        /// Who changed what since the last quiet, and how much had been seen then: a sync was woken
        /// once a run began after it.
        var wakes: [(who: Who, after: Int)] = []

        init(_ history: History) { self.history = history }

        func run(_ context: OracleContext) async throws -> Seeing {
            defer {
                model.signedOut()
                try? FileManager.default.removeItem(at: directory)
                try? FileManager.default.removeItem(at: AppSupport.directory.appendingPathComponent("Verbinal/\(savedFile)"))
            }
            let manifest = #"{ "format": "verbinal.vospace-manifest", "version": 1, "kinds": { "savedQueries": "#
                + #"{ "folder": ".verbinal/queries", "format": 1, "since": "2026-10-09T12:00:00Z" } } }"#
            await remote.put(StorageManifest.path, Data(manifest.utf8))
            saved.save(SavedQuery(name: "first", adql: "SELECT 0"))
            let model = self.model, seen = self.seen
            sync = StorageSync(remote: Witness(base: remote, seen: seen, bar: { await MainActor.run { model.taskID } }),
                               catalog: StorageKindCatalog(kinds: [saved.syncCollection().kind]),
                               stateFile: directory.appendingPathComponent("state.json"),
                               watcher: { event in
                                   if case .began = event { seen.add(.began) }
                                   await model.heard(event)
                               })
            model.slowAfter = .seconds(3600)
            model.retryWait = { _ in 3600 }
            model.changeSettles = .milliseconds(40)
            model.attach(sync, watching: [saved.syncCollection()])
            await model.run(.signedIn)?.value
            for step in history.steps {
                switch step {
                case .change(let who, let items):
                    change(who, items)
                case .ask(let who):
                    try await idle(context)
                    await ask(who, context)
                case .askThenChange(let who, let then, let items):
                    try await idle(context)
                    await remote.hold(Self.folder)
                    let tag = tag(who, asking: true)
                    seen.add(.askBegan(tag))
                    let asked = acting(tag) { model.run(.asked) }
                    try await held()
                    change(then, items)
                    try await queuedBehind(context)
                    await remote.release(Self.folder)
                    await asked?.value
                    seen.add(.askEnded)
                    reachAsk(who, context)
                case .changeThenChange(let who, let items, let then, let more):
                    try await idle(context)
                    await remote.hold(Self.folder)
                    change(who, items)
                    try await held()
                    change(then, more)
                    try await queuedBehind(context)
                    await remote.release(Self.folder)
                case .settle:
                    try await idle(context)
                }
            }
            try await idle(context)
            let seeing = SyncAttributionOracleTests.owned(seen.all, session: session, tags: tags)
            if seeing.owned.contains(where: { $0.call.bar != nil }) { context.reach("on the bar") }
            return seeing
        }

        /// A step's own cause: an assistant's under its session, with a call, and a proposal when it changes.
        func tag(_ who: Who, asking: Bool) -> Tag {
            made += 1
            let why = "\(asking ? "ask" : "change")-\(made)"
            tags.insert(why)
            switch who {
            case .assistant:
                return Tag(by: .assistant, cause: Cause(why: why, session: session, call: UUID(),
                                                        proposal: asking ? nil : UUID(), appliedBy: asking ? nil : .autoApply))
            case .person:
                return Tag(by: .person, cause: Cause(why: why))
            }
        }

        func acting<T>(_ tag: Tag, _ work: () -> T) -> T {
            Initiator.$current.withValue(tag.by) { Cause.$current.withValue(tag.cause) { work() } }
        }

        func change(_ who: Who, _ items: Int) {
            wakes.append((who, seen.all.count))
            acting(tag(who, asking: false)) {
                for _ in 0..<items {
                    made += 1
                    saved.save(SavedQuery(name: "q\(made)", adql: "SELECT \(made)"))
                }
            }
            lastChange = Date()
        }

        func ask(_ who: Who, _ context: OracleContext) async {
            let tag = tag(who, asking: true)
            seen.add(.askBegan(tag))
            await acting(tag) { model.run(.asked) }?.value
            seen.add(.askEnded)
            reachAsk(who, context)
        }

        func reachAsk(_ who: Who, _ context: OracleContext) {
            context.reach(who == .assistant ? "an assistant's ask" : "the person's ask")
        }

        /// Waits until a sync is held at the folder: it is running.
        func held() async throws {
            try await wait("a sync runs, held at \(Self.folder)") { await remote.isHeld(Self.folder) }
        }

        /// Waits until the change made while the sync is held is queued to go after it.
        func queuedBehind(_ context: OracleContext) async throws {
            try await wait("the change is queued behind the running sync") { await sync.queued?.isEmpty != true }
            context.reach("a change queued behind a sync")
        }

        private func wait(_ what: String, until done: () async -> Bool) async throws {
            for _ in 0..<250 {
                if await done() { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            await remote.release(Self.folder)
            try Oracle.require(false, "The world: \(what)", observed: "not in 5 s")
        }

        /// Nothing waits to go and nothing runs, three looks in a row.
        func idle(_ context: OracleContext) async throws {
            var quiet = 0, looks = 0
            while quiet < 3 {
                looks += 1
                try Oracle.require(looks <= 300, "The world: the sync comes to rest", observed: "still busy after 300 looks")
                try await Task.sleep(for: .milliseconds(30))
                let settled = Date().timeIntervalSince(lastChange) > 0.2
                let running = await sync.status().running
                quiet = settled && !running ? quiet + 1 : 0
            }
            let entries = seen.all
            for wake in wakes where entries.dropFirst(wake.after).contains(where: { if case .began = $0 { true } else { false } }) {
                context.reach(wake.who == .assistant ? "a sync woken by an assistant's change" : "a sync woken by the person's change")
            }
            wakes = []
        }
    }

    /// D1 (a): an assistant's change that woke the sync is a decision under that change's cause, linking
    /// the two; the person's own change needs no word.
    func testAnAssistantsChangeThatWokeTheSyncIsADecision() async throws {
        let world = World(History(steps: [.change(.assistant, items: 1), .settle, .change(.person, items: 1), .settle]))
        let decided = Seen()
        let listening = world.decisions.observers.observe { decision in
            decided.add(.askBegan(Tag(by: decision.startedBy, cause: decision.cause)))
            XCTAssertEqual(decision.rule, .syncWoken)
        }
        defer { world.decisions.observers.stopObserving(listening) }
        _ = try await world.run(OracleContext())
        let tags = decided.all.compactMap { entry -> Tag? in if case .askBegan(let tag) = entry { tag } else { nil } }
        XCTAssertEqual(tags.count, 1, "the assistant's change only")
        XCTAssertEqual(tags.first?.by, .assistant)
        XCTAssertEqual(tags.first?.cause.session, world.session)
        XCTAssertNotNil(tags.first?.cause.proposal, "its proposal, for explain_log_entry")
        XCTAssertEqual(tags.first?.cause.why, "change-1")
    }

    // MARK: Calibration

    func testTheChecksRejectWrongAnswers() {
        let session = UUID(), asked = UUID()
        let ask = Tag(by: .assistant, cause: Cause(why: "ask-1", session: session, call: asked))
        let tags: Set<String> = ["ask-1", "change-2"]
        func call(_ by: Initiator, _ cause: Cause, bar: Int? = nil) -> Call { Call(what: "list", by: by, cause: cause, bar: bar) }
        let apps = call(.app, Cause(why: "the storage sync"))
        let askers = call(.assistant, ask.cause)
        let changes = call(.assistant, Cause(why: "change-2", session: session, call: UUID(), proposal: UUID()))
        func seeing(_ entries: [Entry]) -> Seeing { Self.owned(entries, session: session, tags: tags) }

        XCTAssertNoThrow(try Self.checkF1(seeing([.began, .call(apps), .askBegan(ask), .began, .call(askers), .askEnded])))
        Oracle.calibrate("a sync woken by an assistant's change, told as theirs") {
            try Self.checkF1(seeing([.began, .call(changes)]))
        }
        Oracle.calibrate("the person's change, told as theirs") {
            try Self.checkF1(seeing([.began, .call(call(.person, Cause(why: "change-2")))]))
        }
        Oracle.calibrate("a change queued behind sync_storage, told as the asker's") {
            try Self.checkF1(seeing([.askBegan(ask), .began, .call(askers), .began, .call(askers), .askEnded]))
        }
        Oracle.calibrate("sync_storage told as the app's") {
            try Self.checkF1(seeing([.askBegan(ask), .began, .call(apps), .askEnded]))
        }

        XCTAssertNoThrow(try Self.checkF2(seeing([.call(call(.app, Cause(task: 7), bar: 7)), .call(apps)])))
        Oracle.calibrate("a request on the bar without its line") { try Self.checkF2(seeing([.call(call(.app, Cause(), bar: 7))])) }
        Oracle.calibrate("a line named off the bar") { try Self.checkF2(seeing([.call(call(.app, Cause(task: 7)))])) }

        XCTAssertNoThrow(try Self.checkF3(seeing([.askBegan(ask), .began, .call(askers), .askEnded])))
        Oracle.calibrate("the app's run is the assistant's") { try Self.checkF3(seeing([.began, .call(changes)])) }
        Oracle.calibrate("the person's ask is the assistant's") {
            try Self.checkF3(seeing([.askBegan(Tag(by: .person, cause: Cause(why: "ask-1"))), .began, .call(askers), .askEnded]))
        }
    }
}

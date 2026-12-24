// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// Plan 96 tier 4: each of the app's other sources tells what happens where it happens, once.
@MainActor
final class AppSourcesTests: XCTestCase {
    final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var heard: [AppHappening] = []
        func add(_ happening: AppHappening) { lock.withLock { heard.append(happening) } }
        var all: [AppHappening] { lock.withLock { heard } }
    }

    private func listening() -> (Observers<AppHappening>, Heard) {
        let observers = Observers<AppHappening>()
        let heard = Heard()
        observers.observe { heard.add($0) }
        return (observers, heard)
    }

    func testTheSurfaceTellsWhatMovedAndNothingAtFirst() {
        let a = UUID(), b = UUID(), c = UUID()
        let first = AppSurface(mode: .search, tabs: [.fits: [a, b]], online: true, interface: "wifi",
                               settings: [.aiAgent: "allowed", .aiCompute: "image-1"])
        XCTAssertEqual(first.moves(from: nil), [], "the first look is no news")
        XCTAssertEqual(first.moves(from: first), [])
        var next = first
        next.mode = .fitsViewer
        next.tabs = [.fits: [b, c], .cube: [a]]
        next.settings[.aiCompute] = "image-2"
        next.online = false
        XCTAssertEqual(next.moves(from: first), [
            .screenChanged(mode: .fitsViewer), .viewerClosed(.fits, tab: a), .viewerOpened(.fits, tab: c, index: 1),
            .viewerOpened(.cube, tab: a, index: 0), .settingsChanged(.aiCompute), .networkChanged(online: false, interface: "wifi"),
        ])
        var moved = first
        moved.tabs = [.fits: [b, a]]
        XCTAssertEqual(moved.moves(from: first), [], "tabs reordered open and close nothing")
        moved.interface = "wired"
        XCTAssertEqual(moved.moves(from: first), [.networkChanged(online: true, interface: "wired")])
        // An empty tab is no news; a file opened in it is, at its place in the row.
        var empty = first
        empty.tabs = [.fits: [a, nil, b], .cube: [nil]]
        XCTAssertEqual(empty.moves(from: first), [])
        var filled = empty
        filled.tabs = [.fits: [a, c, b], .cube: [nil]]
        XCTAssertEqual(filled.moves(from: empty), [.viewerOpened(.fits, tab: c, index: 1)])
        XCTAssertEqual(empty.moves(from: filled), [.viewerClosed(.fits, tab: c)])
    }

    /// A round's end, as assistants are told it: its time, and its line when it has one (plan 97 tier 2).
    func testASyncRoundsEndIsToldWithItsLineAndTime() {
        let lined = AgentEventFeed.occurrence(.syncFinished(imported: 1, sent: 2, failed: true, found: 0, toChoose: 0,
                                                            task: 7, seconds: 2.5), at: Date(), cause: Cause())
        XCTAssertEqual(lined.name, "sync.finished")
        XCTAssertEqual(lined.data["task"], .int(7))
        XCTAssertEqual(lined.data["seconds"], .double(2.5))
        let quiet = AgentEventFeed.occurrence(.syncFinished(imported: 0, sent: 0, failed: false, found: 0, toChoose: 0,
                                                            task: nil, seconds: 0.4), at: Date(), cause: Cause())
        XCTAssertNil(quiet.data["task"], "a round with no line names none")
        XCTAssertEqual(quiet.data["seconds"], .double(0.4))
        let window = AgentEventFeed.occurrence(.windowChanged(.elsewhere), at: Date(), cause: Cause())
        XCTAssertEqual(window.name, "window.changed")
        XCTAssertEqual(window.data, ["state": .string("elsewhere")])
    }

    /// Where the windows are, as the person sees them (plan 97 tier 3): hidden first, then one shown on
    /// this desktop, then one shown elsewhere, then one minimized; none at all is closed.
    func testWhereTheWindowsAreIsOneState() {
        typealias W = AppHappening.WindowState.Window
        let here = W(visible: true, minimized: false, here: true)
        let away = W(visible: true, minimized: false, here: false)
        let docked = W(visible: false, minimized: true, here: true)
        let shut = W(visible: false, minimized: false, here: true)
        let cases: [(Bool, [W], AppHappening.WindowState)] = [
            (true, [here], .hidden), (true, [], .hidden),
            (false, [here], .shown), (false, [docked, away, here], .shown),
            (false, [away], .elsewhere), (false, [docked, away], .elsewhere),
            (false, [docked], .minimized), (false, [W(visible: true, minimized: true, here: true)], .minimized),
            (false, [shut, docked], .minimized),
            (false, [], .closed), (false, [shut], .closed),
        ]
        for (hidden, windows, state) in cases {
            XCTAssertEqual(AppHappening.WindowState.of(hidden: hidden, windows), state, "\(hidden) \(windows)")
        }
    }

    /// The watch tells each move once, as AppKit says a window or the app moved; the first look is no
    /// news, and a stopped watch tells nothing.
    func testTheWindowWatchTellsEachMoveOnce() async throws {
        let center = NotificationCenter(), workspace = NotificationCenter()
        var state = AppHappening.WindowState.shown
        var told: [AppHappening.WindowState] = []
        let watch = WindowWatch(read: { state }) { told.append($0) }
        watch.start(center: center, workspace: workspace)
        /// Until that many are told, then a moment for one too many.
        func settle(_ count: Int) async throws {
            try await eventually("\(count) moves told: \(told)") { told.count >= count }
            try await Task.sleep(for: .milliseconds(30))
        }
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        try await settle(0)
        XCTAssertEqual(told, [], "the first look is no news, and no move none")
        state = .hidden
        center.post(name: NSApplication.didHideNotification, object: nil)
        center.post(name: NSApplication.didHideNotification, object: nil)
        try await settle(1)
        XCTAssertEqual(told, [.hidden], "once")
        state = .elsewhere
        workspace.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        try await settle(2)
        state = .closed
        center.post(name: NSWindow.willCloseNotification, object: nil)
        try await settle(3)
        state = .shown
        center.post(name: NSWindow.didBecomeKeyNotification, object: nil)
        try await settle(4)
        XCTAssertEqual(told, [.hidden, .elsewhere, .closed, .shown])
        watch.stop()
        state = .minimized
        center.post(name: NSWindow.didMiniaturizeNotification, object: nil)
        try await settle(4)
        XCTAssertEqual(told.count, 4, "a stopped watch tells nothing")
    }

    /// Started before the app is there, the watch has nothing to read: its first look is the first
    /// that finds windows, and is no news.
    func testAWatchStartedBeforeTheAppTellsOnlyTheMovesAfter() async throws {
        let center = NotificationCenter(), workspace = NotificationCenter()
        var state: AppHappening.WindowState?
        var told: [AppHappening.WindowState] = []
        let watch = WindowWatch(read: { state }) { told.append($0) }
        watch.start(center: center, workspace: workspace)
        state = .shown
        center.post(name: NSWindow.didBecomeKeyNotification, object: nil)
        try await eventually("the first look") { watch.told == .shown }
        XCTAssertEqual(told, [])
        state = .hidden
        center.post(name: NSApplication.didHideNotification, object: nil)
        try await eventually("the move told") { told == [.hidden] }
        watch.stop()
    }

    /// SwiftUI on macOS 14 and 15 makes the app's state before the app: CI's macOS 15 ended at launch
    /// (2026-12-24), where a later macOS makes it after. Without an app, all of it is made.
    func testTheAppsStateIsMadeBeforeTheApp() {
        let app = NSApp
        NSApp = nil
        defer { NSApp = app }
        _ = AppState()
    }

    /// Stopped with a look on its way, the watch tells nothing; started again, it hears.
    func testAWatchStoppedMidLookTellsNothingAndHearsWhenStartedAgain() async throws {
        let center = NotificationCenter(), workspace = NotificationCenter()
        var state = AppHappening.WindowState.shown
        var told: [AppHappening.WindowState] = []
        let watch = WindowWatch(read: { state }) { told.append($0) }
        watch.start(center: center, workspace: workspace)
        state = .hidden
        center.post(name: NSApplication.didHideNotification, object: nil)
        watch.stop()
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(told, [])
        watch.start(center: center, workspace: workspace)
        state = .shown
        center.post(name: NSApplication.didUnhideNotification, object: nil)
        try await eventually("the watch started again tells the move") { told == [.shown] }
        watch.stop()
    }

    func testARunsEndIsToldOnceWithItsVerdict() throws {
        let (observers, heard) = listening()
        let store = ComputeRunStore(persistence: nil, happenings: observers)
        func request(_ id: String) -> RunCodeContract.Request {
            RunCodeContract.Request(id: id, language: "python", code: "print(1)", timeout_seconds: 60)
        }
        let result = try JSONDecoder().decode(RunCodeContract.ResultFile.self,
                                              from: Data(#"{"id": "r1", "status": "ok", "exit_code": 0}"#.utf8))
        store.add(ComputeRun(request("r1"), author: .agent))
        XCTAssertEqual(heard.all, [], "sent is not ended")
        store.complete("r1", with: result)
        store.complete("r1", with: result)
        store.ranOn("r1", image: "images.canfar.net/p/compute:2")
        store.add(ComputeRun(request("r2"), author: .user))
        store.ranOn("r2", image: "images.canfar.net/p/compute:2")
        store.close("r2", as: ComputeRun.noResult)
        store.close("r2", as: ComputeRun.notSent)
        XCTAssertEqual(heard.all, [.computeRunFinished(execution: "r1", status: "ok", exitCode: 0),
                                   .computeRunFinished(execution: "r2", status: ComputeRun.noResult, exitCode: nil)],
                       "each run once, as it ended: not again when it changes after, nor while it runs")
    }

    /// A run's verdict and a search's rows reach the event as the source told them.
    func testTheFeedKeepsARunsVerdictAndASearchsRows() {
        func data(_ happening: AppHappening) -> [String: JSONValue] { AgentEventFeed.told(happening).1 }
        let ran = data(.computeRunFinished(execution: "e", status: "ok", exitCode: 0))
        XCTAssertEqual(ran["ok"], .bool(true))
        XCTAssertEqual(ran["exitCode"], .int(0))
        XCTAssertEqual(data(.computeRunFinished(execution: "e", status: "ok", exitCode: 1))["ok"], .bool(false),
                       "ok, but its code ended badly")
        XCTAssertEqual(data(.computeRunFinished(execution: "e", status: "ok", exitCode: 1))["exitCode"], .int(1))
        let noCode = data(.computeRunFinished(execution: "e", status: "ok", exitCode: nil))
        XCTAssertEqual(noCode["ok"], .bool(true))
        XCTAssertNil(noCode["exitCode"], "none given, none told")
        XCTAssertEqual(data(.computeRunFinished(execution: "e", status: "timeout", exitCode: 0))["ok"], .bool(false))
        XCTAssertEqual(data(.searchFinished(search: 3, tab: .form, outcome: .completed, rows: 12))["rows"], .int(12))
        XCTAssertNil(data(.searchFinished(search: 4, tab: .form, outcome: .failed, rows: nil))["rows"])
    }

    /// Remote Compute's state, each move told once as `get_compute_state` would say it: none at the first look.
    func testTheComputeStateIsToldAsItMoves() async {
        let (observers, heard) = listening()
        let sessions = FakeComputeSessions()
        let model = RemoteComputeModel(service: RemoteComputeService(
            runs: ComputeRunStore(persistence: nil), sessions: sessions, files: FakeComputeFiles(),
            username: { "me" }, configuration: { .init(image: "images.canfar.net/p/compute:1", cores: 2, ram: 8) },
            registryAuth: { nil }, pollInterval: .seconds(60)), happenings: observers)
        await model.refresh()
        XCTAssertEqual(heard.all, [], "the first look is no news")
        await model.refresh()
        XCTAssertEqual(heard.all, [], "no move")
        await model.start()
        await model.stop()
        let moves = heard.all.compactMap { happening -> (ComputeState, ComputeState)? in
            if case .computeState(let from, let to) = happening { return (from, to) }
            return nil
        }
        XCTAssertEqual(moves.count, heard.all.count)
        XCTAssertEqual(moves.first?.0, .stopped)
        XCTAssertEqual(moves.first?.1, .starting)
        XCTAssertEqual(moves.last?.1, model.state, "the last move is where it stands")
        XCTAssertTrue(moves.allSatisfy { $0.0 != $0.1 }, "a move goes somewhere")
        XCTAssertTrue(zip(moves, moves.dropFirst()).allSatisfy { $0.1 == $1.0 }, "each from where the last went")
    }

    /// A sync round's end, whether it failed; a paused one has not ended. A round the bar tells — one
    /// that failed, or found what the person chooses — names its line, and each says how long it took
    /// (plan 97 tier 2).
    func testASyncRoundsEndIsToldWithWhetherItFailed() async throws {
        let (observers, heard) = listening()
        let registry = TaskRegistry()
        let model = StorageSyncModel(tasks: registry, happenings: observers)
        model.heard(.ended(imported: 2, sent: 1, failure: nil, paused: false, found: 1, toChoose: 3))
        model.heard(.began)
        try await Task.sleep(for: .milliseconds(50))
        model.heard(.ended(imported: 0, sent: 0, failure: "CANARY", paused: false))
        model.heard(.ended(imported: 1, sent: 0, failure: nil, paused: true))
        model.heard(.ended(imported: 1, sent: 0, failure: nil, paused: false))
        let ends = heard.all.compactMap { happening -> (Int, Int, Bool, Int, Int, Int?, Double)? in
            guard case .syncFinished(let imported, let sent, let failed, let found, let toChoose, let task, let seconds)
                    = happening else { return nil }
            return (imported, sent, failed, found, toChoose, task, seconds)
        }
        XCTAssertEqual(ends.count, heard.all.count)
        XCTAssertEqual(ends.map { "\($0.0) \($0.1) \($0.2) \($0.3) \($0.4)" },
                       ["2 1 false 1 3", "0 0 true 0 0", "1 0 false 0 0"])
        let lines = registry.tasks.filter { $0.kind == .storage }.map(\.id)
        XCTAssertEqual(lines.count, 2, "the round with conflicts and the failed one are on the bar")
        XCTAssertEqual(ends.map(\.5), [lines.first, lines.last, nil], "each names its line; a quick quiet round has none")
        XCTAssertEqual(ends[0].6, 0, "a round whose start was not heard took no time it knows of")
        XCTAssertGreaterThanOrEqual(ends[1].6, 0.05, "from its start")
        XCTAssertEqual(ends[2].6, 0, "the last round's start is not this one's")
    }

    func testASearchsEndIsToldWithWhereItWasAsked() async {
        let (observers, heard) = listening()
        let model = SearchFormModel(happenings: observers)
        // What the checker is sure CADC would refuse is not sent: refused, and told so.
        _ = await model.executeRawQuery("SELECT * FROM caom2.Plane LIMIT 5")
        _ = await model.executeRawQuery("SELECT * FROM caom2.Plane LIMIT 5", fromEditor: true)
        XCTAssertEqual(heard.all, [.searchFinished(search: 1, tab: .adql, outcome: .refused, rows: nil),
                                   .searchFinished(search: 2, tab: .adql, outcome: .refused, rows: nil)])
    }

    func testAnExportWrittenIsToldByItsFolder() async throws {
        let (observers, heard) = listening()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let written = await ExportService(happenings: observers).exportAll(to: folder, modules: [])
        let bundle = try XCTUnwrap(written)
        XCTAssertEqual(heard.all, [.exportFinished(bundle: bundle.lastPathComponent, modules: 0)])
        XCTAssertFalse(bundle.lastPathComponent.contains(" "), "an id: Verbinal's own name, without spaces")
    }

    func testConflictsThatBeginWaitingAreToldByCollection() {
        let (observers, heard) = listening()
        let model = StorageSyncModel(tasks: TaskRegistry(), happenings: observers)
        func conflict(_ kind: String, _ file: String) -> SyncConflict {
            SyncConflict(kind: kind, key: file, fileName: file, title: "CANARY", reason: .bothChanged, fields: [],
                         otherDevice: "CANARY", otherChangedAt: nil, at: Date())
        }
        var status = StorageSync.Status(hasStorage: true, hasManifest: true, kinds: [], lastSync: nil, lastFailure: nil,
                                        running: false)
        status.conflicts = [conflict("research", "a.json")]
        model.status = status
        XCTAssertEqual(heard.all, [], "waiting when the sync is first read: not new")
        status.conflicts += [conflict("research", "b.json"), conflict("workflows", "c.json"), conflict("workflows", "d.json")]
        model.status = status
        model.status = status
        XCTAssertEqual(heard.all, [.syncConflicts(collection: "research", new: 1, waiting: 2),
                                   .syncConflicts(collection: "workflows", new: 2, waiting: 2)])
    }

    func testStatusMovesAreWhatTwoReadsShow() {
        XCTAssertEqual(StatusTransitions(previous: nil, current: ["a": "Running"]).moves, [], "the first read")
        let moves = StatusTransitions(previous: ["a": "Pending", "b": "Running", "c": "Running"],
                                      current: ["a": "Running", "b": "Running", "d": "Pending"]).moves
        XCTAssertEqual(moves, [.init(id: "a", from: "Pending", to: "Running"), .init(id: "c", from: "Running", to: nil),
                               .init(id: "d", from: nil, to: "Pending")])
    }
}

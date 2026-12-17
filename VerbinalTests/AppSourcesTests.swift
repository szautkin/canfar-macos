// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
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
        store.add(ComputeRun(request("r2"), author: .user))
        store.close("r2", as: ComputeRun.noResult)
        store.close("r2", as: ComputeRun.notSent)
        XCTAssertEqual(heard.all, [.computeRunFinished(execution: "r1", status: "ok", exitCode: 0),
                                   .computeRunFinished(execution: "r2", status: ComputeRun.noResult, exitCode: nil)],
                       "each run once, as it ended")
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

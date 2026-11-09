// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// A run kept in its project (plan 55 2.3): its record in `runs/<id>/run.json`
/// and its line in the runs table, found again by its key, merged across
/// devices, never dropped by the viewer's own saves.
@MainActor
final class AnalysisRunRecordTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("analysis-runs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func store() -> SpecProjectStore {
        SpecProjectStore(mac: MacProjectPlace(root: folder.appendingPathComponent("mac")), persistence: nil)
    }

    private let source = AnalysisInput(identity: "vos:spectra/a.fits", name: "a.fits", checksum: "md5:a")

    private func request(_ components: Int = 1) -> AnalysisRequest {
        AnalysisRequest(analysis: SpectrumAnalyses.fitLineProfile.id, inputs: [source],
                        band: .init(lower: 6550, upper: 6575, unit: "Angstrom"), parameters: ["components": .int(components)])
    }

    private func runner(_ log: ProjectRunLog, _ engine: FixtureEngine, id: String = "20261109-104233-0001") -> AnalysisRunner {
        AnalysisRunner(catalog: .standard, engines: [engine], cache: log, newRunID: { id })
    }

    // MARK: - D18: a run is never lost

    func testARunsProjectIsNamedAfterItsTargetAsStorageTakesItAndNeverTakesANameInUse() {
        // Found live (2026-11-09): storage answered "NGC 6720 North" with HTTP 500.
        XCTAssertEqual(SpecViewerModel.runProjectName("NGC 6720 North", taken: []), "NGC_6720_North")
        XCTAssertEqual(SpecViewerModel.runProjectName("Nébuleuse de l'Anneau", taken: []), "Nebuleuse_de_l_Anneau")
        XCTAssertEqual(SpecViewerModel.runProjectName("hst_o5k_x1d.fits.gz", taken: []), "hst_o5k_x1d", "a file's name without its extensions")
        XCTAssertEqual(SpecViewerModel.runProjectName("..a/b:c ", taken: []), "a_b_c")
        XCTAssertEqual(SpecViewerModel.runProjectName("  ", taken: []), "Spectrum")
        XCTAssertEqual(SpecViewerModel.runProjectName("[ ]", taken: []), "Spectrum")
        XCTAssertEqual(SpecViewerModel.runProjectName("HD 12345", taken: ["hd_12345", "HD_12345_2"]), "HD_12345_3")
        for title in ["NGC 6720 North", "..a/b:c ", "Nébuleuse de l'Anneau", "α Ori"] {
            let name = SpecViewerModel.runProjectName(title, taken: [])
            XCTAssertNil(SpecProjectStore.problem(with: name), title)
            XCTAssertNil(StorageName.problem(name), "storage takes it: \(name)")
        }
    }

    func testWithNoProjectOpenARunMakesOneOfWhatIsOpenAndOpensIt() async throws {
        let model = SpecViewerModel(identity: { FileIdentity.key($0) }, projects: store())
        let url = folder.appendingPathComponent("vega.csv")
        try Data("wavelength [Angstrom],flux\n6550,1\n6560,2\n6570,1\n".utf8).write(to: url)
        let opened = await model.open(url)
        let source = try XCTUnwrap(opened)

        let made = try await model.projectForRun(of: source)
        XCTAssertEqual(made, .init(name: "vega", place: .mac), "signed out: on this Mac")
        XCTAssertEqual(model.projects.open?.entry, made, "opened, so the runs after it go there too")
        XCTAssertEqual(model.projects.open?.project.sources.map(\.name), ["vega.csv"], "made of what is open")
        XCTAssertEqual(model.sources.map(\.id), [source.id], "the person's spectra stay as they were")
        let again = try await model.projectForRun(of: source)
        XCTAssertNil(again, "one is open: nothing made")

        model.projects.close()
        let second = try await model.projectForRun(of: source)
        XCTAssertEqual(second?.name, "vega_2", "the first is never written over")
    }

    func testOnlyARunOnCanfarMakesAProjectAndBeforeItRuns() async throws {
        let state = AppState()
        var asked: [String] = []
        state.analyses.projectForRun = { descriptor, _ in
            asked.append(descriptor.id)
            return nil
        }
        do {
            _ = try await state.analyses.run(request(), rerun: false)
            XCTFail("signed out: the run is refused")
        } catch {
            XCTAssertEqual(asked, [SpectrumAnalyses.fitLineProfile.id], "asked for its project first")
        }
    }

    func testAProjectFromBeforeRunsReadsWithNone() throws {
        let old = #"{"created":"2026-11-08T10:00:00Z","format":1,"name":"Old","rev":2,"sources":[],"view":{"lineLists":[],"redshift":0}}"#
        let file = try SpecProjectFile(data: Data(old.utf8))
        XCTAssertEqual(file.project.runs, [])
        XCTAssertEqual(file.rev, 2)
    }

    func testARunIsKeptInItsProjectAndFoundThereAgainByItsKey() async throws {
        let store = store()
        try await store.create(SpecProject(name: "HD_1", created: Date()), in: .mac)
        let engine = FixtureEngine(kind: .canfar)
        let log = ProjectRunLog(projects: store)
        let first = try await runner(log, engine).run(request())

        let record = folder.appendingPathComponent("mac/HD_1/runs/20261109-104233-0001/run.json")
        let kept = try AnalysisRun.decoded(from: Data(contentsOf: record))
        XCTAssertEqual(kept.id, first.run.id)
        XCTAssertEqual(kept.envelope, first.run.envelope, "the record is the run: its provenance and what it gave")
        XCTAssertEqual(kept.parameters, first.run.parameters)
        XCTAssertEqual(kept.finishedAt.timeIntervalSince1970, first.run.finishedAt.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(store.open?.project.runs.map(\.id), ["20261109-104233-0001"])
        XCTAssertEqual(store.open?.project.runs.first?.sources, ["vos:spectra/a.fits"])
        let saved = try SpecProjectFile(data: Data(contentsOf: folder.appendingPathComponent("mac/HD_1/project.json")))
        XCTAssertEqual(saved.project.runs.map(\.analysis), ["spec_fit_line_profile"], "the runs table is in project.json")

        // Another runner — another app run — finds it in the project.
        let again = try await runner(ProjectRunLog(projects: store), engine, id: "20261109-110000-0002").run(request())
        XCTAssertTrue(again.reused)
        XCTAssertEqual(again.run.id, "20261109-104233-0001")
        let sent = await engine.calls.count
        XCTAssertEqual(sent, 1)

        // Run again: a second run, its own folder, both in the table.
        _ = try await runner(log, engine, id: "20261109-110000-0003").run(request(), rerun: true)
        XCTAssertEqual(store.open?.project.runs.map(\.id), ["20261109-104233-0001", "20261109-110000-0003"])
    }

    func testTheViewersOwnSaveKeepsTheRuns() async throws {
        let model = SpecViewerModel(identity: { FileIdentity.key($0) }, projects: store())
        try await model.createProject(named: "Kept", in: .mac)
        _ = try await runner(ProjectRunLog(projects: model.projects), FixtureEngine(kind: .canfar)).run(request())
        let snapshot = model.projectSnapshot(name: "Kept", created: Date())
        XCTAssertEqual(snapshot.runs.map(\.id), ["20261109-104233-0001"], "a save of the viewer carries the runs it did not make")
    }

    func testTwoDevicesRunsAreBothKeptInTheOrderTheyFinished() throws {
        func run(_ id: String, at seconds: TimeInterval) throws -> SpecProject.Run {
            let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { id }).call(for: request())
            return SpecProject.Run(AnalysisRun(call: call, cacheKey: nil, startedAt: Date(timeIntervalSince1970: seconds),
                                               finishedAt: Date(timeIntervalSince1970: seconds + 5),
                                               envelope: FixtureEngine.holding(call)))
        }
        let base = SpecProject(name: "Both", created: Date(timeIntervalSince1970: 0), runs: [try run("r0", at: 100)])
        var mine = base
        mine.runs.append(try run("r2", at: 300))
        var theirs = base
        theirs.runs.append(try run("r1", at: 200))
        let merged = try SpecProjectFile.merge(base: base, mine: mine, theirs: theirs)
        XCTAssertEqual(merged.runs.map(\.id), ["r0", "r1", "r2"])
    }

    func testWithNoProjectOpenARunIsRememberedOnlyUntilAProjectIs() async throws {
        let store = store()
        let engine = FixtureEngine(kind: .canfar)
        let log = ProjectRunLog(projects: store)
        _ = try await runner(log, engine).run(request())
        let remembered = try await runner(log, engine, id: "x").run(request())
        XCTAssertTrue(remembered.reused, "no project: remembered for the app run")

        try await store.create(SpecProject(name: "Other", created: Date()), in: .mac)
        let inProject = try await runner(log, engine, id: "20261109-120000-0004").run(request())
        XCTAssertFalse(inProject.reused, "a project is never given a run it does not keep")
        XCTAssertEqual(store.open?.project.runs.map(\.id), ["20261109-120000-0004"])
    }

    func testAStorageProjectsRunIsWrittenBesideItsProjectFile() async throws {
        let remote = SpecProjectTests.FakeStorage()
        let store = store()
        store.signedIn(remote: remote, hasStorage: { true })
        try await store.create(SpecProject(name: "RV", created: Date()), in: .storage)
        _ = try await runner(ProjectRunLog(projects: store), FixtureEngine(kind: .canfar)).run(request())
        let record = await remote.file("Verbinal-Analysis/RV/runs/20261109-104233-0001/run.json")
        XCTAssertNotNil(record)
        let found = await store.run(forCacheKey: try XCTUnwrap(store.open?.project.runs.first?.cacheKey))
        XCTAssertEqual(found?.id, "20261109-104233-0001")
    }
}

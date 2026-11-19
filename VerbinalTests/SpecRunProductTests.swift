// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import XCTest
import VerbinalKit
@testable import Verbinal

/// A run's spectrum opens in Spec Viewer (plan 66 piece 0): a product the
/// run kept — a stack, a normalized spectrum — opens as its spectra, the one
/// the run was for first, saying the run that made it; into the project open
/// only when asked, as any file; for assistants by its run and product.
@MainActor
final class SpecRunProductTests: XCTestCase {
    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
    private var folder: URL!
    private var made: [String] = []

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("spec-product-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
        for name in made { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
    }

    /// Stack epochs' product, as the recipe writes it with astropy.
    private func stack(_ run: String) -> String {
        """
        # %ECSV 1.0
        # ---
        # datatype:
        # - {name: wavelength, unit: nm, datatype: float64}
        # - {name: flux, datatype: float64}
        # - {name: uncertainty, datatype: float64}
        # - {name: epochs, datatype: int64}
        # - {name: epoch_1, datatype: float64}
        # - {name: epoch_2, datatype: float64}
        # meta: !!omap
        # - {analysis: spec_stack_epochs}
        # - {version: 1.1.0}
        # - {run: \(run)}
        # - sources: [1525350i.fits, 1573200i.fits]
        # schema: astropy-2.0
        wavelength flux uncertainty epochs epoch_1 epoch_2
        656.1 1.0 0.1 2 1.1 0.9
        656.2 0.5 0.1 2 0.6 0.4
        656.3 1.0 0.1 2 0.9 1.1
        """
    }

    /// A project on this Mac — or in `remote`'s storage — holding a source,
    /// with a Stack epochs run whose product is written, and a line fit's.
    private func project(_ state: AppState, in place: SpecProjectPlace = .mac) async throws -> (run: AnalysisRun, path: String) {
        let a = folder.appendingPathComponent("a.csv")
        try Data("wavelength [nm],flux\n656.1,1\n656.2,2\n656.3,1\n".utf8).write(to: a)
        _ = await state.analysisWorkspace.open(a)
        let name = "Products_\(UUID().uuidString.prefix(6))"
        made.append(name)
        try await state.projectSession.createProject(named: name, in: place, adding: true)
        let epochs: [AnalysisInput] = [.init(identity: "vos:1525350i.fits", name: "1525350i.fits", checksum: "sha256:1"),
                                       .init(identity: "vos:1573200i.fits", name: "1573200i.fits", checksum: "sha256:2")]
        for (id, analysis, inputs) in [("20261114-150000-0001", SpectrumAnalyses.stackEpochs.id, epochs),
                                       ("20261114-150000-0002", SpectrumAnalyses.fitLineProfile.id, [epochs[0]])] {
            let runner = AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)],
                                        cache: ProjectRunLog(projects: state.projectSession.projects), newRunID: { id })
            _ = try await runner.run(AnalysisRequest(analysis: analysis, inputs: inputs, band: .init(lower: 656, upper: 657, unit: "nm")))
        }
        let found = await state.projectSession.projects.run(id: "20261114-150000-0001")
        let run = try XCTUnwrap(found, "the stack's run is kept")
        let path = try XCTUnwrap(run.envelope.products["table"])
        try await state.projectSession.projects.writeFile(Data(stack(run.id).utf8), path)
        return (run, path)
    }

    private func opened(_ workspace: SpecViewerModel, named name: String) async throws -> SpecSource {
        for _ in 0..<200 {
            if let source = workspace.sources.first(where: { $0.url.lastPathComponent == name }) { return source }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("\(name) never opened")
        throw CancellationError()
    }

    /// Changed by plan 69 D5. Before, Open in Spec Viewer asked first, as any
    /// file going into the project open. Now Open as a Source puts it in the
    /// project at once — the person chose it there: the stack and each epoch,
    /// the stack shown, saying the run that made it, to the person and to an
    /// assistant alike.
    func testARunsSpectrumOpensAsASourceAndSaysTheRunThatMadeIt() async throws {
        let state = AppState()
        let (run, path) = try await project(state)
        try await state.openProduct(path, of: run)
        XCTAssertNil(state.projectSession.pendingAdd, "nothing asked")
        let source = try await opened(state.analysisWorkspace, named: (path as NSString).lastPathComponent)
        XCTAssertEqual(source.choices.map(\.name), ["Stack", "Epoch 1", "Epoch 2"])
        XCTAssertEqual(source.chosen, "flux", "the stack shown")
        XCTAssertEqual(source.spectrum?.provenance.run?.run, run.id)
        let file = try XCTUnwrap(state.projectSession.projects.open.map {
            URL(fileURLWithPath: state.projectSession.projects.location(of: $0.entry)).deletingLastPathComponent().appendingPathComponent(path)
        })
        XCTAssertEqual(source.identity, FileIdentity.key(file), "the project's own file, where it is: nothing copied")
        XCTAssertTrue(state.projectSession.projectSnapshot(of: try XCTUnwrap(state.projectSession.projects.open?.project)).sources
            .contains { $0.identity == source.identity }, "in the project now")

        let view = try await call(state, "get_analysis_view", "{}")
        let sources = try XCTUnwrap(view.body["sources"] as? [[String: Any]])
        XCTAssertEqual(sources.first { $0["identity"] as? String == source.identity }?["madeBy"] as? String,
                       "Stack epochs, run 20261114-150000-0001, from 1525350i.fits, 1573200i.fits")
    }

    /// In storage: read from there, known by where it is — `vos:` — not by a copy.
    func testAStorageProjectsSpectrumIsKnownByWhereItIsThere() async throws {
        let state = AppState()
        let remote = SpecProjectTests.FakeStorage()
        state.projectSession.projects.signedIn(remote: remote, hasStorage: { true })
        await state.projectSession.projects.refresh()
        let (run, path) = try await project(state, in: .storage)
        try await state.openProduct(path, of: run)
        let source = try await opened(state.analysisWorkspace, named: (path as NSString).lastPathComponent)
        let entry = try XCTUnwrap(state.projectSession.projects.open?.entry)
        XCTAssertEqual(source.identity, "vos:\(StorageProjectPlace.folder)/\(entry.name)/\(path)")
        XCTAssertEqual(source.choices.count, 3)
    }

    /// Handout 72's report: in storage, each read is a new copy here, and the check compared the
    /// copies — the product added again became a second member. Known by where it is there (`vos:`),
    /// one in the project already is selected, nothing read again; another copy of it is that file too.
    func testAStorageProductThereAlreadyIsSelectedNotAddedOrReadAgain() async throws {
        let state = AppState()
        let remote = SpecProjectTests.FakeStorage()
        state.projectSession.projects.signedIn(remote: remote, hasStorage: { true })
        await state.projectSession.projects.refresh()
        let (run, path) = try await project(state, in: .storage)
        let workspace = state.analysisWorkspace
        let added = try await call(state, "add_to_project", #"{"run":"\#(run.id)"}"#)
        XCTAssertTrue(added.ok, added.text)
        let source = try await opened(workspace, named: (path as NSString).lastPathComponent)
        let stored = "\(StorageProjectPlace.folder)/\(try XCTUnwrap(state.projectSession.projects.open?.entry).name)/\(path)"
        let first = await remote.reads.filter { $0 == stored }.count
        XCTAssertEqual(first, 1)

        workspace.selectedID = workspace.sources.first { $0.id != source.id }?.id
        let again = try await call(state, "add_to_project", #"{"run":"\#(run.id)"}"#)
        XCTAssertTrue(again.ok, again.text)
        try await state.openProduct(path, of: run)
        XCTAssertEqual(workspace.sources.filter { $0.identity == source.identity }.count, 1, "one member, not two")
        XCTAssertEqual(workspace.selectedID, source.id, "the one there, selected")
        let after = await remote.reads.filter { $0 == stored }.count
        XCTAssertEqual(after, 1, "nothing read again")

        let copied = await state.storageCopy(stored)
        let copy = try XCTUnwrap(copied)
        XCTAssertNotEqual(copy.standardizedFileURL, source.url.standardizedFileURL, "a new copy here")
        XCTAssertTrue(workspace.isOpen(copy), "the same file in storage")
        let reopened = await workspace.openItem(copy)
        XCTAssertEqual(reopened?.id, source.id)
        do throws(AddToProjectRefusal) {
            _ = try await state.addToProject(SpecSourceFile(url: copy), by: .assistant)
            XCTFail("in the project already")
        } catch {
            XCTAssertTrue(error.message.contains("already"), error.message)
        }
        XCTAssertEqual(workspace.sources.filter { $0.identity == source.identity }.count, 1)
    }

    /// An assistant adds it by its run and product — changed by plan 69 phase 7: `add_to_project` with
    /// `run` is Open as a Source's twin, into the project at once (D5), and one there already is
    /// selected; `open_spectrum` opens files, never a run. A table of values, an unknown run, two ways of
    /// naming the file, no project: refused, each saying why.
    func testAnAssistantAddsARunsSpectrumByItsRunAndProduct() async throws {
        let state = AppState()
        _ = try await project(state)
        let looked = try await call(state, "open_spectrum", #"{"run":"20261114-150000-0001"}"#)
        XCTAssertFalse(looked.ok, "Spec Viewer opens files, not runs: \(looked.text)")

        let added = try await call(state, "add_to_project", #"{"run":"20261114-150000-0001","product":"table"}"#)
        XCTAssertTrue(added.ok, added.text)
        let source = try await self.opened(state.analysisWorkspace, named: "20261114-150000-0001_table.ecsv")
        XCTAssertEqual(source.choices.map(\.name), ["Stack", "Epoch 1", "Epoch 2"], "added to the project")
        XCTAssertEqual(state.projectSession.assistantNote?.what, .added(source.id), "the bar says who added it")
        XCTAssertTrue(state.specViewer.sources.isEmpty, "Spec Viewer is in no project")

        let again = try await call(state, "add_to_project", #"{"run":"20261114-150000-0001"}"#)
        XCTAssertTrue(again.ok, "its one spectrum product, named or not: \(again.text)")
        XCTAssertEqual(state.analysisWorkspace.sources.filter { $0.url.lastPathComponent == "20261114-150000-0001_table.ecsv" }.count, 1,
                       "there already: selected, not added again")
        XCTAssertEqual(state.analysisWorkspace.selectedID, source.id)

        let values = try await call(state, "add_to_project", #"{"run":"20261114-150000-0002","product":"profile"}"#)
        XCTAssertFalse(values.ok)
        XCTAssertTrue(values.text.contains("no spectrum"), values.text)
        let unknown = try await call(state, "add_to_project", #"{"run":"20990101-000000-0000"}"#)
        XCTAssertFalse(unknown.ok)
        XCTAssertTrue(unknown.text.contains("list_analysis_runs"), unknown.text)
        let both = try await call(state, "add_to_project", #"{"run":"20261114-150000-0001","path":"/tmp/a.csv"}"#)
        XCTAssertFalse(both.ok)
        XCTAssertTrue(both.text.contains("one of"), both.text)
        state.projectSession.closeProject()
        let closed = try await call(state, "add_to_project", #"{"run":"20261114-150000-0001"}"#)
        XCTAssertFalse(closed.ok)
        XCTAssertTrue(closed.text.contains("No project is open"), closed.text)
    }

    private func call(_ state: AppState, _ name: String, _ json: String) async throws -> (ok: Bool, body: [String: Any], text: String) {
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == name }, name)
        let result = await tool.invoke(arguments: Data(json.utf8), context: context)
        if case .data(let data) = result {
            return (true, (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:], String(decoding: data, as: UTF8.self))
        }
        return (false, [:], "\(result)")
    }
}

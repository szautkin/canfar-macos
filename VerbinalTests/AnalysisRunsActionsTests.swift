// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// The runs list's actions (plan 55 2.9.3c): every run of an analysis side
/// by side; a run deleted — its line, its folder, its products — said in
/// full first, and proposed by an assistant as a removal from where it is.
@MainActor
final class AnalysisRunsActionsTests: XCTestCase {
    private let fit = SpectrumAnalyses.fitLineProfile
    private var context: AIToolContext { AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget()) }

    private func project(_ state: AppState, runs ids: [String]) async throws -> String {
        let name = "Runs_\(UUID().uuidString.prefix(6))"
        try await state.projectSession.createProject(named: name, in: .mac, adding: true)
        for (index, id) in ids.enumerated() {
            let runner = AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)],
                                        cache: ProjectRunLog(projects: state.projectSession.projects), newRunID: { id })
            _ = try await runner.run(AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "vos:a.fits", name: "a.fits", checksum: "sha256:\(index)")],
                                                     band: .init(lower: 6550, upper: 6575, unit: "Angstrom")))
        }
        return name
    }

    private func keepFailed(_ state: AppState, id: String) async {
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "vos:a.fits", name: "a.fits")])
        await state.projectSession.projects.keep(failed: SpecProject.Run(
            failed: request, version: fit.version, engine: .canfar,
            failure: .failed(code: "x", text: "stopped", details: nil), id: id, at: Date()))
    }

    func testEveryRunOfAnAnalysisGoesIntoOneTableInTheProject() async throws {
        let state = AppState()
        let name = try await project(state, runs: ["20261109-160000-0001", "20261109-160000-0002"])
        defer { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
        let at = try await state.exportAnalysisTable(.init(analysis: fit.id, format: "csv", to: .project, place: "mac"))
        XCTAssertTrue(at.hasSuffix("\(name)/products/spec_fit_line_profile_runs.csv"), at)
        let lines = try String(contentsOfFile: at, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 3, "a header and a row per run")
        XCTAssertTrue(lines[1].hasPrefix("20261109-160000-0001,"))
    }

    func testADeletedRunTakesItsFolderAndProductsAndLeavesTheOthers() async throws {
        let state = AppState()
        let name = try await project(state, runs: ["20261109-170000-0001", "20261109-170000-0002"])
        defer { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
        let folder = MacProjectPlace.standard.root.appendingPathComponent(name)
        _ = try await state.exportAnalysisRun(.init(run: "20261109-170000-0001", what: .values, format: "csv", to: .project, place: "mac"))
        _ = try await state.exportAnalysisRun(.init(run: "20261109-170000-0002", what: .values, format: "csv", to: .project, place: "mac"))
        let read = await state.projectSession.projects.run(id: "20261109-170000-0001")
        let shown = try XCTUnwrap(read)
        state.analyses.inspector.show(shown)

        let removal = try await state.removal(ofRun: "20261109-170000-0001")
        XCTAssertEqual(removal.place, "mac")
        XCTAssertEqual(removal.products.map { ($0 as NSString).lastPathComponent }, ["20261109-170000-0001_values.csv"], "its own only")
        XCTAssertEqual(removal.said, "its folder (its request, spectrum, result and record) and its product")

        try await state.deleteAnalysisRun("20261109-170000-0001")
        XCTAssertEqual(state.projectSession.projects.open?.project.runs.map(\.id), ["20261109-170000-0002"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("runs/20261109-170000-0001").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("products/20261109-170000-0001_values.csv").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("runs/20261109-170000-0002/run.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("products/20261109-170000-0002_values.csv").path))
        XCTAssertNil(state.analyses.inspector.shown, "the result shown was the run deleted")
    }

    /// A project's file is read from storage, where anyone it is shared with may have written it.
    func testARunsIdOrProductThatLeavesItsFolderIsRefused() async throws {
        let state = AppState()
        let name = try await project(state, runs: ["20261109-190000-0001"])
        defer { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
        let read = await state.projectSession.projects.run(id: "20261109-190000-0001")
        let run = try XCTUnwrap(read)
        do {
            _ = try await state.productFile("products/../../../x", of: run)
            XCTFail("outside the project")
        } catch {
            XCTAssertTrue(Problem(error).message.contains("not a product"), Problem(error).message)
        }
        XCTAssertNil(state.productIdentity("/etc/hosts", of: run))

        await keepFailed(state, id: "..")
        do {
            _ = try await state.removal(ofRun: "..")
            XCTFail("its folder is the project's own")
        } catch {
            XCTAssertTrue(Problem(error).message.contains("not a run"), Problem(error).message)
        }
    }

    func testAFailedRunIsRefusedForExportAndCanStillBeDeleted() async throws {
        let state = AppState()
        let name = try await project(state, runs: ["20261109-200000-0001"])
        defer { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
        await keepFailed(state, id: "20261109-200000-0002")
        XCTAssertThrowsError(try state.analysisRunPlace("20261109-200000-0002"))
        XCTAssertNoThrow(try state.analysisRunPlace("20261109-200000-0002", toExport: false))
    }

    func testAnAssistantsDeleteIsARemovalFromWhereTheRunIsAndWaits() async throws {
        let state = AppState()
        let name = try await project(state, runs: ["20261109-180000-0001"])
        defer { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
        XCTAssertEqual(DeleteAnalysisRunTool.verbClass, .destructive)
        XCTAssertEqual(ChangeCatalog.kind(ofTool: "delete_analysis_run"), .removeFromStorage)
        let tool = DeleteAnalysisRunTool { [state] id in try await state.analysisRunRemoval(id) }
        let plan = try await tool.plan(.init(run: "20261109-180000-0001"), context: context)
        let proposal = PendingProposal(toolName: "delete_analysis_run", kind: plan.kind, summary: plan.summary,
                                       payload: plan.payload, origin: .external(clientID: "t"))
        XCTAssertEqual(ChangeCatalog.kind(of: proposal), .removeFilesOnMac, "the project is on this Mac")
        XCTAssertTrue(plan.summary.contains("from this Mac"), plan.summary)
        let storage = PendingProposal(toolName: "delete_analysis_run", kind: plan.kind, summary: "",
                                      payload: try JSONEncoder().encode(AnalysisRunRemoval(run: "r", place: "storage", folder: "f", products: [])),
                                      origin: .external(clientID: "t"))
        XCTAssertEqual(ChangeCatalog.kind(of: storage), .removeFromStorage)

        let table = ExportAnalysisTableTool { [state] analysis in try await MainActor.run { try state.analysisTablePlace(analysis) } }
        let tablePlan = try await table.plan(.init(analysis: fit.id), context: context)
        let tableProposal = PendingProposal(toolName: "export_analysis_table", kind: tablePlan.kind, summary: tablePlan.summary,
                                            payload: tablePlan.payload, origin: .external(clientID: "t"))
        XCTAssertEqual(ChangeCatalog.kind(of: tableProposal), .filesOnMac)
    }
}

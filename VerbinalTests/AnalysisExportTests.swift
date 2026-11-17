// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// A result's Export (plan 55 2.9.3b): its figure or its values, into its
/// project's products or onto this Mac — the sheet's and the tool's alike,
/// proposed by an assistant as the kind of where it writes.
@MainActor
final class AnalysisExportTests: XCTestCase {
    private let fit = SpectrumAnalyses.fitLineProfile
    private var context: AIToolContext { AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget()) }

    private func project(_ state: AppState) async throws -> (name: String, run: AnalysisRun) {
        let name = "Export_\(UUID().uuidString.prefix(6))"
        try await state.projectSession.createProject(named: name, in: .mac, adding: true)
        let engine = FixtureEngine(kind: .canfar)
        let runner = AnalysisRunner(catalog: .standard, engines: [engine],
                                    cache: ProjectRunLog(projects: state.projectSession.projects), newRunID: { "20261109-150000-0001" })
        let outcome = try await runner.run(AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "vos:a.fits", name: "a.fits", checksum: "sha256:a")],
                                                           band: .init(lower: 6550, upper: 6575, unit: "Angstrom")))
        return (name, outcome.run)
    }

    func testValuesAndAFigureGoIntoTheRunsProjectBesideItsProducts() async throws {
        let state = AppState()
        let (name, run) = try await project(state)
        defer { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
        XCTAssertEqual(AnalysisExport.fileName(run, .values, format: "ecsv"), "20261109-150000-0001_values.ecsv")

        let values = try await state.exportAnalysisRun(.init(run: run.id, what: .values, format: "ecsv", to: .project, place: "mac"))
        let text = try String(contentsOfFile: values, encoding: .utf8)
        XCTAssertTrue(values.hasSuffix("\(name)/products/20261109-150000-0001_values.ecsv"), values)
        XCTAssertTrue(text.hasPrefix("# %ECSV 1.0"))
        XCTAssertTrue(text.contains("#   run: 20261109-150000-0001\n"), "with the run's provenance")

        let figure = try await state.exportAnalysisRun(.init(run: run.id, what: .figure, format: "png", scale: 1, to: .project, place: "mac"))
        let png = try Data(contentsOf: URL(fileURLWithPath: figure))
        XCTAssertEqual(Array(png.prefix(4)), [0x89, 0x50, 0x4E, 0x47], "a PNG")
    }

    func testAnAssistantsExportIsTheKindOfWhereItWritesAndNamesTheRun() async throws {
        let state = AppState()
        let (name, run) = try await project(state)
        defer { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
        let tool = ExportAnalysisRunTool { [state] id in try await MainActor.run { try state.analysisRunPlace(id) } }

        let plan = try await tool.plan(.init(run: run.id, what: "values"), context: context)
        let proposal = PendingProposal(toolName: "export_analysis_run", kind: plan.kind, summary: plan.summary,
                                       payload: plan.payload, origin: .external(clientID: "t"))
        XCTAssertEqual(ChangeCatalog.kind(of: proposal), .filesOnMac, "a project on this Mac")
        XCTAssertTrue(plan.summary.contains("into its project on this Mac"), plan.summary)
        let request = try JSONDecoder().decode(AnalysisExportRequest.self, from: plan.payload)
        XCTAssertEqual(request.format, "ecsv")

        let storage = PendingProposal(toolName: "export_analysis_run", kind: plan.kind, summary: "",
                                      payload: try JSONEncoder().encode(AnalysisExportRequest(run: run.id, what: .figure, format: "png",
                                                                                              to: .project, place: "storage")),
                                      origin: .external(clientID: "t"))
        XCTAssertEqual(ChangeCatalog.kind(of: storage), .addToStorage, "into the person's storage")

        do {
            _ = try await tool.plan(.init(run: run.id, what: "figure", format: "ecsv"), context: context)
            XCTFail("a figure is png or pdf")
        } catch let failure as ToolFailureReason {
            XCTAssertTrue("\(failure)".contains("png or pdf"), "\(failure)")
        }
        do {
            _ = try await tool.plan(.init(run: "nope"), context: context)
            XCTFail("no such run")
        } catch let failure as ToolFailureReason {
            XCTAssertTrue("\(failure)".contains("list_analysis_runs"), "\(failure)")
        }
    }

    func testTheFiguresLegendSaysWhatMadeItAndWhatItFound() throws {
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "r1" })
            .call(for: AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "x", name: "x1d.fits")],
                                       band: .init(lower: 6550, upper: 6575, unit: "Angstrom")))
        var envelope = FixtureEngine.holding(call)
        envelope.values = ["centre_1": .init(value: 6563.02, sigma: 0.03, unit: "Angstrom"),
                           "amplitude_1": .init(value: 2, sigma: 0.1, unit: "erg s-1 cm-2 Angstrom-1")]
        let run = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: envelope)
        let legend = Dictionary(AnalysisFigure.legend(run, fit), uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(legend["Run ID"], "r1")
        XCTAssertEqual(legend["Band"], "6550–6575 Å")
        XCTAssertEqual(legend["Profile"], "Gaussian", "a choice by its title")
        // The result's own label and value — to the digits its σ holds at two figures (plan 59 A7) — the unit as people write it.
        XCTAssertEqual(legend["Centre"], "6563.020 ± 0.030 Å", "the result's own label, the unit as people write it")
        XCTAssertEqual(AnalysisFigure.axisTitle("Angstrom"), "Wavelength (Å)")
        XCTAssertEqual(AnalysisFigure.axisTitle("GHz"), "Frequency (GHz)")
        XCTAssertEqual(AnalysisFigure.unit(of: .spectral, run, fit), "Angstrom", "the axis's title")
        XCTAssertEqual(AnalysisFigure.unit(of: .flux, run, fit), "erg s-1 cm-2 Angstrom-1")
        XCTAssertEqual(AnalysisFigure.title(run, fit), "Fit line profile — x1d.fits")
    }
}

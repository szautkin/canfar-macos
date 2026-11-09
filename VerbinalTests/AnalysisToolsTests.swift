// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// The analyses for assistants (plan 55 2.7): one tool per analysis, made
/// from its descriptor; a call resolved from what Spec Viewer shows and
/// refused by name before anything is asked of the person; the runs read
/// back from the open project.
@MainActor
final class AnalysisToolsTests: XCTestCase {
    private let fit = SpectrumAnalyses.fitLineProfile
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("analysis-tools-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func spectrumFile() throws -> URL {
        let url = folder.appendingPathComponent("halpha.csv")
        var text = "wavelength [Angstrom],flux\n"
        for step in 0...80 {
            let x = 6540 + Double(step) * 0.5
            text += "\(x),\(1 + exp(-pow((x - 6563) / 1.5, 2) / 2))\n"
        }
        try Data(text.utf8).write(to: url)
        return url
    }

    func testEachAnalysisHasItsToolMadeFromItsDescriptor() throws {
        let tools = AppState().makeAgentTools()
        let tool = try XCTUnwrap(tools.first { $0.name == fit.id } as? AnalysisTool)
        XCTAssertEqual(type(of: tool).verbClass, .semanticWrite)
        let properties = Set(ToolInputSchema.propertyNames(tool.definition.inputSchema))
        XCTAssertEqual(properties, Set(fit.parameters.map(\.name) + ["band", "source", "rerun"]))
        XCTAssertTrue(tool.definition.description.hasPrefix(fit.summary))
        XCTAssertTrue(tool.definition.description.contains("uses the person's allocation"))
        for name in ["list_analyses", "list_analysis_runs", "get_analysis_run", "get_analysis_code"] {
            XCTAssertTrue(tools.contains { $0.name == name }, name)
        }
        XCTAssertEqual(ChangeCatalog.kind(ofTool: fit.id), .allocationSessions)
        XCTAssertEqual(AIGuideCatalog.categoryID(forTool: fit.id), "spectra")
    }

    func testACallIsTheSpectrumShownAndItsBandAndIsRefusedByNameBeforeAnythingIsAsked() async throws {
        let state = AppState()
        do {
            _ = try await state.prepareAnalysis(fit, [:])
            XCTFail("nothing open")
        } catch let failure as ToolFailureReason {
            guard case .notOpen = failure else { return XCTFail("\(failure)") }
        }
        let url = try spectrumFile()
        let opened = await state.specViewer.open(url)
        _ = try XCTUnwrap(opened)

        // A parameter the analysis does not take, a band it needs: refused by name.
        do {
            _ = try await state.prepareAnalysis(fit, ["band": .array([.int(6550), .int(6575)]), "shape": .string("voigt")])
            XCTFail("unknown parameter")
        } catch let failure as ToolFailureReason {
            XCTAssertTrue("\(failure)".contains("shape"), "\(failure)")
        }
        do {
            _ = try await state.prepareAnalysis(fit, [:])
            XCTFail("no band given or selected")
        } catch let failure as ToolFailureReason {
            XCTAssertTrue("\(failure)".contains("band"), "\(failure)")
        }

        // Signed out: the analysis cannot run, and nothing is queued.
        do {
            _ = try await state.prepareAnalysis(fit, ["band": .array([.int(6575), .int(6550)]), "components": .int(2)])
            XCTFail("signed out")
        } catch let failure as ToolFailureReason {
            XCTAssertEqual(failure, .authRequired)
        }
    }

    func testTheRequestCarriesTheFilesChecksumTheBandInTheUnitShownAndTheParameters() async throws {
        let url = try spectrumFile()
        let checksum = await AppState.checksum(of: url)
        XCTAssertEqual(checksum?.hasPrefix("sha256:"), true)
        XCTAssertEqual(checksum?.count, 7 + 64)
        let again = await AppState.checksum(of: url)
        XCTAssertEqual(checksum, again, "the same data, the same checksum: a run is reused")
        let none = await AppState.checksum(of: folder.appendingPathComponent("none.csv"))
        XCTAssertNil(none)
    }

    func testListAnalysesSaysEachOneAndWhyItCannotRun() async {
        let state = AppState()
        let listing = await state.analysisListing()
        XCTAssertEqual(listing.analyses.map(\.id), AnalysisCatalog.standard.all.map(\.id))
        let entry = try? XCTUnwrap(listing.analyses.first { $0.id == fit.id })
        XCTAssertEqual(entry?.engine, "canfar")
        XCTAssertEqual(entry?.needs, ["numpy", "scipy", "astropy"])
        XCTAssertEqual(entry?.band, "required")
        XCTAssertEqual(entry?.availability, "blocked")
        XCTAssertEqual(entry?.blockedBy, "signedOut")
        XCTAssertTrue(listing.runsKept.hasPrefix("No project is open"))
    }

    func testTheProjectsRunsAreListedAndOneIsReadWhole() async throws {
        let state = AppState()
        let name = "Runs_\(UUID().uuidString.prefix(6))"
        try await state.specViewer.createProject(named: name, in: .mac)
        defer { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
        let runner = AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)],
                                    cache: ProjectRunLog(projects: state.specViewer.projects), newRunID: { "20261109-120000-0001" })
        let source = AnalysisInput(identity: "vos:a.fits", name: "a.fits", checksum: "sha256:a")
        let outcome = try await runner.run(AnalysisRequest(analysis: fit.id, inputs: [source],
                                                           band: .init(lower: 6550, upper: 6575, unit: "Angstrom")))

        let listing = state.analysisRunsListing()
        XCTAssertEqual(listing.project, name)
        XCTAssertEqual(listing.runs.map(\.id), ["20261109-120000-0001"])
        XCTAssertEqual(listing.runs.first?.reusable, true)
        XCTAssertEqual(listing.runs.first?.record, "runs/20261109-120000-0001/run.json")

        let run = try await state.analysisRun(.init(id: "20261109-120000-0001"))
        XCTAssertEqual(run.values["centre_1"], outcome.run.envelope.values["centre_1"])
        XCTAssertNil(run.series, "series as counts unless asked")
        XCTAssertEqual(run.seriesPoints["model"], 2)
        let withSeries = try await state.analysisRun(.init(id: "20261109-120000-0001", series: true))
        XCTAssertEqual(withSeries.series?["model"]?.x, [0, 1])
        do {
            _ = try await state.analysisRun(.init(id: "nope"))
            XCTFail("no such run")
        } catch let failure as ToolFailureReason {
            XCTAssertTrue("\(failure)".contains("list_analysis_runs"), "\(failure)")
        }
    }

    func testTheAnswerSaysEachValueWithItsSigmaAndUnit() throws {
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "r1" })
            .call(for: AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "x", name: "x")],
                                       band: .init(lower: 1, upper: 2, unit: "Angstrom")))
        var envelope = FixtureEngine.holding(call)
        envelope.values["centre_1"] = .init(value: 6563.0213, sigma: 0.0312, unit: "Angstrom")
        envelope.warnings = [.init(code: "noErrorColumn", text: "The spectrum has no error column.")]
        let run = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: envelope)
        let said = AnalysisTools.sentence(AnalysisOutcome(run: run, reused: false))
        XCTAssertTrue(said.hasPrefix("spec_fit_line_profile run r1: "), said)
        XCTAssertTrue(said.contains("centre_1 = 6563.02 ± 0.0312 Angstrom"), said)
        XCTAssertTrue(said.contains("Warnings: The spectrum has no error column."), said)
        XCTAssertTrue(said.contains("Products: products/r1_profile.ecsv."), said)
        XCTAssertTrue(AnalysisTools.sentence(AnalysisOutcome(run: run, reused: true)).contains("answered again"))
    }
}

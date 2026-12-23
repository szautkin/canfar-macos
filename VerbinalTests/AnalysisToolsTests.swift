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

    override func setUpWithError() throws { folder = try temporaryFolder("analysis-tools") }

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
        // Changed by plan 69 phase 7: the analyses are Remote Analysis's, in its area (D3).
        XCTAssertEqual(AIGuideCatalog.categoryID(forTool: fit.id), "analysis")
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
        let opened = await state.analysisWorkspace.open(url)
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

        // Signed out: the analysis cannot run, and nothing is queued — in a project (plan 67 D3: none, and that is said first).
        _ = try await AnalysisInspectorTests.openProject(state, removedAfter: self)
        do {
            _ = try await state.prepareAnalysis(fit, ["band": .array([.int(6575), .int(6550)]), "components": .int(2)])
            XCTFail("signed out")
        } catch let failure as ToolFailureReason {
            XCTAssertEqual(failure, .authRequired)
        }
    }

    /// Seen live (plan 65, 2026-11-13): a band in Å, the unit shown, for a
    /// spectrum in GHz, and a template redshift of a CO line, were each
    /// "ready" — the first saying a σ column was missing that is there — and
    /// would have been refused only on CANFAR. Now refused before anything
    /// is asked, alike by the tool, by check_analysis and by the form.
    func testARunThatCanFindNothingIsRefusedBeforeItIsSent() async throws {
        let state = AppState()
        let viewer = state.analysisWorkspace
        let radio = folder.appendingPathComponent("co.csv")
        var text = "frequency [GHz],flux [K],err\n"
        for step in 0...40 { text += "\(230.5 + Double(step) / 1000),\(step == 20 ? 1.2 : 0.01),0.005\n" }
        try Data(text.utf8).write(to: radio)
        let openedRadio = await viewer.open(radio)
        let co = try XCTUnwrap(openedRadio)
        let openedHalpha = await viewer.open(try spectrumFile())
        _ = try XCTUnwrap(openedHalpha)
        XCTAssertEqual(viewer.shownSpectralUnit, .angstroms, "the Hα spectrum is shown: a band is said in Å")
        let name = try XCTUnwrap(AppState.openSources(of: .spectrum, in: viewer).first { $0.id == co.id }).said

        let band: JSONValue = .array([.double(230.53), .double(230.545)])
        let missed = "The band, 230.53–230.545 Å, holds none of \(name)'s points, which cover 230.5–230.54 GHz."
        let checked = try await state.checkAnalysis(["analysis": .string(fit.id), "source": .string("co.csv"), "band": band])
        XCTAssertEqual(checked.problems, [missed])
        XCTAssertFalse(checked.cautions.contains { $0.code == "noErrorColumn" }, "its σ is there: \(checked.cautions)")

        let redshift = SpectrumAnalyses.templateRedshift
        let unreached = "\(name) covers 230.5–230.54 GHz; up to z 2, the templates reach only 1109.72–31459.5 Å: none can be compared with it."
        let template = try await state.checkAnalysis(["analysis": .string(redshift.id), "source": .string("co.csv")])
        XCTAssertEqual(template.problems, [unreached])
        do {
            _ = try await state.prepareAnalysis(redshift, ["source": .string("co.csv")])
            XCTFail("refused")
        } catch let failure as ToolFailureReason {
            XCTAssertEqual(failure, .invalidArgument(unreached), "said before signing in is asked for")
        }

        viewer.selectedID = co.id
        func refused(_ analysis: AnalysisDescriptor) -> String? {
            AnalysisInspector.refused(AnalysisInspector.setup(analysis, state), in: state.analyses.inspector)
        }
        XCTAssertEqual(refused(redshift), unreached, "the form says it under Run, which waits")
        XCTAssertNil(refused(fit))
    }

    /// Plan 67 D3 (the person, 2026-11-13): "enable Run button only after user
    /// create a Project". A run no longer makes a project (plan 55 D18,
    /// withdrawn; seen live it made "16293-2422_2"): with none open, the form
    /// says so and Run waits, and the tool refuses, naming the projects that
    /// hold the spectrum — before signing in is asked for.
    func testARunNeedsAnOpenProjectAndNoneIsMadeForIt() async throws {
        let state = AppState()
        let viewer = state.analysisWorkspace
        let normalize = SpectrumAnalyses.normalizeContinuum
        let url = try spectrumFile()
        let opened = await viewer.open(url)
        _ = try XCTUnwrap(opened)
        XCTAssertNil(state.projectSession.projects.open)
        XCTAssertEqual(AnalysisInspector.missing(normalize, viewer, state.analyses.inspector, [:], projects: state.projectSession.projects),
                       "Create or open a project to keep this run in.")
        let before = state.projectSession.projects.entries.count
        do {
            _ = try await state.prepareAnalysis(normalize, [:])
            XCTFail("refused: no project open")
        } catch let failure as ToolFailureReason {
            XCTAssertTrue(failure.message.hasPrefix("No project is open: a run is kept in one"), failure.message)
        }
        XCTAssertNil(state.projectSession.projects.open, "none was made")
        XCTAssertEqual(state.projectSession.projects.entries.count, before)

        // A project that holds it, closed: the refusal names it.
        let name = "Halpha-\(UUID().uuidString.prefix(6))"
        try await state.projectSession.createProject(named: name, in: .mac, adding: true)
        let entry = try XCTUnwrap(state.projectSession.projects.open?.entry)
        FixtureProject.remove(URL(fileURLWithPath: state.projectSession.projects.location(of: entry)).deletingLastPathComponent(),
                              of: state, after: self)
        state.projectSession.closeProject()
        let reopened = await viewer.open(url)   // closing the project closed its spectra
        _ = try XCTUnwrap(reopened)
        do {
            _ = try await state.prepareAnalysis(normalize, [:])
            XCTFail("refused: no project open")
        } catch let failure as ToolFailureReason {
            XCTAssertTrue(failure.message.contains("“\(name)”"), "the project that holds it, named: \(failure.message)")
        }

        // Opened, with its spectrum, the form has nothing more to ask.
        _ = try await state.projectSession.openProject(entry) { _ in url }
        XCTAssertNil(AnalysisInspector.missing(normalize, viewer, state.analyses.inspector, [:], projects: state.projectSession.projects))
    }

    /// QA 2026-11-14: a check that already says what its call refuses is not
    /// "ready"; and a band given high to low is taken low first, and said so
    /// — it was turned round unsaid.
    func testACheckIsReadyOnlyWhenItsCallWouldRunAndABandRunsLowFirst() async throws {
        let state = AppState()
        let opened = await state.analysisWorkspace.open(try spectrumFile())
        _ = try XCTUnwrap(opened)
        let fit = SpectrumAnalyses.fitLineProfile
        let refused = try await state.checkAnalysis(["analysis": .string(fit.id), "band": .array([.int(6550), .int(6575)]),
                                                     "components": .int(4)])
        XCTAssertEqual(refused.problems, ["components must be from 1 to 3."])
        XCTAssertEqual(refused.availability, "refused", "not ready beside what it refuses")
        let fine = try await state.checkAnalysis(["analysis": .string(fit.id), "band": .array([.int(6550), .int(6575)])])
        XCTAssertEqual(fine.problems, [])
        XCTAssertEqual(fine.availability, "blocked", "nothing refused; signed out here")
        XCTAssertNil(fine.note)
        let turned = try await state.checkAnalysis(["analysis": .string(fit.id), "band": .array([.int(6575), .int(6550)])])
        XCTAssertEqual(turned.band?.lower, 6550)
        XCTAssertEqual(turned.note, "band was given high to low, [6575, 6550]: taken low first, as `call` has it.")
    }

    func testAFilesChecksumIsItsSHA256() async throws {
        let url = try spectrumFile()
        let checksum = await AppState.checksum(of: url)
        XCTAssertEqual(checksum?.hasPrefix("sha256:"), true)
        XCTAssertEqual(checksum?.count, 7 + 64)
        let again = await AppState.checksum(of: url)
        XCTAssertEqual(checksum, again, "the same data, the same checksum: a run is reused")
        let none = await AppState.checksum(of: folder.appendingPathComponent("none.csv"))
        XCTAssertNil(none)
    }

    func testTheRequestCarriesTheFilesChecksumTheBandInTheUnitShownAndTheParameters() async throws {
        let state = AppState()
        let url = try spectrumFile()
        _ = await state.analysisWorkspace.open(url)
        _ = try await AnalysisInspectorTests.openProject(state, removedAfter: self)
        // Signed out here: an engine that is ready, so a request is made.
        state.analyses = Analyses(runner: AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)]),
                                  canfar: state.analyses.canfar, environment: state.analyses.environment)
        state.analysisWorkspace.display.band = 6550...6575
        state.analyses.inspector.set(.int(2), for: try XCTUnwrap(fit.parameter("components")), in: fit.id)

        let request = try await AnalysisInspector.request(fit, state)
        let checksum = await AppState.checksum(of: url)
        XCTAssertEqual(request.analysis, fit.id)
        XCTAssertEqual(request.inputs.map(\.name), ["halpha.csv"])
        XCTAssertEqual(request.inputs.first?.checksum, try XCTUnwrap(checksum))
        let band = try XCTUnwrap(request.band)
        XCTAssertEqual(band.lower, 6550, accuracy: 1e-6)
        XCTAssertEqual(band.upper, 6575, accuracy: 1e-6)
        XCTAssertEqual(band.unit, "Angstrom")
        XCTAssertEqual(request.parameters["components"], .int(2))
    }

    func testListAnalysesSaysEachOneAndWhyItCannotRun() async throws {
        let state = AppState()
        let listing = await state.analysisListing()
        XCTAssertEqual(listing.analyses.map(\.id), AnalysisCatalog.standard.all.map(\.id))
        let entry = try XCTUnwrap(listing.analyses.first { $0.id == fit.id })
        XCTAssertEqual(entry.engine, "canfar")
        XCTAssertEqual(entry.needs, ["numpy", "scipy", "astropy"])
        XCTAssertEqual(entry.band, "required")
        XCTAssertEqual(entry.availability, "blocked")
        XCTAssertEqual(entry.blockedBy, "signedOut")
        XCTAssertTrue(listing.runsKept.hasPrefix("No project is open"))
    }

    func testTheProjectsRunsAreListedAndOneIsReadWhole() async throws {
        let state = AppState()
        let name = try await FixtureProject.open(state, prefix: "Runs", removedAfter: self).name
        let runner = AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)],
                                    cache: ProjectRunLog(projects: state.projectSession.projects), newRunID: { "20261109-120000-0001" })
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

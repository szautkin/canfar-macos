// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// A finished run, back in the form (plan 59 2.1, 2.4): "Change and Run
/// Again", a warning's remedy pressed on the result, and the same from
/// `get_analysis_run` — the run as its tool is called, each remedy as calls —
/// all start from it, and each way gives the same run.
@MainActor
final class AnalysisRunLoadingTests: XCTestCase {
    private var folder: URL!
    private let fit = SpectrumAnalyses.fitLineProfile

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("run-loading-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func opened(_ names: [String] = ["a", "b"]) async throws -> AppState {
        let state = AppState()
        for name in names {
            var text = "wavelength [Angstrom],flux [Jy],err\n"
            for step in 0...40 { text += "\(6540 + step),\(step == 20 ? 3 : 1),0.1\n" }
            let url = folder.appendingPathComponent("\(name).csv")
            if !FileManager.default.fileExists(atPath: url.path) { try Data(text.utf8).write(to: url) }
            _ = await state.analysisWorkspace.openItem(url)
        }
        return state
    }

    /// A finished fit of `source`, as a project keeps it, with a poor-fit warning and its remedy.
    private func run(of source: SpecSource, in state: AppState) throws -> AnalysisRun {
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: source.identity, name: source.url.lastPathComponent,
                                                                      choice: source.chosen, checksum: "sha256:x")],
                                      band: .init(lower: 6550, upper: 6570, unit: "Angstrom"),
                                      parameters: ["components": .int(2), "draws": .int(200)])
        let call = try state.analyses.runner.call(for: request)
        let envelope = AnalysisEnvelope(analysis: fit.id, version: fit.version, warnings: [
            .init(code: "poorFit", text: "The model does not describe this line within its errors (χ²ᵣ 66.7): σ is widened by 8.17.",
                  args: ["chi2r": .double(66.7), "factor": .double(8.17)],
                  remedies: [AnalysisRemedy(code: "moreComponents", text: "Fit 3 components and run again", args: ["components": .int(3)],
                                            set: ["components": .int(3)], run: true)]),
        ])
        return AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: envelope)
    }

    func testARunComesBackInTheFormAsItRan() async throws {
        let state = try await opened()
        let viewer = state.analysisWorkspace
        let a = viewer.sources[0]
        viewer.selectedID = viewer.sources[1].id
        let loaded = AnalysisRunLoading.load(try run(of: a, in: state), into: state)
        XCTAssertEqual(loaded?.missing, [])
        XCTAssertEqual(state.analyses.inspector.chosen, fit.id)
        XCTAssertEqual(viewer.selected?.id, a.id, "its spectrum selected")
        XCTAssertEqual(viewer.display.band.map { [$0.lowerBound.rounded(), $0.upperBound.rounded()] }, [6550, 6570], "its band")
        XCTAssertEqual(state.analyses.inspector.parameters(of: fit.id), ["components": .int(2)], "what differed from the defaults")
    }

    /// Seen live (plan 66, 2026-11-13): a moments run with its rms left empty
    /// said "Set: Channel rms" — the optional parameter's null counted as a
    /// change. Not given is not set.
    func testAnOptionalLeftEmptyIsNotSaidToBeSet() {
        let moments = SpectrumAnalyses.lineMoments
        XCTAssertEqual(AnalysisRunLoading.changed(["clip": .double(0), "rms": .null], of: moments), [:])
        XCTAssertEqual(AnalysisRunLoading.changed(["clip": .double(3), "rms": .double(0.05)], of: moments),
                       ["clip": .double(3), "rms": .double(0.05)])
    }

    func testASourceNoLongerOpenIsSaid() async throws {
        let state = try await opened()
        let a = state.analysisWorkspace.sources[0]
        let made = try run(of: a, in: state)
        state.analysisWorkspace.close(a.id)
        XCTAssertEqual(AnalysisRunLoading.load(made, into: state)?.missing, ["a.csv"])
    }

    func testItsToolCallIsTheFormsRun() async throws {
        let state = try await opened()
        let a = state.analysisWorkspace.sources[0]
        let made = try run(of: a, in: state)
        let call = AnalysisRunLoading.toolCall(made, of: fit, in: state.analysisWorkspace)
        XCTAssertEqual(call.tool, fit.id)
        XCTAssertEqual(call.arguments["source"], .string(a.identity), "by identity: the one key rule takes it")
        let byTool = try state.analysisSetup(fit, call.arguments)
        AnalysisRunLoading.load(made, into: state)
        let byForm = AnalysisInspector.setup(fit, state)
        XCTAssertEqual(byTool.sources.map(\.id), byForm.sources.map(\.id))
        XCTAssertEqual(byTool.parameters, byForm.parameters)
        XCTAssertEqual(byTool.band.flatMap { $0.range(in: .angstroms) }.map { [$0.lowerBound.rounded(), $0.upperBound.rounded()] },
                       byForm.band.flatMap { $0.range(in: .angstroms) }.map { [$0.lowerBound.rounded(), $0.upperBound.rounded()] })
    }

    /// Plan 59 2.2 (U3): a result named its sources by number and did not say
    /// its band or what was set; now it says what it is of.
    func testAResultSaysWhatItIsOfAndNamesEachSourcesValue() async throws {
        let state = try await opened()
        var made = try run(of: state.analysisWorkspace.sources[0], in: state)
        XCTAssertEqual(AnalysisResultOf.band(made.band), "6550–6570 Å")
        XCTAssertEqual(AnalysisResultOf.band(nil), "The whole spectrum")
        XCTAssertEqual(AnalysisResultOf.set(made, fit), "Components 2", "only what differs from its default")
        XCTAssertEqual(AnalysisResultOf.names(made, in: state.analysisWorkspace), ["a.csv · Text table"])

        let velocity = SpectrumAnalyses.radialVelocity
        let request = AnalysisRequest(analysis: velocity.id, inputs: state.analysisWorkspace.sources.map {
            AnalysisInput(identity: $0.identity, name: $0.url.lastPathComponent, choice: $0.chosen, checksum: "sha256:x",
                          facts: $0.url.lastPathComponent == "b.csv" ? SourceFacts(medium: .air) : nil)
        })
        made = AnalysisRun(call: try state.analyses.runner.call(for: request), cacheKey: nil, startedAt: Date(), finishedAt: Date(),
                           envelope: AnalysisEnvelope(analysis: velocity.id, version: velocity.version,
                                                      values: ["rv_2": .init(value: 2.93655, sigma: 0.122352, unit: "km / s")]))
        let names = AnalysisResultOf.names(made, in: state.analysisWorkspace)
        XCTAssertEqual(AnalysisResultView.rows(made, velocity, names: names).first?.label, "Velocity · b.csv · Text table")
        XCTAssertEqual(AnalysisResultView.rows(made, velocity, names: names).first?.said, "2.94 ± 0.12")
        XCTAssertEqual(AnalysisResultOf.said(made, names: names), "b.csv · Text table: In air")
    }

    /// Plan 59 2.9 (U9): the runs list showed a name and a time only.
    func testARunsRowTellsItsSourceAndOneValueAndOneKeptBeforeStillReads() async throws {
        let state = try await opened()
        let a = state.analysisWorkspace.sources[0]
        var made = try run(of: a, in: state)
        made = AnalysisRun(call: try state.analyses.runner.call(for: AnalysisRequest(
            analysis: fit.id, inputs: made.inputs, band: made.band, parameters: made.parameters)),
                           cacheKey: nil, startedAt: Date(), finishedAt: Date(),
                           envelope: AnalysisEnvelope(analysis: fit.id, version: fit.version,
                                                      values: ["centre_1": .init(value: 6563.0213, sigma: 0.0301, unit: "Angstrom")]))
        let entry = SpecProject.Run(made)
        XCTAssertEqual(entry.telling?.key, "centre_1")
        XCTAssertEqual(AnalysisRunsSection.told(entry, in: state.analysisWorkspace), "a.csv · Text table — Centre 6563.021 ± 0.030 Å")

        let before = #"{"id": "r0", "analysis": "spec_fit_line_profile", "version": "1.0.0", "engine": "canfar", "finishedAt": "2026-11-11T10:00:00Z", "sources": ["/x/gone.fits"]}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let old = try decoder.decode(SpecProject.Run.self, from: Data(before.utf8))
        XCTAssertNil(old.telling)
        XCTAssertEqual(AnalysisRunsSection.told(old, in: state.analysisWorkspace), "gone.fits", "by its sources alone")
    }

    /// Plan 59 2.6 (U7): a failed run was in no list, and its line went with
    /// the next thing pressed. It is kept, marked, with its request, which
    /// loads into the form; the Inspector keeps it under Run, with its Details.
    func testAFailedRunIsKeptInSightAndItsRequestLoadsIntoTheForm() async throws {
        let state = try await opened()
        let a = state.analysisWorkspace.sources[0]
        let failing = FixtureEngine(kind: .canfar, answer: { _ in
            throw AnalysisFailure.failed(code: "recipeFailed", text: "The analysis stopped: ValueError.", details: "Traceback: bad unit")
        })
        let analyses = Analyses(runner: AnalysisRunner(catalog: .standard, engines: [failing]), canfar: state.analyses.canfar,
                                environment: state.analyses.environment)
        var kept: [SpecProject.Run] = []
        analyses.keepFailed = { kept.append($0) }
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: a.identity, name: "a.csv", choice: a.chosen)],
                                      band: .init(lower: 6550, upper: 6570, unit: "Angstrom"), parameters: ["components": .int(2)])
        let model = analyses.inspector
        model.chosen = fit.id
        model.start { try await analyses.run(request, rerun: true) }
        for _ in 0..<100 where model.lastFailure == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.lastFailure?.problem.message, "The analysis stopped: ValueError.")
        XCTAssertEqual(model.lastFailure?.details, "Traceback: bad unit", "its Details")
        model.chosen = SpectrumAnalyses.normalizeContinuum.id
        XCTAssertEqual(model.lastFailure?.analysis, fit.id, "kept for its own analysis, not shown under another's Run")

        let entry = try XCTUnwrap(kept.first)
        XCTAssertEqual(entry.failure, .init(code: "recipeFailed", text: "The analysis stopped: ValueError."))
        XCTAssertTrue(AnalysisRunsSection.told(entry, in: state.analysisWorkspace).contains("failed: The analysis stopped: ValueError."))
        XCTAssertEqual(state.failedCall(entry)?.arguments["components"], .int(2), "the tool's call asks it again")
        state.analysisWorkspace.selectedID = state.analysisWorkspace.sources[1].id
        XCTAssertEqual(AnalysisRunLoading.load(entry, into: state)?.missing, [])
        XCTAssertEqual(state.analysisWorkspace.selected?.id, a.id)
        XCTAssertEqual(state.analyses.inspector.parameters(of: fit.id), ["components": .int(2)])

        let blocked = FixtureEngine(kind: .canfar, availability: .blocked(.signedOut))
        let never = Analyses(runner: AnalysisRunner(catalog: .standard, engines: [blocked]), canfar: state.analyses.canfar,
                             environment: state.analyses.environment)
        never.keepFailed = { kept.append($0) }
        _ = try? await never.run(request, rerun: true)
        XCTAssertEqual(kept.count, 1, "one never sent is no run")
    }

    /// Plan 59 2.7 (U4, A8): a fit was drawn in the side pane only. Its model
    /// and band land on the data in whatever units are shown, and only over
    /// the source it is of.
    func testTheResultsModelLandsOnTheDataInTheUnitsShown() async throws {
        let state = try await opened()
        let viewer = state.analysisWorkspace
        let a = viewer.sources[0]
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: a.identity, name: "a.csv", choice: a.chosen)],
                                      band: .init(lower: 6550, upper: 6570, unit: "Angstrom"))
        let made = AnalysisRun(call: try state.analyses.runner.call(for: request), cacheKey: nil, startedAt: Date(), finishedAt: Date(),
                               envelope: AnalysisEnvelope(analysis: fit.id, version: fit.version,
                                                          values: ["centre_1": .init(value: 6560, sigma: 0.1, unit: "Angstrom"),
                                                                   "amplitude_1": .init(value: 2, sigma: 0.1, unit: "Jy")],
                                                          series: ["model": .init(x: [6550, 6560, 6570], y: [1, 3, 1])]))
        let overlay = try XCTUnwrap(SpecPlotOverlay.make(made, fit, on: a, spectral: .nanometres, flux: .milliJansky))
        for (x, expected) in zip(overlay.x, [655.0, 656.0, 657.0]) { XCTAssertEqual(x, expected, accuracy: 1e-9) }
        for (y, expected) in zip(overlay.y, [1000.0, 3000.0, 1000.0]) { XCTAssertEqual(y, expected, accuracy: 1e-6) }
        XCTAssertEqual(overlay.band.map { [$0.lowerBound.rounded(), $0.upperBound.rounded()] }, [655, 657])
        XCTAssertEqual(overlay.label, "Fit line profile: Model")
        XCTAssertNil(SpecPlotOverlay.make(made, fit, on: viewer.sources[1], spectral: .angstroms, flux: .jansky),
                     "not over another source")

        state.analyses.inspector.show(made)
        viewer.selectedID = a.id
        state.remoteAnalysis.detailPane = .analyses
        XCTAssertNotNil(state.resultOverlay, "on show, its source selected, the Analyses pane showing")
        viewer.selectedID = viewer.sources[1].id
        XCTAssertNil(state.resultOverlay)
    }

    /// Plan 61 T2: with the Spectrum pane chosen, the plot and get_spec_image
    /// still said "Radial velocity, its band tinted". A result is drawn while
    /// the Analyses pane shows, in any part — the form, the result, the runs
    /// — and not while the Source pane does; its key only while some of it
    /// is in view; and a figure names it, its sources and its run.
    func testAResultIsOnThePlotOnlyWhileTheAnalysesPaneShows() async throws {
        let state = try await opened()
        let viewer = state.analysisWorkspace
        let a = viewer.sources[0]
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: a.identity, name: "a.csv", choice: a.chosen)],
                                      band: .init(lower: 6550, upper: 6570, unit: "Angstrom"))
        let made = AnalysisRun(call: try state.analyses.runner.call(for: request), cacheKey: nil, startedAt: Date(), finishedAt: Date(),
                               envelope: AnalysisEnvelope(analysis: fit.id, version: fit.version,
                                                          values: ["centre_1": .init(value: 6560, sigma: 0.1, unit: "Angstrom")],
                                                          series: ["model": .init(x: [6550, 6560, 6570], y: [1, 3, 1])]))
        state.analyses.inspector.show(made)
        viewer.selectedID = a.id

        state.remoteAnalysis.detailPane = .spectrum
        XCTAssertNil(state.resultOverlay, "the Source pane is looking at the source, not the result")
        state.remoteAnalysis.detailPane = .analyses
        for part in AnalysisInspectorModel.Part.allCases {
            state.analyses.inspector.part = part
            XCTAssertNotNil(state.resultOverlay, "drawn in the \(part.rawValue) part too")
        }

        let overlay = try XCTUnwrap(state.resultOverlay)
        let band = try XCTUnwrap(overlay.band)
        XCTAssertTrue(overlay.isInView(band.lowerBound - 1...band.upperBound + 1))
        XCTAssertTrue(overlay.isInView(band.upperBound - 0.01...band.upperBound + 50), "a part of it is enough")
        XCTAssertFalse(overlay.isInView(band.upperBound + 10...band.upperBound + 30), "its key says nothing of what is out of sight")
        XCTAssertTrue(overlay.isInView(nil), "the whole spectrum shown")
        let seriesOnly = SpecPlotOverlay(label: "x", x: [10, 11], y: [1, 1], band: nil, said: "")
        XCTAssertTrue(seriesOnly.isInView(10.5...20))
        XCTAssertFalse(seriesOnly.isInView(12...20))

        XCTAssertTrue(overlay.said.contains(Analyses.said(fit.title)), overlay.said)
        XCTAssertTrue(overlay.said.contains("a.csv"), "its sources by name: \(overlay.said)")
        XCTAssertTrue(overlay.said.contains(made.id), "its run: \(overlay.said)")
    }

    /// Pressed on the result, or called from get_analysis_run: the same run.
    func testAWarningsRemedyPressedOrCalledGivesTheSameRun() async throws {
        let pressed = try await opened(), called = try await opened()
        let made = try run(of: pressed.analysisWorkspace.sources[0], in: pressed)
        let remedy = try XCTUnwrap(made.envelope.warnings.first?.remedies?.first)

        AnalysisRunLoading.load(made, into: pressed)
        XCTAssertTrue(AnalysisRemedies.apply(remedy, to: fit, in: pressed), "it runs again at once")
        let byButton = AnalysisInspector.setup(fit, pressed)

        let answer = AnalysisTools.Run(made, withSeries: false, record: nil,
                                       call: AnalysisRunLoading.toolCall(made, of: fit, in: called.analysisWorkspace),
                                       remedies: { AnalysisRemedies.calls($0, for: AnalysisRunLoading.setup(made, of: self.fit, in: called.analysisWorkspace),
                                                                          in: called.analysisWorkspace) })
        let calls = try XCTUnwrap(answer.warnings.first?.remedies.first?.calls)
        XCTAssertEqual(answer.warnings.first?.remedies.first?.text, "Fit 3 components and run again")
        let byTool = try called.analysisSetup(fit, try XCTUnwrap(calls.last).arguments)

        XCTAssertEqual(byTool.sources.map(\.identity), byButton.sources.map(\.identity))
        XCTAssertEqual(byTool.parameters, byButton.parameters)
        XCTAssertEqual(byButton.parameters["components"], .int(3))
    }
}

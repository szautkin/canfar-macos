// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// Spec Viewer's Inspector (plan 55 2.6): the form takes values as each
/// parameter is typed and says what is wrong where it is; Run waits for
/// what it lacks, saying what; a run's outcome becomes the result shown,
/// and Cancel stops waiting.
@MainActor
final class AnalysisInspectorTests: XCTestCase {
    private let fit = SpectrumAnalyses.fitLineProfile

    func testTheFormIsEachParametersDefaultUntilSetAndSaysWhatIsWrongWhereItIs() throws {
        let model = AnalysisInspectorModel()
        let components = try XCTUnwrap(fit.parameter("components"))
        XCTAssertEqual(model.value(of: components, in: fit.id), .int(1))
        model.set(.int(2), for: components, in: fit.id)
        XCTAssertEqual(model.value(of: components, in: fit.id), .int(2))
        XCTAssertEqual(model.parameters(of: fit.id), ["components": .int(2)], "only what the person set goes")
        XCTAssertEqual(model.problems(of: fit), [:])

        let centres = try XCTUnwrap(fit.parameter("centres"))
        model.set(AnalysisParameterField.numbers("6563, 6583 6548 7000"), for: centres, in: fit.id)
        XCTAssertEqual(model.problems(of: fit)["centres"], .tooMany(max: 3))
        model.set(AnalysisParameterField.numbers("Ha"), for: centres, in: fit.id)
        XCTAssertEqual(model.problems(of: fit)["centres"], .notA("a list of numbers"))
        XCTAssertEqual(AnalysisParameterField.said(.outOfRange(lower: 1, upper: 3)), "From 1 to 3.")
    }

    func testABandSelectedSuggestsTheStartingCentresUntilThePersonTypesTheirs() async throws {
        let state = AppState()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("centres-\(UUID().uuidString).csv")
        var text = "wavelength [Angstrom],flux\n"
        for step in 0...200 {
            let x = 6540 + Double(step) * 0.25
            text += "\(x),\(1 + 2 * exp(-pow((x - 6558) / 1.2, 2) / 2) + exp(-pow((x - 6570) / 1.5, 2) / 2))\n"
        }
        try Data(text.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = await state.specViewer.open(url)
        let viewer = state.specViewer
        let model = AnalysisInspectorModel()
        let centres = try XCTUnwrap(fit.parameter("centres"))
        let components = try XCTUnwrap(fit.parameter("components"))

        AnalysisInspector.suggest(fit, viewer, model)
        XCTAssertNil(model.parameters(of: fit.id)["centres"], "no band, nothing to suggest")

        viewer.display.band = 6545...6585
        AnalysisInspector.suggest(fit, viewer, model)
        XCTAssertEqual(model.value(of: centres, in: fit.id), .array([.double(6558)]))
        XCTAssertTrue(model.isSuggested(centres, in: fit.id))

        model.set(.int(2), for: components, in: fit.id)
        AnalysisInspector.suggest(fit, viewer, model)
        XCTAssertEqual(model.value(of: centres, in: fit.id), .array([.double(6558), .double(6570)]), "as many as the components")

        model.set(.array([.double(6560)]), for: centres, in: fit.id)
        viewer.display.band = 6550...6580
        AnalysisInspector.suggest(fit, viewer, model)
        XCTAssertEqual(model.value(of: centres, in: fit.id), .array([.double(6560)]), "the person's own stay")
        XCTAssertFalse(model.isSuggested(centres, in: fit.id))
    }

    func testTypedNumbersAreNumbersAndAnythingElseIsSaidToBeWrong() {
        XCTAssertEqual(AnalysisParameterField.number(" 6563,5 "), .double(6563.5))
        XCTAssertEqual(AnalysisParameterField.number("x"), .string("x"))
        XCTAssertNil(AnalysisParameterField.number("  "), "nothing typed: the default")
        XCTAssertEqual(AnalysisParameterField.numbers("6563; 6583"), .array([.double(6563), .double(6583)]))
        XCTAssertNil(AnalysisParameterField.numbers(""))
        XCTAssertEqual(AnalysisParameterField.text(.array([.double(6563), .int(2)])), "6563, 2")
    }

    func testRunWaitsForASpectrumAndABandSayingWhichItLacks() async throws {
        let state = AppState()
        XCTAssertEqual(AnalysisInspector.missing(fit, state.specViewer, state.analyses.inspector, [:]), "Open a spectrum to run it on.")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("inspector-\(UUID().uuidString).csv")
        try Data("wavelength [Angstrom],flux\n6500,1\n6600,2\n6700,1\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = await state.specViewer.open(url)
        XCTAssertEqual(AnalysisInspector.missing(fit, state.specViewer, state.analyses.inspector, [:]),
                       "Select the band to work in: drag with Select Band, or ⌘-drag.")
        state.specViewer.display.band = 6550...6650
        XCTAssertEqual(AnalysisInspector.missing(fit, state.specViewer, state.analyses.inspector, ["draws": .missing]),
                       "Some values are not ones it takes: see above.")
        XCTAssertNil(AnalysisInspector.missing(fit, state.specViewer, state.analyses.inspector, [:]))
    }

    /// Pressed, Run runs: it showed an earlier result instead, and looked as
    /// if nothing had happened (the person, 2026-11-10).
    func testPressingRunAlwaysRuns() {
        let state = AppState()
        XCTAssertEqual(AnalysisInspector.runArguments(fit, state)["rerun"], .bool(true))
        XCTAssertEqual(AnalysisInspector.runArguments(SpectrumAnalyses.stackEpochs, state)["rerun"], .bool(true), "several spectra too")
    }

    func testARunsOutcomeIsTheResultShownAndCancelStopsWaiting() async throws {
        let model = AnalysisInspectorModel()
        let runner = AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)], newRunID: { "r1" })
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "x", name: "x")],
                                      band: .init(lower: 6550, upper: 6575, unit: "Angstrom"))
        model.start { Analyses.Ran(outcome: try await runner.run(request)) }
        XCTAssertTrue(model.running.isWorking)
        for _ in 0..<100 where model.shown == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.shown?.id, "r1")

        let slow = FixtureEngine(kind: .canfar, answer: { call in
            try await Task.sleep(for: .seconds(30))
            return FixtureEngine.holding(call)
        })
        let waiting = AnalysisRunner(catalog: .standard, engines: [slow], newRunID: { "r2" })
        model.start { Analyses.Ran(outcome: try await waiting.run(request)) }
        model.cancel()
        XCTAssertEqual(model.running.problem?.kind, .cancelled)
        XCTAssertEqual(model.shown?.id, "r1", "a run stopped waiting for shows nothing new")
    }

    /// A run started by a tool showed nothing in the panel (the person,
    /// 2026-11-10): it is chosen, said to be an assistant's while it goes,
    /// and its result is the one shown, marked as theirs.
    func testAnAssistantsRunIsShownAndSaidToBeTheirs() async throws {
        let model = AnalysisInspectorModel()
        let gate = AsyncStream<Void>.makeStream()
        let engine = FixtureEngine(kind: .canfar, answer: { call in
            for await _ in gate.stream { break }
            return FixtureEngine.holding(call)
        })
        let runner = AnalysisRunner(catalog: .standard, engines: [engine], newRunID: { "a1" })
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "x", name: "x")],
                                      band: .init(lower: 6550, upper: 6575, unit: "Angstrom"))
        let answer = Task { try await model.run(forAssistant: fit.id) { Analyses.Ran(outcome: try await runner.run(request)) } }
        for _ in 0..<100 where model.assistantRunning == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.assistantRunning, fit.id)
        XCTAssertEqual(model.chosen, fit.id, "its form is the one in sight")
        gate.continuation.yield()
        let ran = try await answer.value
        XCTAssertEqual(ran.outcome.run.id, "a1", "the tool has its answer")
        XCTAssertNil(model.assistantRunning)
        XCTAssertEqual(model.shown?.id, "a1")
        XCTAssertTrue(model.shownByAssistant)

        model.start { Analyses.Ran(outcome: try await AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)],
                                                                     newRunID: { "p1" }).run(request)) }
        XCTAssertNil(model.assistantRunning, "the person's own run is not said to be an assistant's")
        for _ in 0..<100 where model.shown?.id != "p1" { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.shownByAssistant)
    }

    /// The person's run stays on show: an assistant's goes on beside it.
    func testAnAssistantsRunNeverTakesThePanelFromThePersons() async throws {
        let model = AnalysisInspectorModel()
        let slow = FixtureEngine(kind: .canfar, answer: { call in
            try await Task.sleep(for: .seconds(30))
            return FixtureEngine.holding(call)
        })
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "x", name: "x")],
                                      band: .init(lower: 6550, upper: 6575, unit: "Angstrom"))
        let theirs = AnalysisRunner(catalog: .standard, engines: [slow], newRunID: { "p2" })
        model.start { Analyses.Ran(outcome: try await theirs.run(request)) }
        let quick = AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)], newRunID: { "a2" })
        let ran = try await model.run(forAssistant: fit.id) { Analyses.Ran(outcome: try await quick.run(request)) }
        XCTAssertEqual(ran.outcome.run.id, "a2")
        XCTAssertNil(model.assistantRunning)
        XCTAssertTrue(model.running.isWorking, "the person's is still the one going")
        XCTAssertNil(model.shown, "and nothing replaced it")
        model.cancel()
    }

    /// The panel's Cancel stops an assistant's run too, and the tool hears.
    func testCancelStopsAnAssistantsRun() async throws {
        let model = AnalysisInspectorModel()
        let slow = FixtureEngine(kind: .canfar, answer: { call in
            try await Task.sleep(for: .seconds(30))
            return FixtureEngine.holding(call)
        })
        let runner = AnalysisRunner(catalog: .standard, engines: [slow], newRunID: { "a3" })
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "x", name: "x")],
                                      band: .init(lower: 6550, upper: 6575, unit: "Angstrom"))
        let answer = Task { try await model.run(forAssistant: fit.id) { Analyses.Ran(outcome: try await runner.run(request)) } }
        for _ in 0..<100 where model.assistantRunning == nil { try await Task.sleep(for: .milliseconds(10)) }
        model.cancel()
        XCTAssertNil(model.assistantRunning)
        XCTAssertEqual(model.running.problem?.kind, .cancelled)
        do { _ = try await answer.value; XCTFail("the tool must not be told it ran") } catch {}
    }

    /// A redshift says only the digits its σ holds.
    func testARedshiftIsSaidToTheDigitsItsSigmaHolds() {
        let redshift = AnalysisDescriptor.OutputKind.value(.redshift)
        XCTAssertEqual(AnalysisResultView.said(.init(value: -6.09125e-05, sigma: 0.000836302, unit: nil), as: redshift), "-0.00006 ± 0.00084")
        XCTAssertEqual(AnalysisResultView.said(.init(value: 0.36921, sigma: 0.012, unit: nil), as: redshift), "0.369 ± 0.012")
        XCTAssertEqual(AnalysisResultView.said(.init(value: 6.38672e-05, sigma: nil, unit: nil), as: redshift), "0.00006")
        XCTAssertEqual(AnalysisResultView.said(.init(value: 2.93655, sigma: 0.122352, unit: "km / s"), as: .value(.velocity)),
                       "2.93655 ± 0.122352", "other values as they were")
    }

    /// The template's line stops where bands were left out.
    func testALineBreaksAtAGapAndOnlyThere() {
        XCTAssertEqual(AnalysisFitChart.pieces([1, 2, 3, 4, 50, 51, 52]), [0, 0, 0, 0, 1, 1, 1])
        XCTAssertEqual(AnalysisFitChart.pieces([1, 2, 3, 4]), [0, 0, 0, 0])
        XCTAssertEqual(AnalysisFitChart.pieces([5]), [0])
        XCTAssertEqual(AnalysisFitChart.pieces([]), [])
    }

    func testAFailureIsSaidAsItsSentenceNeverItsCode() {
        XCTAssertEqual(AnalysisInspectorModel.problem(AnalysisFailure.blocked(.signedOut)).kind, .signInRequired)
        XCTAssertEqual(AnalysisInspectorModel.problem(AnalysisFailure.invalidInput(input: "band", why: "The band holds 3 points.")).message,
                       "The band holds 3 points.")
        XCTAssertEqual(AnalysisInspectorModel.problem(ToolFailureReason.invalidArgument("band is [from, to].")).message,
                       "band is [from, to].")
        XCTAssertEqual(AnalysisInspectorModel.problem(AnalysisFailure.failed(code: "fitDiverged", text: "The fit did not converge.", details: nil)).retry, true)
    }
}

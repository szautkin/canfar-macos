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

    /// Plan 68 T1: a run with no band carries the unit its windows are in, and
    /// only when it has some; with a band, the band's unit says it.
    func testARunWithoutABandCarriesTheUnitOfItsWindowsOnlyWhenItHasSome() {
        let baseline = SpectrumAnalyses.baseline
        let windows: [String: JSONValue] = ["exclude": .array([.array([.double(654.5), .double(656)])])]
        func setup(_ parameters: [String: JSONValue], band: AnalysisBand? = nil) -> AnalysisSetup {
            AnalysisSetup(descriptor: baseline, sources: [], band: band, parameters: parameters, parametersUnit: "nm")
        }
        XCTAssertEqual(setup(windows).spectralParametersUnit, "nm")
        XCTAssertNil(setup(windows, band: AnalysisBand(lower: 650, upper: 660, unit: "nm")).spectralParametersUnit, "the band says it")
        XCTAssertNil(setup(["exclude": .array([])]).spectralParametersUnit, "no window: nothing to say the unit of")
        XCTAssertNil(setup(["order": .int(2)]).spectralParametersUnit)
    }

    func testTypedNumbersAreNumbersAndAnythingElseIsSaidToBeWrong() {
        XCTAssertEqual(AnalysisParameterField.number(" 6563,5 "), .double(6563.5))
        XCTAssertEqual(AnalysisParameterField.number("x"), .string("x"))
        XCTAssertNil(AnalysisParameterField.number("  "), "nothing typed: the default")
        XCTAssertEqual(AnalysisParameterField.numbers("6563; 6583"), .array([.double(6563), .double(6583)]))
        XCTAssertNil(AnalysisParameterField.numbers(""))
        XCTAssertEqual(AnalysisParameterField.text(.array([.double(6563), .int(2)])), "6563, 2")
    }

    /// Plan 66 P2: ranges typed as the person writes them — "6555–6570, 6580–6590", a
    /// hyphen too, a velocity's minus kept — and shown back so; anything else said to be wrong.
    func testTypedRangesAreRangesAndShownAsTyped() {
        XCTAssertEqual(AnalysisParameterField.ranges("6555–6570, 6580-6590"),
                       .array([.array([.double(6555), .double(6570)]), .array([.double(6580), .double(6590)])]))
        XCTAssertEqual(AnalysisParameterField.ranges("-12 – -4; 20 to 30.5"),
                       .array([.array([.double(-12), .double(-4)]), .array([.double(20), .double(30.5)])]))
        XCTAssertEqual(AnalysisParameterField.ranges("-12--4"), .array([.array([.double(-12), .double(-4)])]))
        XCTAssertNil(AnalysisParameterField.ranges("  "), "nothing typed: none")
        XCTAssertEqual(AnalysisParameterField.ranges("6555"), .string("6555"), "one end is no range")
        XCTAssertEqual(AnalysisParameterField.text(.array([.array([.double(-12), .double(-4)]), .array([.double(20), .double(30.5)])])),
                       "-12 – -4, 20 – 30.5")
    }

    func testRunWaitsForASpectrumAndABandSayingWhichItLacks() async throws {
        let state = AppState()
        XCTAssertEqual(AnalysisInspector.missing(fit, state.specViewer, state.analyses.inspector, [:], projects: state.projectSession.projects), "Open a spectrum to run it on.")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("inspector-\(UUID().uuidString).csv")
        try Data("wavelength [Angstrom],flux\n6500,1\n6600,2\n6700,1\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = await state.specViewer.open(url)
        // Plan 67 D3: a run is kept in a project, and Run waits for one.
        XCTAssertEqual(AnalysisInspector.missing(fit, state.specViewer, state.analyses.inspector, [:], projects: state.projectSession.projects),
                       "Create or open a project to keep this run in.")
        _ = try await Self.openProject(state, removedAfter: self)
        XCTAssertEqual(AnalysisInspector.missing(fit, state.specViewer, state.analyses.inspector, [:], projects: state.projectSession.projects),
                       "Select the band to work in: drag with Select Band, or ⌘-drag.")
        state.specViewer.display.band = 6550...6650
        XCTAssertEqual(AnalysisInspector.missing(fit, state.specViewer, state.analyses.inspector, ["draws": .missing], projects: state.projectSession.projects),
                       "Some values are not ones it takes: see above.")
        XCTAssertNil(AnalysisInspector.missing(fit, state.specViewer, state.analyses.inspector, [:], projects: state.projectSession.projects))
    }

    /// Plan 59 2.8 (U5, A9): a band left selected silently narrowed the next
    /// analysis that may take one. It runs on the whole spectrum until the
    /// band row says "This band"; the band left selected is said before Run.
    func testABandLeftSelectedNarrowsNothingUntilChosenAndIsSaid() async throws {
        let state = AppState()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("whole-\(UUID().uuidString).csv")
        try Data("wavelength [Angstrom],flux,err\n6500,1,0.1\n6600,2,0.1\n6700,1,0.1\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = await state.analysisWorkspace.open(url)
        state.analysisWorkspace.display.band = 6550...6650
        let normalize = SpectrumAnalyses.normalizeContinuum
        let model = state.analyses.inspector

        let byDefault = AnalysisInspector.setup(normalize, state)
        XCTAssertNil(byDefault.band, "the whole spectrum")
        XCTAssertEqual(model.cautions(of: byDefault).map(\.code), ["bandLeftSelected"])
        let remedy = try XCTUnwrap(model.cautions(of: byDefault).first?.remedies.first)
        XCTAssertEqual(remedy.code, "useSelectedBand")
        let byTool = try state.analysisSetup(normalize, [:])
        XCTAssertNil(byTool.band, "a tool without `band`, alike")

        AnalysisRemedies.apply(remedy, to: normalize, in: state)
        XCTAssertTrue(model.usesBand(normalize))
        XCTAssertEqual(AnalysisInspector.setup(normalize, state).band?.lower ?? 0, 6550, accuracy: 1e-6)
        XCTAssertEqual(model.cautions(of: AnalysisInspector.setup(normalize, state)), [], "chosen: nothing left to say")
        XCTAssertNotNil(AnalysisInspector.setup(fit, state).band, "an analysis that needs a band takes the one selected")
    }

    /// Pressed, Run runs: it showed an earlier result instead, and looked as
    /// if nothing had happened (the person, 2026-11-10). Its request is the
    /// typed core's, never a tool's arguments (plan 59 Q2).
    func testPressingRunAlwaysRuns() async throws {
        let state = AppState()
        let url = try temporaryFolder("run-again").appendingPathComponent("a.csv")
        try Data("wavelength [Angstrom],flux,err\n6500,1,0.1\n6600,2,0.1\n6700,1,0.1\n".utf8).write(to: url)
        _ = await state.analysisWorkspace.open(url)
        _ = try await Self.openProject(state, removedAfter: self)
        let asked = Locked(0)
        let engine = FixtureEngine(kind: .canfar, answer: { call in
            asked.increment()
            return FixtureEngine.holding(call)
        })
        let ids = Locked(0)
        // Runs are kept, so that one asked for again could be answered from what is kept.
        let runner = AnalysisRunner(catalog: .standard, engines: [engine],
                                    cache: ProjectRunLog(projects: state.projectSession.projects),
                                    newRunID: { "20261110-120000-000\(ids.increment())" })
        state.analyses = Analyses(runner: runner, canfar: state.analyses.canfar, environment: state.analyses.environment)
        let model = state.analyses.inspector
        let normalize = SpectrumAnalyses.normalizeContinuum

        AnalysisInspector.run(normalize, in: state)
        try await eventually("the first run: \(String(describing: model.running.problem?.message))") { model.shown != nil }
        let first = model.shown?.id
        AnalysisInspector.run(normalize, in: state)
        try await eventually("the second run: \(String(describing: model.running.problem?.message))") {
            !model.running.isWorking
        }
        XCTAssertEqual(asked.value, 2, "the engine is asked at each press")
        XCTAssertNotEqual(model.shown?.id, first, "and the new run is shown")
    }

    func testARunsOutcomeIsTheResultShownAndCancelStopsWaiting() async throws {
        let model = AnalysisInspectorModel()
        let runner = AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)], newRunID: { "r1" })
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "x", name: "x")],
                                      band: .init(lower: 6550, upper: 6575, unit: "Angstrom"))
        model.start { Analyses.Ran(outcome: try await runner.run(request)) }
        XCTAssertTrue(model.running.isWorking)
        try await eventually("the outcome to be shown") { model.shown != nil }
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

    /// Plan 59 2.5 (U7): a run said one line for up to two minutes. Each step
    /// the engine says is shown, once, in order, with the time passed, and is
    /// the stage of its task on the activity bar.
    func testARunUnderWaySaysEachStepOnceAndInOrder() async throws {
        let model = AnalysisInspectorModel()
        let tasks = TaskRegistry()
        model.tasks = tasks
        model.chosen = fit.id
        let gate = AsyncStream<Void>.makeStream()
        // However the test ends, the engine is let go.
        defer { gate.continuation.finish(); model.cancel() }
        let engine = FixtureEngine(kind: .canfar, answer: { call in
            for step in [AnalysisStep.deploying, .sending, .sending, .starting, .running] { await AnalysisProgress.say(step) }
            for await _ in gate.stream { break }
            await AnalysisProgress.say(.reading)
            return FixtureEngine.holding(call)
        })
        let runner = AnalysisRunner(catalog: .standard, engines: [engine], newRunID: { "s1" })
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "x", name: "x")],
                                      band: .init(lower: 6550, upper: 6575, unit: "Angstrom"))
        model.start { Analyses.Ran(outcome: try await runner.run(request)) }
        try await eventually("the step to be running: \(model.steps)") { model.step == .running }
        XCTAssertEqual(model.steps, [.deploying, .sending, .starting, .running], "once each, in order")
        XCTAssertNotNil(model.runSince)
        let task = try XCTUnwrap(tasks.tasks.last)
        XCTAssertEqual(task.label, "Fit line profile")
        XCTAssertEqual(task.stage, AnalysisInspectorModel.said(.running))
        gate.continuation.yield()
        try await eventually("the run to be shown") { model.shown != nil }
        XCTAssertEqual(model.steps.last, .reading)
        XCTAssertNil(model.step, "done: no step")
        XCTAssertTrue(tasks.tasks.last?.isFinished == true)
        XCTAssertEqual(AnalysisInspector.elapsed(Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: 65)), "1:05")
    }

    /// QA 2026-11-17, item 1: a recipe that refused its input showed
    /// "1 failed" on the activity bar and answered the assistant as a crash.
    /// Its task ends refused, with the sentence, and is no failure; the
    /// assistant's answer names the input.
    func testARecipesRefusalEndsItsTaskRefusedAndAnswersTheInput() async throws {
        let why = "None of the windows (300–310) holds any of the spectrum's channels."
        XCTAssertEqual(AnalysisTools.applyError(.invalidInput(input: "exclude", why: why)), .refused(argument: "exclude", why: why))
        XCTAssertEqual(AnalysisTools.applyError(.failed(code: "recipeFailed", text: "It stopped.", details: nil)),
                       .backendError("It stopped."), "a failure stays a failure")

        let model = AnalysisInspectorModel()
        let tasks = TaskRegistry()
        model.tasks = tasks
        model.chosen = fit.id
        let engine = FixtureEngine(kind: .canfar, answer: { _ in throw AnalysisFailure.invalidInput(input: "exclude", why: why) })
        let runner = AnalysisRunner(catalog: .standard, engines: [engine], newRunID: { "r1" })
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "x", name: "x")],
                                      band: .init(lower: 6550, upper: 6575, unit: "Angstrom"))
        model.start { Analyses.Ran(outcome: try await runner.run(request)) }
        try await eventually("the task to end") { tasks.tasks.last?.isFinished == true }
        let task = try XCTUnwrap(tasks.tasks.last)
        XCTAssertEqual(task.progress, .refused)
        XCTAssertEqual(task.message, why)
        XCTAssertNil(ActivitySummary.failures(tasks.tasks), "the bar says no failure")
    }

    /// A run started by a tool showed nothing in the panel (the person,
    /// 2026-11-10): it is chosen, said to be an assistant's while it goes,
    /// and its result is the one shown, marked as theirs.
    func testAnAssistantsRunIsShownAndSaidToBeTheirs() async throws {
        let model = AnalysisInspectorModel()
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish(); model.cancel() }
        let engine = FixtureEngine(kind: .canfar, answer: { call in
            for await _ in gate.stream { break }
            return FixtureEngine.holding(call)
        })
        let runner = AnalysisRunner(catalog: .standard, engines: [engine], newRunID: { "a1" })
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "x", name: "x")],
                                      band: .init(lower: 6550, upper: 6575, unit: "Angstrom"))
        let answer = Task { try await model.run(forAssistant: fit.id) { Analyses.Ran(outcome: try await runner.run(request)) } }
        try await eventually("the assistant's run to be under way") { model.assistantRunning != nil }
        XCTAssertEqual(model.assistantRunning, fit.id)
        // Plan 59 A10 (U11): the person's chosen analysis and form stay theirs.
        XCTAssertNil(model.chosen, "an assistant's run leaves the person's choice alone")
        gate.continuation.yield()
        let ran = try await answer.value
        XCTAssertEqual(ran.outcome.run.id, "a1", "the tool has its answer")
        XCTAssertNil(model.assistantRunning)
        XCTAssertEqual(model.shown?.id, "a1")
        XCTAssertTrue(model.shownByAssistant)

        model.start { Analyses.Ran(outcome: try await AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)],
                                                                     newRunID: { "p1" }).run(request)) }
        XCTAssertNil(model.assistantRunning, "the person's own run is not said to be an assistant's")
        try await eventually("the person's run to be shown") { model.shown?.id == "p1" }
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
        try await eventually("the assistant's run to be under way") { model.assistantRunning != nil }
        model.cancel()
        XCTAssertNil(model.assistantRunning)
        XCTAssertEqual(model.running.problem?.kind, .cancelled)
        do {
            _ = try await answer.value
            XCTFail("the tool must not be told it ran")
        } catch {
            XCTAssertEqual(AnalysisInspectorModel.problem(error).kind, .cancelled, "\(error)")
        }
    }

    /// A redshift says only the digits its σ holds.
    func testARedshiftIsSaidToTheDigitsItsSigmaHolds() {
        let redshift = AnalysisDescriptor.Output("z", "Redshift", .value(.redshift))
        XCTAssertEqual(AnalysisResultView.said(.init(value: -6.09125e-05, sigma: 0.000836302, unit: nil), as: redshift), "-0.00006 ± 0.00084")
        XCTAssertEqual(AnalysisResultView.said(.init(value: 0.36921, sigma: 0.012, unit: nil), as: redshift), "0.369 ± 0.012")
        XCTAssertEqual(AnalysisResultView.said(.init(value: 6.38672e-05, sigma: nil, unit: nil), as: redshift), "0.00006")
        // Plan 59 A7: every value to the digits its σ holds — this one said "2.93655 ± 0.122352" before.
        let velocity = AnalysisDescriptor.Output("rv", "Velocity", .value(.velocity))
        XCTAssertEqual(AnalysisResultView.said(.init(value: 2.93655, sigma: 0.122352, unit: "km / s"), as: velocity),
                       "2.94 ± 0.12")
        // A σ itself, at two figures: it read "2.41264e-05" (seen live, 2026-11-12).
        let sigma = AnalysisDescriptor.Output("centreErrorSigma", "Centre's σ from the errors alone", .value(.spectral), uncertainty: true)
        XCTAssertEqual(AnalysisResultView.said(.init(value: 2.412642e-05, sigma: nil, unit: "nm"), as: sigma), "2.4 × 10⁻⁵")
    }

    /// The template's line stops where bands were left out.
    func testALineBreaksAtAGapAndOnlyThere() {
        XCTAssertEqual(AnalysisFitChart.pieces([1, 2, 3, 4, 50, 51, 52]), [0, 0, 0, 0, 1, 1, 1])
        XCTAssertEqual(AnalysisFitChart.pieces([1, 2, 3, 4]), [0, 0, 0, 0])
        XCTAssertEqual(AnalysisFitChart.pieces([5]), [0])
        XCTAssertEqual(AnalysisFitChart.pieces([]), [])
    }

    /// The person's Run went through the assistant tools' vocabulary (plan
    /// 59 Q2): what it said named tools, recovered by splitting an error's
    /// description at its colon. Each refusal Run can meet reads as a
    /// sentence for the person, and names no tool.
    func testEachRefusalOfRunIsASentenceNamingNoTool() async throws {
        let state = AppState()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("refusal-\(UUID().uuidString).csv")
        try Data("wavelength [Angstrom],flux\n6500,1\n6600,2\n6700,1\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        var said: [String] = []
        for descriptor in [fit, SpectrumAnalyses.stackEpochs] {
            said.append(await Self.refusal(of: descriptor, state))
        }
        _ = await state.analysisWorkspace.open(url)
        state.analysisWorkspace.display.band = 6550...6650
        said.append(await Self.refusal(of: SpectrumAnalyses.normalizeContinuum, state))   // no project: plan 67 D3
        _ = try await Self.openProject(state, removedAfter: self)
        for descriptor in [fit, SpectrumAnalyses.stackEpochs, SpectrumAnalyses.normalizeContinuum] {
            said.append(await Self.refusal(of: descriptor, state))
        }
        for sentence in said {
            XCTAssertFalse(sentence.isEmpty)
            XCTAssertNil(sentence.range(of: #"\b[a-z]+_[a-z_]+\b"#, options: .regularExpression), "names a tool: \(sentence)")
            XCTAssertTrue(sentence.hasSuffix("."), "a sentence: \(sentence)")
            XCTAssertFalse(sentence.hasPrefix("invalidArgument") || sentence.hasPrefix("notOpen"), "a code: \(sentence)")
        }
        XCTAssertTrue(said.contains("Sign in to run CANFAR analyses."), "\(said)")
        XCTAssertTrue(said.contains("Create or open a project to keep this run in."), "\(said)")
    }

    // MARK: - From the source's Baseline run (plan 68 T5)

    /// A spectrum in Jy from 6540 to 6590 Å, a line at 6563, with an error column or not.
    private static func lineFile(errors: Bool) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("moments-\(UUID().uuidString).csv")
        var text = errors ? "wavelength [Angstrom],flux [Jy],error\n" : "wavelength [Angstrom],flux [Jy]\n"
        for step in 0...200 {
            let x = 6540 + Double(step) * 0.25
            text += "\(x),\(2 * exp(-pow((x - 6563) / 1.2, 2) / 2))" + (errors ? ",0.05\n" : "\n")
        }
        try Data(text.utf8).write(to: url)
        return url
    }

    /// A Baseline run of `source`, its rms 0.05 Jy over 180 channels, kept in the open project.
    private static func keepBaseline(of source: SpecSource, id: String, _ state: AppState) async throws -> AnalysisRun {
        let baseline = SpectrumAnalyses.baseline
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { id }).call(for: AnalysisRequest(analysis: baseline.id, inputs: [
            AnalysisInput(identity: source.identity, name: source.url.lastPathComponent, choice: source.chosen),
        ]))
        var envelope = FixtureEngine.holding(call)
        envelope.values["rms"] = .init(value: 0.05, unit: "Jy")
        envelope.values["channels"] = .init(value: 180)
        let run = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: envelope)
        try await state.projectSession.projects.keep(run)
        return run
    }

    /// Line moments' rms comes from the latest Baseline run of the spectrum
    /// selected, said with its run — never another spectrum's, never over a
    /// value typed, never for a spectrum whose errors it would replace. The
    /// baseline's channels are not suggested for a spectrum the baseline
    /// was not taken off.
    func testMomentsTakeTheRmsOfTheSelectedSpectrumsBaselineRun() async throws {
        let state = AppState()
        _ = try await Self.openProject(state, removedAfter: self)
        let bare = try Self.lineFile(errors: false), measured = try Self.lineFile(errors: true)
        defer { [bare, measured].forEach { try? FileManager.default.removeItem(at: $0) } }
        let viewer = state.specViewer
        _ = await viewer.open(bare)
        let source = try XCTUnwrap(viewer.selected)
        let made = try await Self.keepBaseline(of: source, id: "20261114-184828-0fe6", state)

        let moments = SpectrumAnalyses.lineMoments
        let model = AnalysisInspectorModel()
        let rms = try XCTUnwrap(moments.parameter("rms")), channels = try XCTUnwrap(moments.parameter("baselineChannels"))
        await AnalysisInspector.suggestFromRuns(moments, viewer, model, projects: state.projectSession.projects)
        XCTAssertEqual(model.value(of: rms, in: moments.id), .double(0.05))
        XCTAssertEqual(model.suggestedRun(rms, in: moments.id), made.id)
        XCTAssertEqual(AnalysisInspector.suggestionSaid(rms, run: made.id),
                       "From Baseline, run 20261114-184828-0fe6: type another to use it instead.")
        XCTAssertNil(model.value(of: channels, in: moments.id), "the baseline was not taken off this spectrum")

        // Another spectrum, with errors of its own: nothing of the first's run, and no rms over its σ.
        _ = await viewer.open(measured)
        XCTAssertNotEqual(viewer.selected?.id, source.id)
        await AnalysisInspector.suggestFromRuns(moments, viewer, model, projects: state.projectSession.projects)
        XCTAssertNil(model.value(of: rms, in: moments.id), "not another spectrum's")
        _ = try await Self.keepBaseline(of: try XCTUnwrap(viewer.selected), id: "20261114-190000-0aa1", state)
        await AnalysisInspector.suggestFromRuns(moments, viewer, model, projects: state.projectSession.projects)
        XCTAssertNil(model.value(of: rms, in: moments.id), "its own errors stay its σ")

        // Back on the first, the person's own value stays.
        viewer.selectedID = source.id
        model.set(.double(0.2), for: rms, in: moments.id)
        await AnalysisInspector.suggestFromRuns(moments, viewer, model, projects: state.projectSession.projects)
        XCTAssertEqual(model.value(of: rms, in: moments.id), .double(0.2))
        XCTAssertNil(model.suggestedRun(rms, in: moments.id))
    }

    /// On Baseline's own product, the subtracted spectrum, the baseline's
    /// channels come from the run that made it; its σ is the product's own.
    func testOnABaselineProductTheChannelsComeFromTheRunThatMadeIt() async throws {
        let state = AppState()
        _ = try await Self.openProject(state, removedAfter: self)
        let bare = try Self.lineFile(errors: false)
        defer { try? FileManager.default.removeItem(at: bare) }
        let viewer = state.analysisWorkspace
        _ = await viewer.open(bare)
        let made = try await Self.keepBaseline(of: try XCTUnwrap(viewer.selected), id: "20261114-184828-0fe6", state)
        let product = FileManager.default.temporaryDirectory.appendingPathComponent("\(made.id)_baseline-\(UUID().uuidString).ecsv")
        defer { try? FileManager.default.removeItem(at: product) }
        var text = """
        # %ECSV 1.0
        # ---
        # datatype:
        # - {name: wavelength, unit: Angstrom, datatype: float64}
        # - {name: flux, unit: Jy, datatype: float64}
        # - {name: baseline, unit: Jy, datatype: float64}
        # - {name: subtracted, unit: Jy, datatype: float64}
        # - {name: subtracted_uncertainty, unit: Jy, datatype: float64}
        # meta:
        #   analysis: spec_baseline
        #   run: \(made.id)
        #   source: \(bare.lastPathComponent)
        # schema: astropy-2.0
        wavelength flux baseline subtracted subtracted_uncertainty

        """
        for step in 0...40 { text += "\(6555 + Double(step) * 0.4) 0.1 0.1 0.0 0.05\n" }
        try Data(text.utf8).write(to: product)
        _ = await viewer.open(product)
        XCTAssertEqual(viewer.selected?.spectrum?.provenance.run?.run, made.id, "a product of that run")

        let moments = SpectrumAnalyses.lineMoments
        let model = AnalysisInspectorModel()
        await AnalysisInspector.suggestFromRuns(moments, viewer, model, projects: state.projectSession.projects)
        XCTAssertEqual(model.value(of: try XCTUnwrap(moments.parameter("baselineChannels")), in: moments.id), .int(180))
        XCTAssertEqual(model.suggestedRun(try XCTUnwrap(moments.parameter("baselineChannels")), in: moments.id), made.id)
        XCTAssertNil(model.value(of: try XCTUnwrap(moments.parameter("rms")), in: moments.id),
                     "the product has its σ: an rms would take its place")

        // An assistant's run is the person's (QA 2026-11-14: check_analysis named 6137, and its call and the
        // tool ran without it): not given, the tools take it as the form fills it, and say from which run.
        viewer.display.band = 6556...6570
        let checked = try await state.checkAnalysis(["analysis": .string(moments.id)])
        XCTAssertEqual(checked.call.arguments["baselineChannels"], .int(180), "in what Run would send")
        XCTAssertEqual(checked.fromRuns, [.init(parameter: "baselineChannels", value: .int(180), run: made.id)])
        XCTAssertEqual(AnalysisTools.said(fromRuns: checked.fromRuns),
                       " baselineChannels = 180, from run 20261114-184828-0fe6, as the form fills it (not given; null leaves it out).")
        let declined = try await state.checkAnalysis(["analysis": .string(moments.id), "baselineChannels": .null])
        XCTAssertEqual(declined.call.arguments["baselineChannels"], .null, "null leaves it out")
        XCTAssertNil(declined.fromRuns)
        let given = try await state.checkAnalysis(["analysis": .string(moments.id), "baselineChannels": .int(5000)])
        XCTAssertEqual(given.call.arguments["baselineChannels"], .int(5000), "a value given stays as given")
    }

    /// A project open on this Mac (plan 67 D3: Run waits for one), uniquely
    /// named — the test host's projects outlive a run — answering its folder,
    /// closed and removed after `test`.
    static func openProject(_ state: AppState, removedAfter test: XCTestCase) async throws -> URL {
        try await state.projectSession.createProject(named: "Inspector-\(UUID().uuidString.prefix(6))", in: .mac, adding: true)
        let entry = try XCTUnwrap(state.projectSession.projects.open?.entry)
        let folder = URL(fileURLWithPath: state.projectSession.projects.location(of: entry)).deletingLastPathComponent()
        FixtureProject.remove(folder, of: state, after: test)
        return folder
    }

    /// What the Inspector's Run says when it cannot run `descriptor` now.
    private static func refusal(of descriptor: AnalysisDescriptor, _ state: AppState) async -> String {
        do {
            let request = try await AnalysisInspector.request(descriptor, state)
            return "ran \(request.analysis)"
        } catch {
            return AnalysisInspectorModel.problem(error).message
        }
    }

    func testAFailureIsSaidAsItsSentenceNeverItsCode() {
        XCTAssertEqual(AnalysisInspectorModel.problem(AnalysisFailure.blocked(.signedOut)).kind, .signInRequired)
        XCTAssertEqual(AnalysisInspectorModel.problem(AnalysisFailure.invalidInput(input: "band", why: "The band holds 3 points.")).message,
                       "The band holds 3 points.")
        XCTAssertEqual(AnalysisInspectorModel.problem(Problem(.refused, "Open a spectrum to run it on.", retry: false)).message,
                       "Open a spectrum to run it on.", "the form's own sentence, as it is")
        XCTAssertEqual(AnalysisInspectorModel.problem(AnalysisFailure.failed(code: "fitDiverged", text: "The fit did not converge.", details: nil)).retry, true)
    }

    func testUncertaintyOutputsNeverClaimPlusMinusSigma() {
        for descriptor in AnalysisCatalog.standard.all {
            for output in descriptor.outputs where output.isUncertainty {
                XCTAssertFalse(output.hasSigma, "\(descriptor.id).\(output.name) is itself a σ and has no ± σ")
            }
        }
    }

    func testContinuumFractionFormatsAsPercentage() {
        let output = SpectrumAnalyses.normalizeContinuum.outputs.first { $0.name == "continuumFraction" }
        let measured = AnalysisEnvelope.Measured(value: 0.726368, sigma: nil, unit: nil)
        XCTAssertEqual(AnalysisResultView.said(measured, as: output), "72.6%")
    }

    func testDerivedSourceListDetailIncludesShortRunId() {
        let ecsv = """
        # %ECSV 1.0
        # ---
        # datatype:
        # - {name: wavelength, unit: nm, datatype: float64}
        # - {name: subtracted, unit: Jy, datatype: float64}
        # meta: !!omap
        # - {object: 16293-2422}
        # - {date_obs: '2026-05-06'}
        # - {analysis: spec_baseline}
        # - {run: 20261114-184828-0fe6}
        # - {source: a.fits}
        wavelength subtracted
        654.0 0.1
        655.0 0.2
        """
        let url = URL(fileURLWithPath: "/tmp/20261114-184828-0fe6_baseline.ecsv")
        let choices = SpectrumFile.read(data: Data(ecsv.utf8), url: url)
        let source = SpecSource(url: url, identity: "vos:p/20261114-184828-0fe6_baseline.ecsv", choices: choices)
        XCTAssertEqual(source.listDetail, "Subtracted (0fe6) · 2026-05-06")
    }

    /// A run belongs to the analysis, and the project, it was started in,
    /// whatever is chosen or opened by the time it ends.
    func testARunsEndIsItsOwnAnalysisAndProjects() async throws {
        let model = AnalysisInspectorModel()
        let runner = AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)], newRunID: { "p1" })
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "x", name: "x")],
                                      band: .init(lower: 6550, upper: 6575, unit: "Angstrom"))

        model.chosen = fit.id
        model.start { throw AnalysisFailure.failed(code: "boom", text: "no", details: nil) }
        model.chosen = SpectrumAnalyses.baseline.id
        for _ in 0..<100 where model.running.isWorking { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(model.lastFailure?.analysis, fit.id, "not the one chosen since")

        model.start { Analyses.Ran(outcome: try await runner.run(request)) }
        model.projectChanged()
        for _ in 0..<100 where model.running.isWorking { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.running.isWorking)
        XCTAssertNil(model.shown, "the other project's result is not this one's")
    }

    /// A tool call given up stops the wait, as Cancel does.
    func testAnAssistantsCallGivenUpStopsItsRun() async throws {
        let model = AnalysisInspectorModel()
        let answer = Task {
            try await model.run(forAssistant: fit.id) {
                try await Task.sleep(for: .seconds(30))
                throw AnalysisFailure.cancelled
            }
        }
        try await eventually("the assistant's run to be under way") { model.assistantRunning != nil }
        answer.cancel()
        for _ in 0..<100 where model.running.isWorking { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(model.running.isWorking)
    }

    func testTheFieldsReadNothingThatCannotBeKeptOrThatCouldMeanTwoThings() throws {
        XCTAssertEqual(AnalysisParameterField.number("nan"), .string("nan"))
        XCTAssertEqual(AnalysisParameterField.numbers("1 inf"), .string("1 inf"))
        XCTAssertEqual(AnalysisParameterField.ranges("1 to nan"), .string("1 to nan"))
        XCTAssertEqual(AnalysisParameterField.integerValue("180"), .int(180))
        if Locale.current.decimalSeparator == "." {
            XCTAssertEqual(AnalysisParameterField.number("1,000"), .string("1,000"), "not read as one")
        }
        XCTAssertEqual(AnalysisParameterField.number("0,005"), .double(0.005))
        XCTAssertEqual(AnalysisParameterField.text(.string("Ha")), "Ha", "what was typed stays to be mended")
    }

    /// A warning's numbers come from a run's record: one no integer holds is said in its own words.
    func testAWarningWithAHugeNumberIsSaidInItsOwnWords() {
        let note = AnalysisEnvelope.Note(code: "seriesBinned", text: "as the recipe says", args: ["points": .double(1e40)])
        XCTAssertEqual(AnalysisWarnings.said(note, analysis: SpectrumAnalyses.fitLineProfile.id), "as the recipe says")
    }

    func testProjectChangedClearsPreviousResultAndSelections() throws {
        let model = AnalysisInspectorModel()
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "20261122-163145-534b" }).call(
            for: AnalysisRequest(analysis: SpectrumAnalyses.radialVelocity.id, inputs: [
                AnalysisInput(identity: "a.fits", name: "a.fits"),
                AnalysisInput(identity: "b.fits", name: "b.fits"),
            ])
        )
        let run = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: FixtureEngine.holding(call))
        let oldSource = UUID()
        model.show(run)
        model.tickOnly([oldSource], in: SpectrumAnalyses.radialVelocity.id, among: [oldSource])
        model.set(.int(2), for: try XCTUnwrap(fit.parameter("components")), in: fit.id)
        XCTAssertEqual(model.part, .result)
        XCTAssertEqual(model.shown?.id, run.id)

        model.projectChanged()
        XCTAssertNil(model.shown)
        XCTAssertEqual(model.part, .analysis)
        XCTAssertEqual(model.parameters(of: fit.id), [:])
        let newSource = UUID()
        XCTAssertEqual(
            model.sources(of: SpectrumAnalyses.radialVelocity.id, among: [newSource], upTo: 50, defaults: [newSource]),
            [newSource],
            "clearing previous project ticks lets defaultSources apply to the newly opened project"
        )
    }
}

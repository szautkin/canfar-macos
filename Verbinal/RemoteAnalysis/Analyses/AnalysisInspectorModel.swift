// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import Observation
import VerbinalKit

/// The Inspector's state (plan 55 2.6): which analysis is chosen, what the
/// person set in its form, the run going or done, and the run shown — the
/// last one, or one picked from the runs table. It knows the runner only
/// through the work it is given: never an engine.
@Observable
@MainActor
final class AnalysisInspectorModel {
    /// The analysis chosen, by id. Choosing one folds the list to its row.
    var chosen: String? {
        didSet { if chosen != oldValue, chosen != nil { listOpen = false } }
    }

    /// The pane's parts (plan 59 3.1, U6): the analysis — its form, Run at its
    /// foot — its result, and the project's runs.
    enum Part: String, CaseIterable, Sendable { case analysis, result, runs }
    var part = Part.analysis
    /// Whether the list of analyses is open: folded to the chosen one's row
    /// until the person opens it again.
    var listOpen = true
    /// What the person set, per analysis; a parameter not set is its default.
    private(set) var values: [String: [String: JSONValue]] = [:]
    /// The run under way or last finished from here.
    private(set) var running: Phase<AnalysisOutcome> = .idle
    /// The run the result shows: the last one, or one picked from the runs table.
    private(set) var shown: AnalysisRun?
    /// Whether an assistant ran the run shown; the result says so.
    private(set) var shownByAssistant = false
    /// The last failure, of which analysis, with the log behind its Details:
    /// kept under Run until that analysis runs again (plan 59 2.6, U7).
    struct LastFailure: Equatable {
        let analysis: String
        let problem: Problem
        let details: String?
    }

    private(set) var lastFailure: LastFailure?

    /// Show Code, open on an analysis and the run shown with it (2.9.2).
    var code: AnalysisCodeRequest?
    /// Export, open on a run (2.9.3b).
    var exporting: AnalysisRun?
    @ObservationIgnored private var task: Task<Analyses.Ran, any Error>?
    private var runningForAssistant: String?
    /// The analysis of the run under way, by id: the foot names it under
    /// another's form.
    private(set) var runningAnalysis: String?
    /// The runner's catalogue: what titles and units are looked up in.
    @ObservationIgnored var catalog = AnalysisCatalog.standard
    /// Moves on when the project changes: a run started before is not shown.
    @ObservationIgnored private var projectGeneration = 0

    // MARK: - Where a run under way is (plan 59 2.5, U7)

    /// The step the run under way is at, since when, and since when it runs.
    private(set) var step: AnalysisStep?
    private(set) var stepSince: Date?
    private(set) var runSince: Date?
    /// Every step the run under way said, once each, in order.
    private(set) var steps: [AnalysisStep] = []
    /// The activity bar's tasks: the run under way is one, its step its stage.
    @ObservationIgnored var tasks: TaskRegistry?
    @ObservationIgnored private var activity: TaskHandle?

    /// A step of `attempt`; a late one from a run since replaced is dropped.
    private func note(_ step: AnalysisStep, of attempt: Attempt) {
        guard running.attempt == attempt, steps.last != step else { return }
        steps.append(step)
        self.step = step
        stepSince = Date()
        activity?.stage(Self.said(step))
    }

    /// A step as the person reads it.
    static func said(_ step: AnalysisStep) -> String {
        switch step {
        case .deploying: String(localized: "Putting Verbinal's analysis code in your storage")
        case .checking: String(localized: "Checking the compute image, with the run")
        case .sending: String(localized: "Sending the spectra")
        case .starting: String(localized: "Starting your compute session")
        case .running: String(localized: "Running on your compute session")
        case .reading: String(localized: "Reading the result")
        }
    }

    /// The analysis an assistant has under way here, by id: the panel says
    /// so, as a run started by a tool would otherwise show nothing at all
    /// (the person, 2026-11-10).
    var assistantRunning: String? { running.isWorking ? runningForAssistant : nil }

    /// `parameter`'s value in `analysis`'s form: set, else its default.
    func value(of parameter: AnalysisParameter, in analysis: String) -> JSONValue? {
        values[analysis]?[parameter.name] ?? parameter.defaultValue
    }

    /// The person's value: theirs from now on, never replaced by a suggestion.
    /// One on the spectral axis is in the unit shown (plan 68 D2).
    func set(_ value: JSONValue?, for parameter: AnalysisParameter, in analysis: String) {
        var set = values[analysis] ?? [:]
        set[parameter.name] = value
        values[analysis] = set
        suggested[analysis]?.remove(parameter.name)
        suggestedFrom[analysis]?[parameter.name] = nil
    }

    /// Which values the Inspector filled from what the person selected.
    private(set) var suggested: [String: Set<String>] = [:]
    /// The run each value suggested from a run came from, by its id (plan 68 T5).
    private(set) var suggestedFrom: [String: [String: String]] = [:]
    /// Moves on with each suggestion, so a field shows the new one.
    private(set) var suggestionRevision = 0

    /// Fills `parameter` with what the selection suggests — unless the
    /// person set it, which stays theirs. Nil clears a suggestion. `run`:
    /// the run it is taken from, said under the field.
    func suggest(_ value: JSONValue?, for parameter: AnalysisParameter, in analysis: String, from run: String? = nil) {
        let theirs = values[analysis]?[parameter.name] != nil && !isSuggested(parameter, in: analysis)
        let from = value == nil ? nil : run
        guard !theirs, values[analysis]?[parameter.name] != value || suggestedFrom[analysis]?[parameter.name] != from else { return }
        var set = values[analysis] ?? [:]
        set[parameter.name] = value
        values[analysis] = set
        if value == nil { suggested[analysis]?.remove(parameter.name) } else { suggested[analysis, default: []].insert(parameter.name) }
        suggestedFrom[analysis, default: [:]][parameter.name] = from
        suggestionRevision += 1
    }

    func isSuggested(_ parameter: AnalysisParameter, in analysis: String) -> Bool {
        suggested[analysis]?.contains(parameter.name) == true
    }

    /// The run a suggested value was taken from, when it was taken from one.
    func suggestedRun(_ parameter: AnalysisParameter, in analysis: String) -> String? {
        isSuggested(parameter, in: analysis) ? suggestedFrom[analysis]?[parameter.name] : nil
    }

    /// What the form gives the run: only what the person set — its values on
    /// the spectral axis in `unit`, the unit shown, whatever unit they were
    /// typed in (plan 68 T7).
    func parameters(of analysis: String, in unit: SpectralUnit? = nil) -> [String: JSONValue] {
        let given = values[analysis] ?? [:]
        guard let unit, let typed = valuesUnit, typed != unit, let descriptor = catalog[analysis] else { return given }
        return descriptor.spectralValues(given, from: typed, to: unit)
    }

    // MARK: - The unit the form is in (plan 68 D2, T7)

    /// The unit the form's values on the spectral axis are in: the unit
    /// shown when they were typed, suggested or loaded; nil before any.
    private(set) var valuesUnit: SpectralUnit?

    /// The unit shown is now `unit`: every value on the spectral axis, of
    /// every analysis, is converted to it — as the band is — and the fields
    /// show them so. The first unit is taken as it is.
    func follow(_ unit: SpectralUnit?) {
        guard let unit, unit != valuesUnit else { return }
        defer { valuesUnit = unit }
        guard let typed = valuesUnit else { return }
        var changed = false
        for (analysis, given) in values {
            guard let descriptor = catalog[analysis] else { continue }
            let converted = descriptor.spectralValues(given, from: typed, to: unit)
            if converted != given {
                values[analysis] = converted
                changed = true
            }
        }
        if changed { suggestionRevision += 1 }
    }

    /// The sources the person ticked, per analysis that takes images,
    /// photometry or several spectra (plan 55 2.10); not ticked yet, the
    /// first open ones, as many as it takes.
    private(set) var ticked: [String: [UUID]] = [:]

    /// `analysis`'s sources among `open`, in their order. When nothing has been
    /// ticked yet and `defaults` is provided, uses `defaults` instead of blindly
    /// ticking unrelated or incompatible sources.
    func sources(of analysis: String, among open: [UUID], upTo most: Int, defaults: [UUID]? = nil) -> [UUID] {
        guard let ticked = ticked[analysis] else {
            return Array((defaults ?? open).prefix(most))
        }
        return open.filter(ticked.contains)
    }

    /// Exactly `sources` ticked, in the list's order (`set_analysis_form`).
    func tickOnly(_ sources: [UUID], in analysis: String, among open: [UUID]) {
        ticked[analysis] = open.filter(sources.contains)
    }

    func tick(_ source: UUID, _ on: Bool, in analysis: String, among open: [UUID], upTo most: Int, defaults: [UUID]? = nil) {
        var now = sources(of: analysis, among: open, upTo: most, defaults: defaults)
        now.removeAll { $0 == source }
        if on { now.append(source) }
        ticked[analysis] = open.filter(now.contains)
    }

    /// Which analyses with an optional band run on the band selected, by the
    /// person's choice in the band row (plan 59 2.8, A9); the rest on the whole.
    private(set) var bandChosen: [String: Bool] = [:]

    /// Whether `descriptor` runs on the band selected: always when it needs
    /// one, never when it takes none, else as the person chose — the whole
    /// spectrum until they choose the band.
    func usesBand(_ descriptor: AnalysisDescriptor) -> Bool {
        switch descriptor.inputs.band {
        case .required: true
        case .none: false
        case .optional: bandChosen[descriptor.id] ?? false
        }
    }

    func setUsesBand(_ on: Bool, in analysis: String) { bandChosen[analysis] = on }

    /// `analysis`'s form as a run had it (plan 59 2.4): these values, these
    /// sources ticked; the rest at their defaults, as they were. `unit`: the
    /// unit shown, which its values on the spectral axis are given in.
    func load(_ parameters: [String: JSONValue], ticking sources: [UUID]?, band: Bool? = nil, in analysis: String,
              unit: SpectralUnit? = nil) {
        part = .analysis
        follow(unit)
        values[analysis] = parameters
        if let band { bandChosen[analysis] = band }
        suggested[analysis] = nil
        suggestedFrom[analysis] = nil
        suggestionRevision += 1
        if let sources { ticked[analysis] = sources }
        chosen = analysis
    }

    /// What is wrong with `analysis`'s form, by parameter: the field says it.
    func problems(of descriptor: AnalysisDescriptor) -> [String: AnalysisParameter.Problem] {
        var problems: [String: AnalysisParameter.Problem] = [:]
        for parameter in descriptor.parameters {
            if case .failure(let problem) = parameter.checked(values[descriptor.id]?[parameter.name]) {
                problems[parameter.name] = problem
            }
        }
        return problems
    }

    // MARK: - Before the run (plan 59 M2)

    /// What the cautions of a setup depend on: the analysis, each source as
    /// it would be sent, and the band.
    private struct CautionKey: Equatable {
        let analysis: String
        let sources: [String]
        let facts: [SourceFacts]
        let band: AnalysisBand?
        let selected: AnalysisBand?
        let parameters: [String: JSONValue]
        let unit: String?
    }

    @ObservationIgnored private var cautionMemo: (key: CautionKey, cautions: [AnalysisCaution], refusals: [AnalysisCaution])?

    /// `setup`'s cautions, made again only when what they depend on changes:
    /// the form is drawn at every keystroke, and a check reads every point.
    func cautions(of setup: AnalysisSetup) -> [AnalysisCaution] { memo(setup).cautions }

    /// `setup`'s refusals (plan 65), kept as its cautions are.
    func refusals(of setup: AnalysisSetup) -> [AnalysisCaution] { memo(setup).refusals }

    private func memo(_ setup: AnalysisSetup) -> (key: CautionKey, cautions: [AnalysisCaution], refusals: [AnalysisCaution]) {
        let key = CautionKey(analysis: setup.descriptor.id, sources: setup.sources.map { "\($0.id)|\($0.choice ?? "")" },
                             facts: setup.sources.map(\.facts), band: setup.band, selected: setup.selected,
                             parameters: setup.parameters, unit: setup.spectralParametersUnit)
        if let memo = cautionMemo, memo.key == key { return memo }
        let made = (key: key, cautions: setup.cautions, refusals: setup.refusals)
        cautionMemo = made
        return made
    }

    // MARK: - A run

    /// Runs `work`; its outcome becomes the run shown. One at a time.
    func start(_ work: @escaping @MainActor () async throws -> Analyses.Ran) {
        let job = begin(work, forAssistant: nil)
        Task { [weak self] in _ = await self?.finish(job) }
    }

    /// An assistant's run of `analysis`, shown here: under way, then the
    /// result; its answer goes back to the tool. The analysis the person
    /// chose and their form stay as they were (plan 59 A10, U11). With one
    /// already going, that one stays on show and this runs beside it.
    func run(forAssistant analysis: String,
             _ work: @escaping @MainActor () async throws -> Analyses.Ran) async throws -> Analyses.Ran {
        guard !running.isWorking else { return try await work() }
        let job = begin(work, forAssistant: analysis)
        // A tool call given up stops the wait, as Cancel does.
        return try await withTaskCancellationHandler {
            await finish(job)
        } onCancel: {
            job.task.cancel()
        }.get()
    }

    /// One run under way, with what it was at its start: the person may
    /// choose another analysis, or project, before it ends.
    private struct Job {
        let attempt: Attempt
        let task: Task<Analyses.Ran, any Error>
        let analysis: String?
        let forAssistant: Bool
        let project: Int
    }

    private func begin(_ work: @escaping @MainActor () async throws -> Analyses.Ran, forAssistant analysis: String?) -> Job {
        task?.cancel()
        let id = analysis ?? chosen
        if lastFailure?.analysis == id { lastFailure = nil }
        runningForAssistant = analysis
        runningAnalysis = id
        let attempt = running.begin()
        steps = []
        step = nil
        stepSince = nil
        runSince = Date()
        activity?.abandon()
        let title = id.flatMap { catalog[$0] }.map { Analyses.said($0.title) } ?? String(localized: "Analysis")
        activity = tasks?.begin(.compute, title, by: analysis == nil ? .person : .assistant)
        let heard: @MainActor @Sendable (AnalysisStep) -> Void = { [weak self] step in self?.note(step, of: attempt) }
        let report: AnalysisProgress.Report = { step in await heard(step) }
        let job = Task { try await AnalysisProgress.$report.withValue(report) { try await work() } }
        task = job
        return Job(attempt: attempt, task: job, analysis: id, forAssistant: analysis != nil, project: projectGeneration)
    }

    private func finish(_ job: Job) async -> Result<Analyses.Ran, any Error> {
        let result = await job.task.result
        let said = result.mapError { Self.problem($0) as any Error }
        if running.finish(job.attempt, with: said.map(\.outcome)) {
            step = nil
            // Another project's by now: the bar hears how it ended, the pane shows nothing of it.
            let here = job.project == projectGeneration
            switch result {
            case .success(let ran):
                activity?.succeed()
                if here {
                    // The result is its own part: a finished run shows it.
                    if !job.forAssistant || part != .analysis || chosen == nil { part = .result }
                    shown = ran.outcome.run
                    shownByAssistant = job.forAssistant
                }
            case .failure(let error):
                let problem = Self.problem(error)
                // Refused — what it was given, or cannot run now — is no failure on the bar (QA 2026-11-17).
                switch problem.kind {
                case .cancelled: activity?.abandon()
                case .refused: activity?.refuse(problem.message)
                default: activity?.fail(problem.message)
                }
                if here, problem.kind != .cancelled, let analysis = job.analysis {
                    var details: String?
                    if case .failed(_, _, let log)? = error as? AnalysisFailure { details = log }
                    lastFailure = LastFailure(analysis: analysis, problem: problem, details: details)
                }
            }
            task = nil
            activity = nil
        }
        return result
    }

    /// Stops waiting for the run. What the session is doing goes on; its
    /// run folder is its own, so nothing is left half-written in the project.
    func cancel() {
        task?.cancel()
        task = nil
        step = nil
        activity?.abandon()
        activity = nil
        running.fail(Problem(.cancelled, String(localized: "Stopped waiting for the run."), retry: true))
    }

    /// Opens Show Code on `analysis`, with the run shown when it is one of
    /// it — at the recipe from the form, at the run as Python from a result.
    func showCode(_ analysis: String, run: AnalysisRun? = nil, at tab: AnalysisCodeSheet.Tab = .recipe) {
        code = AnalysisCodeRequest(analysis: analysis, run: run ?? (shown?.analysis == analysis ? shown : nil), tab: tab)
    }

    /// The run shown was deleted: nothing is shown.
    func clearShown() {
        shown = nil
        shownByAssistant = false
    }

    /// Another project was opened, created or closed: drop the previous
    /// project's result, source ticks, form values and failure so nothing
    /// leaks across projects.
    func projectChanged() {
        projectGeneration += 1
        shown = nil
        shownByAssistant = false
        if part == .result { part = .analysis }
        lastFailure = nil
        ticked = [:]
        values = [:]
        bandChosen = [:]
        suggested = [:]
        suggestedFrom = [:]
        valuesUnit = nil
        cautionMemo = nil
        code = nil
        exporting = nil
        suggestionRevision += 1
    }

    /// Shows an earlier run, from the runs table.
    func show(_ run: AnalysisRun) {
        part = .result
        shown = run
        shownByAssistant = false
    }

    /// An analysis's failure as the person reads it: what the form or the
    /// run said, never a traceback, a code or a tool's name (plan 59 Q2).
    static func problem(_ error: any Error) -> Problem {
        guard let failure = error as? AnalysisFailure else { return Problem(error) }
        switch failure {
        case .cancelled: return Problem(.cancelled, String(localized: "Stopped waiting for the run."))
        case .blocked(.signedOut): return Problem(.signInRequired, String(localized: "Sign in to run CANFAR analyses."), retry: false)
        case .blocked(let block): return Problem(.refused, AnalysisInspector.said(block), retry: false)
        case .invalidInput, .unknownAnalysis: return Problem(.refused, failure.english, retry: false)
        default: return Problem(.other, failure.english)
        }
    }
}

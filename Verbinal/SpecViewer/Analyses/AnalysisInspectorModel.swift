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
    /// The analysis chosen, by id.
    var chosen: String?
    /// What the person set, per analysis; a parameter not set is its default.
    private(set) var values: [String: [String: JSONValue]] = [:]
    /// The run under way or last finished from here.
    private(set) var running: Phase<AnalysisOutcome> = .idle
    /// The run the result shows: the last one, or one picked from the runs table.
    private(set) var shown: AnalysisRun?
    /// The project the shown run made to be kept in (D18), said with it.
    private(set) var shownMadeProject: SpecProjectStore.Entry?
    /// Whether an assistant ran the run shown; the result says so.
    private(set) var shownByAssistant = false
    /// Show Code, open on an analysis and the run shown with it (2.9.2).
    var code: AnalysisCodeRequest?
    /// Export, open on a run (2.9.3b).
    var exporting: AnalysisRun?
    @ObservationIgnored private var task: Task<Analyses.Ran, any Error>?
    private var runningForAssistant: String?

    /// The analysis an assistant has under way here, by id: the panel says
    /// so, as a run started by a tool would otherwise show nothing at all
    /// (the person, 2026-11-10).
    var assistantRunning: String? { running.isWorking ? runningForAssistant : nil }

    /// `parameter`'s value in `analysis`'s form: set, else its default.
    func value(of parameter: AnalysisParameter, in analysis: String) -> JSONValue? {
        values[analysis]?[parameter.name] ?? parameter.defaultValue
    }

    /// The person's value: theirs from now on, never replaced by a suggestion.
    func set(_ value: JSONValue?, for parameter: AnalysisParameter, in analysis: String) {
        var set = values[analysis] ?? [:]
        set[parameter.name] = value
        values[analysis] = set
        suggested[analysis]?.remove(parameter.name)
    }

    /// Which values the Inspector filled from what the person selected.
    private(set) var suggested: [String: Set<String>] = [:]
    /// Moves on with each suggestion, so a field shows the new one.
    private(set) var suggestionRevision = 0

    /// Fills `parameter` with what the selection suggests — unless the
    /// person set it, which stays theirs. Nil clears a suggestion.
    func suggest(_ value: JSONValue?, for parameter: AnalysisParameter, in analysis: String) {
        let theirs = values[analysis]?[parameter.name] != nil && !isSuggested(parameter, in: analysis)
        guard !theirs, values[analysis]?[parameter.name] != value else { return }
        var set = values[analysis] ?? [:]
        set[parameter.name] = value
        values[analysis] = set
        if value == nil { suggested[analysis]?.remove(parameter.name) } else { suggested[analysis, default: []].insert(parameter.name) }
        suggestionRevision += 1
    }

    func isSuggested(_ parameter: AnalysisParameter, in analysis: String) -> Bool {
        suggested[analysis]?.contains(parameter.name) == true
    }

    /// What the form gives the run: only what the person set.
    func parameters(of analysis: String) -> [String: JSONValue] { values[analysis] ?? [:] }

    /// The sources the person ticked, per analysis that takes images,
    /// photometry or several spectra (plan 55 2.10); not ticked yet, the
    /// first open ones, as many as it takes.
    private(set) var ticked: [String: [UUID]] = [:]

    /// `analysis`'s sources among `open`, in their order.
    func sources(of analysis: String, among open: [UUID], upTo most: Int) -> [UUID] {
        guard let ticked = ticked[analysis] else { return Array(open.prefix(most)) }
        return open.filter(ticked.contains)
    }

    func tick(_ source: UUID, _ on: Bool, in analysis: String, among open: [UUID], upTo most: Int) {
        var now = sources(of: analysis, among: open, upTo: most)
        now.removeAll { $0 == source }
        if on { now.append(source) }
        ticked[analysis] = open.filter(now.contains)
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

    // MARK: - A run

    /// Runs `work`; its outcome becomes the run shown. One at a time.
    func start(_ work: @escaping @MainActor () async throws -> Analyses.Ran) {
        let job = begin(work, forAssistant: nil)
        Task { [weak self] in _ = await self?.finish(job) }
    }

    /// An assistant's run of `analysis`, shown here as the person's is:
    /// chosen, under way, then the result; its answer goes back to the tool.
    /// With one already going, that one stays on show and this runs beside it.
    func run(forAssistant analysis: String,
             _ work: @escaping @MainActor () async throws -> Analyses.Ran) async throws -> Analyses.Ran {
        guard !running.isWorking else { return try await work() }
        chosen = analysis
        return try await finish(begin(work, forAssistant: analysis)).get()
    }

    private typealias Job = (attempt: Attempt, task: Task<Analyses.Ran, any Error>)

    private func begin(_ work: @escaping @MainActor () async throws -> Analyses.Ran, forAssistant analysis: String?) -> Job {
        task?.cancel()
        runningForAssistant = analysis
        let attempt = running.begin()
        let job = Task { try await work() }
        task = job
        return (attempt, job)
    }

    private func finish(_ job: Job) async -> Result<Analyses.Ran, any Error> {
        let result = await job.task.result
        let said = result.mapError { Self.problem($0) as any Error }
        if running.finish(job.attempt, with: said.map(\.outcome)), case .success(let ran) = result {
            shown = ran.outcome.run
            shownMadeProject = ran.madeProject
            shownByAssistant = runningForAssistant != nil
        }
        return result
    }

    /// Stops waiting for the run. What the session is doing goes on; its
    /// run folder is its own, so nothing is left half-written in the project.
    func cancel() {
        task?.cancel()
        task = nil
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
        shownMadeProject = nil
        shownByAssistant = false
    }

    /// Shows an earlier run, from the runs table.
    func show(_ run: AnalysisRun) {
        shown = run
        shownMadeProject = nil
        shownByAssistant = false
    }

    /// An analysis's failure as the person reads it: what it said, never a traceback.
    static func problem(_ error: any Error) -> Problem {
        switch error {
        case let failure as AnalysisFailure:
            switch failure {
            case .cancelled: return Problem(.cancelled, String(localized: "Stopped waiting for the run."))
            case .blocked(.signedOut): return Problem(.signInRequired, failure.english, retry: false)
            case .invalidInput, .unknownAnalysis, .blocked: return Problem(.refused, failure.english, retry: false)
            default: return Problem(.other, failure.english)
            }
        case let reason as ToolFailureReason:
            if case .authRequired = reason { return Problem(.signInRequired, String(localized: "Sign in to run CANFAR analyses."), retry: false) }
            return Problem(.refused, Self.sentence(reason), retry: false)
        default:
            return Problem(error)
        }
    }

    /// A tool's refusal as a sentence, without its code.
    static func sentence(_ reason: ToolFailureReason) -> String {
        let text = "\(reason)"
        guard let colon = text.firstIndex(of: ":") else { return text }
        return text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    }
}

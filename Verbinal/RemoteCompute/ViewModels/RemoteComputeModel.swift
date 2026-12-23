// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import VerbinalKit

/// The Remote Compute screen: the session, every run with its code and
/// output, and a box to run code as yourself. What the rules are — which
/// state a status means, what may be done in each — is `ComputeState`'s;
/// the history is `ComputeRunStore`'s. This only holds what is on screen,
/// for the view and for the agent's screen tools alike.
@Observable
@MainActor
final class RemoteComputeModel {
    enum Tab: String, Sendable {
        /// The selected run's code and output.
        case run
        /// The Run code box.
        case code
    }

    /// The selected run's output, as far as it can be read.
    enum Output: Equatable {
        case none
        case waiting
        case loading
        case text(stdout: String, stderr: String, truncated: Bool)
        case unavailable(String)
    }

    struct Message: Equatable {
        enum Kind { case info, warning, error }
        let kind: Kind
        let text: String
    }

    let service: RemoteComputeService

    private(set) var snapshot: ComputeSnapshot?
    /// The session has been read once, or tried: until then which image a
    /// live session runs is not known, and readiness waits rather than
    /// show the chosen image's for a moment (seen live, 2026-11-10).
    private(set) var hasRead = false
    /// The image a live session runs, as last read: what analyses and checks
    /// run on while it runs, whatever Settings names.
    var liveImage: String? { snapshot?.liveImage }
    /// Whether Verbinal's runner answers on the live session (plan 62).
    var runner: ComputeRunner { snapshot?.runner ?? .unknown }
    var tab: Tab = .run
    var selectedRunID: String?
    private(set) var output: Output = .none
    /// The status the output was read at, so a run that finishes is read again.
    private var outputReadAt: String?
    var language = RunCodeContract.supportedLanguages[0]
    var timeoutSeconds = RunCodeContract.defaultTimeoutSeconds
    var code = "" {
        didSet {
            // Read by every redraw, so worked out when the code changes.
            pastedCharacters = PastedCode.kinds(in: code)
            hasCode = !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
    /// What in the Run code box Python and Bash would not read as code.
    private(set) var pastedCharacters: [PastedCode.Kind] = []
    private(set) var hasCode = false
    /// The person's last change here — a refresh, a start, a stop (plan
    /// 38): under way, done, or why not. Its problem shows as an error.
    private(set) var change: Phase<Date> = .idle
    /// A note about the session; an error is `change`'s problem.
    var message: Message?

    /// The person put the problem away.
    func dismissProblem() { change.dismiss() }

    /// Where a move of `state` is told, for assistants (plan 96 tier 4).
    private let happenings: Observers<AppHappening>
    /// The state last told; nil before the first look, which is no move.
    @ObservationIgnored private var toldState: ComputeState?

    init(service: RemoteComputeService, happenings: Observers<AppHappening> = AppHappenings.shared) {
        self.service = service
        self.happenings = happenings
    }

    /// Tells a move of `state` since it was last told.
    private func tellState() {
        let now = state
        defer { toldState = now }
        guard let before = toldState, before != now else { return }
        happenings.notify(.computeState(from: before, to: now))
    }

    /// What the platform last showed (or, before it was looked at, the
    /// setup), moved at once by what the person asked (ComputeMachine).
    var state: ComputeState {
        let observed = snapshot?.state ?? (service.current.isConfigured ? .stopped : .notSetUp)
        guard let ask, let moved = ComputeMachine.next(observed, on: .asked(ask)) else { return observed }
        return moved
    }
    /// A start or stop the platform has not shown yet; its next look clears it.
    private var ask: ComputeMachine.Ask?
    var isConfigured: Bool { service.current.isConfigured }
    var hasSession: Bool { snapshot?.session != nil }
    var runs: [ComputeRun] { service.history }
    var selectedRun: ComputeRun? { selectedRunID.flatMap(service.run) }
    /// What the selected run's output is read for: another run, or this one moved on.
    var outputKey: [String] { [selectedRunID ?? "", selectedRun?.state ?? ""] }

    var canStart: Bool { !change.isWorking && state.canStart(configured: isConfigured) }
    var canStop: Bool { !change.isWorking && state.canStop }
    var canRun: Bool { !change.isWorking && state.canRun(configured: isConfigured) }
    /// Whether something is changing that a quiet re-read would show.
    var isChanging: Bool {
        // A runner not yet heard from on a session just up is changing too.
        state == .starting || state == .stopping || runner == .starting
            || runs.contains { !$0.isFinished } || Date() < watchUntil
    }
    /// Re-read until then: a session just started or stopped, which the
    /// platform takes a moment to list.
    private var watchUntil = Date.distantPast
    /// The latest read asked for: an earlier one answering after it is out of date.
    @ObservationIgnored private var reads = 0
    /// How long between looks while a stopped session goes, and how many.
    @ObservationIgnored var restartWait: (pause: Duration, looks: Int) = (.seconds(2), 30)

    // MARK: - Where it stands

    /// Reads the session again, saying so when it cannot — unless `quiet`.
    func refresh(quiet: Bool = false) async {
        let attempt = quiet ? nil : change.begin()
        reads += 1
        let read = reads
        do {
            let seen = try await service.snapshot()
            if read == reads {
                snapshot = seen
                // What was just asked stands while it is under way: this look may be from before it.
                if attempt != nil || !change.isWorking { ask = nil }
                tellState()
                if !isConfigured, hasSession, message == nil {
                    message = Message(kind: .info, text: String(localized: "A compute session from another install is on your account, holding your cores. Stop it here, or set an image in Settings ▸ AI Compute to use it."))
                }
            }
            if let attempt { change.finish(attempt, with: .success(Date())) }
        } catch {
            if let attempt { change.finish(attempt, with: .failure(error)) }
        }
        hasRead = true
    }

    /// A session was started or stopped — here or by an assistant: read it
    /// now, and keep reading a minute while the platform catches up.
    func sessionChanged() async {
        watchUntil = Date().addingTimeInterval(60)
        await refresh(quiet: true)
    }

    /// A tick of the screen's timer: re-read only while something is changing.
    func tick() async {
        if isChanging { await refresh(quiet: true) }
        // A result not yet whole, or not read, is tried again.
        if outputReadAt == nil, selectedRun != nil { await loadOutput() }
    }

    // MARK: - The session

    func start() async {
        ask = .start
        tellState()
        await perform {
            let start = try await self.service.ensureSession()
            self.message = Message(kind: .info, text: Self.said(start))
        }
    }

    private static func said(_ start: ComputeStart) -> String {
        switch start {
        case .launched: String(localized: "Starting — a compute session takes a minute or two to come up.")
        case .reused: String(localized: "The compute session is already running — it keeps its size until it is stopped.")
        case .reusedStarting: String(localized: "A compute session is already starting — it keeps its size until it is stopped.")
        }
    }

    func stop() async {
        ask = .stop
        tellState()
        await perform { _ = try await self.service.stop() }
    }

    /// Stops the session and starts one with the settings — for a session
    /// that differs from them (``ComputeDrift``).
    func restartWithSettings() async {
        ask = .stop
        tellState()
        await perform {
            _ = try await self.service.stop()
            // The platform takes a while to take it away: started at once, the one going is kept.
            for _ in 0..<self.restartWait.looks {
                guard let session = try await self.service.currentSession(),
                      RunCodeContract.isLive(session.status)
                        || ComputeState(configured: true, sessionStatus: session.status) == .stopping else { break }
                try await Task.sleep(for: self.restartWait.pause)
            }
            self.ask = .start
            let start = try await self.service.ensureSession()
            self.message = Message(kind: .info, text: start.reusedExisting
                ? Self.said(start)
                : String(localized: "Starting with the new settings — a compute session takes a minute or two to come up."))
        }
    }

    // MARK: - Runs

    /// Sends the Run code box as the person's.
    func runSnippet() async {
        guard !code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        await submit(language: language, code: code, timeout: timeoutSeconds)
    }

    /// Makes those characters plain — the person's choice, never on its own.
    func fixPastedCharacters() {
        code = PastedCode.fixed(code)
    }

    func runAgain() async {
        guard let run = selectedRun else { return }
        await submit(language: run.language, code: run.code, timeout: run.timeoutSeconds)
    }

    /// Runs `code` as the person's, leaving the Run code box as it is.
    func submit(language: String, code: String, timeout: Int) async {
        let id = UUID().uuidString
        let request = RunCodeContract.Request(id: id, language: language, code: code,
                                              timeout_seconds: RunCodeContract.clampTimeout(timeout))
        await perform {
            // A run refused before it was remembered is nothing to show.
            defer { if self.service.run(id) != nil { self.select(id) } }
            try await self.service.submit(request, by: .user)
        }
    }

    /// Shows a run's code at once, and its output as soon as it can be read.
    func select(_ id: String?) {
        selectedRunID = id
        tab = .run
        output = .none
        outputReadAt = nil
    }

    /// Reads the selected run's output — again when its status has moved on.
    func loadOutput() async {
        guard let run = selectedRun else { output = .none; return }
        guard outputReadAt != run.state || output == .none else { return }
        outputReadAt = run.state
        switch run.state {
        case ComputeRun.running:
            output = .waiting
            return
        case ComputeRun.noResult:
            output = .unavailable(String(localized: "Nothing came back in the time it could take. The session may have stopped before it ran — the code is still in the inbox and runs when it starts again — or the code stopped the session's runner."))
            return
        case ComputeRun.notSent:
            output = .unavailable(String(localized: "It never reached the session — see the message above."))
            return
        default:
            break
        }
        output = .loading
        do {
            let fetched = try await service.fetchOut(run.id)
            guard isSelected(run) else { return }
            switch fetched {
            case .done(let result):
                output = .text(stdout: result.decodedStdout ?? "", stderr: result.decodedStderr ?? "", truncated: result.truncated == true)
            case .incomplete:
                output = .unavailable(String(localized: "The result is still being written to your storage. It is read again shortly."))
                outputReadAt = nil
            case .absent:
                output = .unavailable(String(localized: "The result is no longer in your storage."))
            }
        } catch {
            guard isSelected(run) else { return }
            output = .unavailable(error.localizedDescription)
            outputReadAt = nil
        }
    }

    /// Ids are one whatever their case, as the history finds them.
    private func isSelected(_ run: ComputeRun) -> Bool {
        selectedRunID?.caseInsensitiveCompare(run.id) == .orderedSame
    }

    /// Puts code in the Run code box for the person to run — never runs it.
    func setSnippet(code: String, language: String, timeoutSeconds: Int) {
        self.code = code
        let language = language.trimmingCharacters(in: .whitespaces).lowercased()
        self.language = RunCodeContract.supportedLanguages.contains(language) ? language : RunCodeContract.supportedLanguages[0]
        self.timeoutSeconds = RunCodeContract.clampTimeout(timeoutSeconds)
        tab = .code
    }

    private func perform(_ work: @escaping () async throws -> Void) async {
        let attempt = change.begin()
        do {
            try await work()
            change.finish(attempt, with: .success(Date()))
        } catch {
            ask = nil
            tellState()
            change.finish(attempt, with: .failure(error))
        }
        await refresh(quiet: true)
    }
}

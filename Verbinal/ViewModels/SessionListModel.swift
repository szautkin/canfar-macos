// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import VerbinalKit

@Observable
@MainActor
final class SessionListModel: CadencedPoller, PhaseOwner {
    private let sessionService: SessionService
    /// Deleting and renewing, by the rule an assistant's requests follow too.
    private let actions: SessionActions

    var sessions: [Session] = []
    /// Loading, loaded (when), or why not (plan 38) — a failed delete or
    /// renew says so too; the list stays.
    private(set) var load: Phase<Date> = .idle
    var isPolling = false
    var pollCountdown = 0

    private var pollTask: Task<Void, Never>?
    private(set) var cadence = PollCadence(watchCeiling: PollCadence.sessionWatchSeconds)
    /// Status by session id at the last load; nil before the first.
    private var previousStatuses: [String: String]?

    /// Fires when sessions are refreshed (for updating session counters).
    var onSessionsRefreshed: (() -> Void)?

    /// Where a status's move is told, for assistants (plan 96 tier 4).
    private let happenings: Observers<AppHappening>

    init(sessionService: SessionService, tasks: TaskRegistry = .shared,
         happenings: Observers<AppHappening> = AppHappenings.shared) {
        self.actions = SessionActions(service: sessionService, tasks: tasks)
        self.sessionService = sessionService
        self.happenings = happenings
    }

    func loadSessions() async {
        await run(\.load) {
            let attempt = load.attempt
            let fetched = try await sessionService.getSessions()
            // A newer load began meanwhile: this older list changes nothing.
            guard load.attempt == attempt else { return Date() }
            let transitions = StatusTransitions(
                previous: previousStatuses,
                current: Dictionary(fetched.map { ($0.id, $0.status) }, uniquingKeysWith: { _, last in last }))
            // Each move, for assistants: what was listed before names a session gone (plan 96 tier 4).
            let types = transitions.moves.isEmpty ? [:]
                : Dictionary((sessions + fetched).map { ($0.id, $0.sessionType) }, uniquingKeysWith: { _, last in last })
            for move in transitions.moves {
                happenings.notify(.sessionStatus(session: move.id, type: types[move.id] ?? "", from: move.from, to: move.to))
            }
            for session in transitions.newlySettled(
                fetched, id: \.id,
                wasInFlight: { $0.lowercased() == "pending" },
                isSettled: { $0.isRunning || $0.isFailed }) {
                if session.isRunning {
                    NotificationService.sendSessionReady(id: session.id, sessionName: session.sessionName, image: session.containerImage)
                } else {
                    NotificationService.sendSessionFailed(id: session.id, sessionName: session.sessionName, image: session.containerImage)
                }
            }
            previousStatuses = transitions.current
            if fetched != sessions { sessions = fetched }
            onSessionsRefreshed?()

            // Keep watching: quickly while a session is pending, at the idle
            // interval otherwise (a session can start from another machine).
            cadence.observe(inFlight: hasPendingSessions, changed: transitions.changed)
            startPolling()
            return Date()
        }
    }

    /// Why it failed, or nil. A list that could not be read afterwards is
    /// `load`'s to say, not the action's.
    @discardableResult
    func deleteSession(id: String) async -> String? {
        do {
            // The delete returns once the platform no longer runs it.
            try await actions.delete(id: id)
        } catch {
            return failed(String(localized: "Delete failed: \(error.localizedDescription)"))
        }
        await loadSessions()
        return nil
    }

    @discardableResult
    func renewSession(id: String) async -> String? {
        do {
            try await actions.renew(id: id)
        } catch {
            return failed(String(localized: "Renew failed: \(error.localizedDescription)"))
        }
        await loadSessions()
        return nil
    }

    private func failed(_ message: String) -> String {
        load.fail(Problem(.other, message))
        return message
    }

    /// Fetches session events. Returns `.failure` (with the underlying error)
    /// instead of swallowing it, so callers can distinguish a real fetch
    /// failure (auth/network/missing endpoint) from a successful empty result.
    func getSessionEvents(id: String) async -> Result<String, Error> {
        do {
            return .success(try await sessionService.getSessionEvents(id: id))
        } catch {
            return .failure(error)
        }
    }

    /// Fetches session logs. See `getSessionEvents` for failure semantics.
    func getSessionLogs(id: String) async -> Result<String, Error> {
        do {
            return .success(try await sessionService.getSessionLogs(id: id))
        } catch {
            return .failure(error)
        }
    }

    func connectURL(for session: Session) -> URL? {
        // Opened in the browser as it is: only a web address.
        guard session.isRunning, let url = URL(string: session.connectUrl),
              url.scheme?.lowercased() == "https" || url.scheme?.lowercased() == "http",
              url.host() != nil else { return nil }
        return url
    }

    var hasPendingSessions: Bool {
        sessions.contains { $0.isPending }
    }

    // MARK: - Polling

    func startPolling() {
        guard !isPolling else { return }
        isPolling = true
        pollTask = startPollLoop()
    }

    func stopPolling() {
        isPolling = false
        pollTask?.cancel()
        pollTask = nil
        pollCountdown = 0
    }

    func poll() async {
        await loadSessions()
    }
}

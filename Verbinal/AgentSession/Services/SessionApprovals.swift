// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os.log
import VerbinalKit

/// The person's say over assistant sessions (plan 25 S): an assistant asks
/// with `start_session`, the person allows it — with instructions for the
/// session — or declines, and until then the assistant's tools do not work
/// (M). The one owner of who is allowed, and on what terms.
///
/// A session is its relay's (plan 34 S): the relay an assistant launched
/// keeps its session across Verbinal's restarts, so the person is not asked
/// again for an assistant they allowed. An allowed session ends after the
/// idle time the person sets, when they end it, or when they turn external
/// AI agents off; the same session can then be allowed again.
@Observable
@MainActor
final class SessionApprovals {
    /// An assistant asking to start a session.
    struct Request: Identifiable, Equatable, Sendable, Codable {
        /// The session: the connection's.
        let id: UUID
        /// As the connection names the client: `claude-code/2.1`.
        let client: String
        let mcpVersion: String?
        /// As the assistant presents itself — its own words, unchecked.
        let agent: String
        let model: String?
        let purpose: String?
        let askedAt: Date
    }

    /// A session the person allowed.
    struct Approval: Equatable, Sendable, Codable {
        let request: Request
        /// The person's instructions for the session, word for word.
        let instructions: String
        let allowedAt: Date
    }

    enum Decision: Equatable, Sendable {
        case allowed(Approval)
        case declined
        /// The assistant stopped waiting before the person answered.
        case abandoned
    }

    /// Why an allowed session ended (plan 34 S).
    enum Ending: String, Codable, Sendable {
        /// No call for the idle time.
        case idle
        /// The person ended it, in Session Logs.
        case byPerson
        /// The person turned external AI agents off.
        case agentsTurnedOff
        /// The person closed its connection, in Connected Assistants (plan 52 C2).
        case closedByPerson
    }

    /// A relay's session, kept across launches.
    struct Kept: Codable, Equatable, Sendable {
        let session: UUID
        /// The relay's fingerprint (`AgentSession.relayFingerprint`), never its secret.
        var relay: String?
        /// The person's answer, while it holds.
        var approval: Approval?
        var lastUsed: Date
        var ended: Ending?
        var endedAt: Date?
    }

    /// Asking now, oldest first: the window shows the first.
    private(set) var pending: [Request] = []
    /// The sessions allowed now, for **End Session**.
    private(set) var allowedSessions: Set<UUID> = []
    /// Told when an allowed session ends, with when: the session's log says so.
    var onEnded: ((_ session: UUID, _ why: Ending, _ at: Date) -> Void)?

    /// Each request's answer awaited, with which ask it is.
    private var waiting: [UUID: (ask: UUID, continuation: CheckedContinuation<Decision, Never>)] = [:]
    private var kept: [UUID: Kept] = [:]
    /// Relays whose session has not been allowed yet: forgotten at quit.
    private var relays: [String: UUID] = [:]
    private let defaults: UserDefaults
    private let file: URL?
    private let now: () -> Date
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "SessionApprovals")

    /// Where the production app keeps them, beside the session logs.
    static var productionFile: URL {
        SessionLogStore.productionDirectory.appendingPathComponent("approvals.json")
    }

    /// `file` nil keeps them in memory only, as tests do.
    init(defaults: UserDefaults = .standard, file: URL? = nil, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.file = file
        self.now = now
        let minutes = defaults.integer(forKey: Self.idleKey)
        self.idleMinutes = Self.idleChoices.contains(minutes) ? minutes : Self.defaultIdleMinutes
        self.instructionsChangedAt = defaults.object(forKey: Self.instructionsChangedKey) as? Date
        load()
    }

    // MARK: - The instructions

    /// A session's instructions are at most this many words.
    static let maxWords = 250

    /// The instructions every window starts from, unless the person set their own.
    /// Two outside connections are allowed by the person's word (2026-11-11): a
    /// data file's link from CADC's DataLink, wherever it leads (SDSS's files are
    /// at sdss.org, TESS's at MAST), and the mirrors recommended for VizieR and
    /// Sesame when CDS is down (plan 58).
    static let builtInInstructions = "Use only Verbinal and its tools for this work: no other apps, and no network connections outside Verbinal, with two exceptions. You may follow a link that CADC's DataLink gives for a data file, even when it leads to another archive, and retrieve the file. You may use the recommended mirrors of VizieR and Sesame. Ask before anything destructive."

    private static let instructionsKey = "verbinal.agent.sessionInstructions"
    private static let instructionsChangedKey = "verbinal.agent.sessionInstructionsChangedAt"

    /// When the person last set their default instructions; nil before
    /// they ever did (plan 36 3.4: the newer of two devices' wins).
    private(set) var instructionsChangedAt: Date?

    /// Whether the person set instructions of their own.
    var hasOwnInstructions: Bool { defaults.string(forKey: Self.instructionsKey) != nil }

    /// The person's default instructions, as set in Settings ▸ AI Agent.
    var defaultInstructions: String {
        get { defaults.string(forKey: Self.instructionsKey) ?? Self.builtInInstructions }
        set {
            // Only a change is dated: the newer of two devices' instructions wins.
            guard Self.normalized(newValue) != defaultInstructions else { return }
            keepInstructions(newValue, changedAt: now())
        }
    }

    /// Keeps `text` as the default instructions, dated `changedAt` — another
    /// device's keeps its own date.
    func keepInstructions(_ text: String, changedAt: Date) {
        let text = Self.normalized(text)
        if text == Self.builtInInstructions {
            defaults.removeObject(forKey: Self.instructionsKey)
        } else {
            defaults.set(text, forKey: Self.instructionsKey)
        }
        instructionsChangedAt = changedAt
        defaults.set(changedAt, forKey: Self.instructionsChangedKey)
    }

    /// `text` as it is kept: trimmed, and the built-in ones for none.
    static func normalized(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? builtInInstructions : trimmed
    }

    static func words(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
    }

    // MARK: - The idle time (plan 34 S)

    /// The choices of Settings ▸ AI Agent ▸ End an idle session after, in minutes.
    static let idleChoices = [15, 60, 240, 720, 1440]
    static let defaultIdleMinutes = 60
    private static let idleKey = "verbinal.agent.sessionIdleMinutes"

    /// An allowed session ends after this many minutes without a call. The person's.
    var idleMinutes: Int {
        didSet {
            guard idleMinutes != oldValue else { return }
            if idleMinutes == Self.defaultIdleMinutes {
                defaults.removeObject(forKey: Self.idleKey)
            } else {
                defaults.set(idleMinutes, forKey: Self.idleKey)
            }
        }
    }

    /// "1 hour": as an assistant is told it.
    nonisolated static func idleText(_ minutes: Int) -> String {
        switch minutes {
        case let m where m % 1440 == 0: m == 1440 ? "1 day" : "\(m / 1440) days"
        case let m where m % 60 == 0: m == 60 ? "1 hour" : "\(m / 60) hours"
        default: "\(minutes) minutes"
        }
    }

    // MARK: - Asking

    /// Whether `session` is allowed. One idle past the time ends here.
    func approval(for session: UUID) -> Approval? {
        guard let entry = kept[session], let approval = entry.approval else { return nil }
        let idleSince = entry.lastUsed.addingTimeInterval(TimeInterval(idleMinutes * 60))
        if now() > idleSince {
            end(session, .idle, at: idleSince)
            return nil
        }
        return approval
    }

    /// A call of `session`'s: whether it is allowed. A call keeps it alive.
    func use(_ session: UUID) -> Bool {
        guard approval(for: session) != nil, let before = kept[session]?.lastUsed else { return false }
        let time = now()
        kept[session]?.lastUsed = time
        // Kept on disk to the minute: often enough for an idle time of 15.
        if time.timeIntervalSince(before) > 60 { save() }
        return true
    }

    /// Why `session`, once allowed, is not now; nil when it never was.
    func endedBecause(_ session: UUID) -> String? {
        guard approval(for: session) == nil, let ending = kept[session]?.ended else { return nil }
        switch ending {
        case .idle: return "Your session ended after \(Self.idleText(idleMinutes)) without a call."
        case .byPerson: return "The person ended your session in Verbinal."
        case .agentsTurnedOff: return "Your session ended when the person turned off external AI agents."
        case .closedByPerson: return "The person closed your connection in Verbinal."
        }
    }

    /// The session the relay of `fingerprint` had, allowed or not; `fresh`,
    /// now the relay's, when it had none.
    func session(forRelay fingerprint: String, fresh: UUID) -> UUID {
        if let known = kept.values.first(where: { $0.relay == fingerprint })?.session ?? relays[fingerprint] {
            return known
        }
        relays[fingerprint] = fresh
        return fresh
    }

    /// Asks the person — waiting as long as the assistant waits. If the
    /// assistant stops waiting, the request is withdrawn and the answer is
    /// `.abandoned`. An allowed session is answered at once.
    func ask(_ request: Request) async -> Decision {
        if use(request.id), let approval = kept[request.id]?.approval { return .allowed(approval) }
        let ask = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                // Already given up: nothing to show the person.
                if Task.isCancelled { return continuation.resume(returning: .abandoned) }
                // A second ask for the same session takes the first one's place.
                waiting[request.id]?.continuation.resume(returning: .abandoned)
                waiting[request.id] = (ask, continuation)
                if let shown = pending.firstIndex(where: { $0.id == request.id }) {
                    pending[shown] = request
                } else {
                    pending.append(request)
                }
            }
        } onCancel: {
            // Only its own: a later ask of the session's is not withdrawn by it.
            Task { @MainActor in
                if self.waiting[request.id]?.ask == ask { self.resolve(request.id, .abandoned) }
            }
        }
    }

    /// The person's answer.
    func allow(_ session: UUID, instructions: String) {
        guard let request = pending.first(where: { $0.id == session }) else { return }
        let text = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        let time = now()
        let approval = Approval(request: request, instructions: text, allowedAt: time)
        guard SessionMachine.next(keptState(of: session), on: .allowed(approval)) != nil else { return }
        let relay = kept[session]?.relay ?? relays.first(where: { $0.value == session })?.key
        relays = relays.filter { $0.value != session }
        kept[session] = Kept(session: session, relay: relay, approval: approval, lastUsed: time)
        allowedSessions.insert(session)
        save()
        resolve(session, .allowed(approval))
    }

    func decline(_ session: UUID) {
        resolve(session, .declined)
    }

    /// Every request waiting: nobody is there to allow them — the app's
    /// window closed.
    func declineAll() {
        pending.map(\.id).forEach(decline)
    }

    private func resolve(_ session: UUID, _ decision: Decision) {
        pending.removeAll { $0.id == session }
        waiting.removeValue(forKey: session)?.continuation.resume(returning: decision)
    }

    // MARK: - An idle end coming (plan 96 tier 4)

    /// How long before its idle end a session is told it is coming: five minutes, a third of the
    /// shortest idle time.
    static let endingWarning: TimeInterval = 300

    /// Each session's last call when it was last told: once a quiet stretch.
    @ObservationIgnored private var warned: [UUID: Date] = [:]

    /// The allowed sessions whose idle end is at most `endingWarning` away, with the seconds left: each
    /// once a quiet stretch, as a call starts another. One already past it ends here.
    func endingSoon() -> [(session: UUID, secondsLeft: Int)] {
        let time = now()
        var soon: [(session: UUID, secondsLeft: Int)] = []
        // In no order: each is told only to its own session.
        for session in allowedSessions {
            guard approval(for: session) != nil, let entry = kept[session], warned[session] != entry.lastUsed else { continue }
            let left = entry.lastUsed.addingTimeInterval(TimeInterval(idleMinutes * 60)).timeIntervalSince(time)
            guard left > 0, left <= Self.endingWarning else { continue }
            warned[session] = entry.lastUsed
            soon.append((session, Int(left.rounded(.up))))
        }
        return soon
    }

    // MARK: - Ending

    /// Ends an allowed session: its next call is refused, saying why, and
    /// `start_session` asks the person again.
    func end(_ session: UUID, _ why: Ending, at time: Date? = nil) {
        let at = time ?? now()
        guard markEnded(session, why, at: at) else { return }
        save()
        onEnded?(session, why, at)
    }

    /// Ends every allowed session.
    func endAll(_ why: Ending) {
        let at = now()
        let ended = allowedSessions.filter { markEnded($0, why, at: at) }
        guard !ended.isEmpty else { return }
        save()
        for session in ended { onEnded?(session, why, at) }
    }

    /// Whether `session` was active and is now ended, not yet saved or told.
    private func markEnded(_ session: UUID, _ why: Ending, at: Date) -> Bool {
        guard SessionMachine.next(keptState(of: session), on: .ended(why)) != nil else { return false }
        kept[session]?.approval = nil
        kept[session]?.ended = why
        kept[session]?.endedAt = at
        allowedSessions.remove(session)
        warned[session] = nil
        return true
    }

    // MARK: - Its state (plan 38)

    /// A session's state: never asked (or declined), asking the person,
    /// allowed, or ended — and why. The one reading of `pending` and what
    /// is kept; `SessionMachine` says which moves it takes.
    enum SessionState: Equatable, Sendable {
        case none, asking
        case active(Approval)
        case ended(Ending)
    }

    /// `session`'s state now; one idle past the time ends here.
    func state(of session: UUID) -> SessionState {
        _ = approval(for: session)
        return keptState(of: session)
    }

    /// The state as kept, without ending an idle one — what `end` and
    /// `allow` ask, so ending never re-enters itself, and what a view reads,
    /// which must not end a session while it draws (plan 52 C).
    func keptState(of session: UUID) -> SessionState {
        if let approval = kept[session]?.approval { return .active(approval) }
        if pending.contains(where: { $0.id == session }) { return .asking }
        if let ending = kept[session]?.ended { return .ended(ending) }
        return .none
    }

    // MARK: - Keeping

    /// A relay's session is kept a day past its end, or its last call: long
    /// enough for a restart, not for ever.
    private static let keptFor: TimeInterval = 24 * 3600

    private func load() {
        guard let file, let data = try? Data(contentsOf: file) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let list = try? decoder.decode([Kept].self, from: data) else {
            Self.logger.error("approvals.json unreadable; starting with none")
            return
        }
        let time = now()
        for entry in list where time.timeIntervalSince(entry.endedAt ?? entry.lastUsed) < Self.keptFor {
            kept[entry.session] = entry
            if entry.approval != nil { allowedSessions.insert(entry.session) }
        }
    }

    private func save() {
        guard let file else { return }
        let time = now()
        let list = kept.values
            .filter { time.timeIntervalSince($0.endedAt ?? $0.lastUsed) < Self.keptFor }
            .sorted { $0.lastUsed < $1.lastUsed }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(list).write(to: file, options: .atomic)
        } catch {
            Self.logger.error("approvals.json not written: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// The bridge's gate and continuity, answered by the approvals (plan 25 M,
/// plan 34 S).
struct SessionApprovalGate: AgentSessionGate, AgentSessionContinuity {
    let approvals: SessionApprovals

    func isOpen(_ session: UUID) async -> Bool {
        await approvals.use(session)
    }

    func isAllowed(_ session: UUID) async -> Bool {
        await approvals.approval(for: session) != nil
    }

    func endedBecause(_ session: UUID) async -> String? {
        await approvals.endedBecause(session)
    }

    func session(forRelay fingerprint: String, fresh: UUID) async -> UUID {
        await approvals.session(forRelay: fingerprint, fresh: fresh)
    }
}

/// How an assistant's session moves (plan 38): asked, it waits on the
/// person — an allowed one is answered at once; allowed, it is active;
/// declined, it is none; an active one ends, and can be asked for again.
enum SessionMachine: StateMachine {
    typealias State = SessionApprovals.SessionState
    enum Event: Sendable {
        case asked
        case allowed(SessionApprovals.Approval)
        case declined
        case ended(SessionApprovals.Ending)
    }

    static func next(_ state: State, on event: Event) -> State? {
        switch (state, event) {
        case (.active, .asked): state
        case (_, .asked): .asking
        case (.asking, .allowed(let approval)): .active(approval)
        case (.asking, .declined): SessionApprovals.SessionState.none
        case (.active, .ended(let why)): .ended(why)
        default: nil
        }
    }
}


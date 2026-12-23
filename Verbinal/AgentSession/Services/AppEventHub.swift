// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// Everything that happens in the app while an assistant is connected,
/// told to each open session's log (plan 23 L2). It hears the request
/// ledger, the change and decision logs, the proposals' event log, the
/// activity bar and the sign-in through the observers each offers — none
/// of them knows it is here — and the MCP bridge through
/// `AgentSessionRecorder`. It is the one place those sources meet the
/// journals (orthogonality).
///
/// Events arrive on the threads they happen on and are taken, in order,
/// off one stream — the bridge's too, so a decision taken during a call is
/// told before the call's end. What the app's sources say is also told to
/// assistants as events (plan 96), through the feed, in the same order.
actor AppEventHub: AgentSessionRecorder {
    /// A session's header, from the app's state when it opens.
    typealias HeaderSource = @Sendable (_ session: UUID, _ client: String) async -> SessionLogHeader

    enum Event: Sendable {
        case request(RequestLedger.Event)
        case change(Change)
        case decision(Decision)
        case proposal(AgentEventEntry)
        case task(TrackedTask)
        case auth(AuthLifecycleController.Event)
        /// The app's other sources (plan 96 tier 4), when it happened, and the work it was part of.
        case happening(AppHappening, at: Date, cause: Cause)
        // The bridge's.
        case opened(UUID, client: String, relay: RelayIdentity?)
        case callBegan(UUID, call: UUID, tool: String)
        case callEnded(UUID, call: UUID, tool: String, traced: AIToolRouter.Traced)
        case closed(UUID)
        /// An entry for one session's log alone: the handshake's (plan 25).
        case note(UUID, SessionLogEntry)
        /// Nothing: every event before it has been told (`settle`).
        case settled
    }

    /// An event, and who waits for it to be told.
    private struct Queued: Sendable {
        let event: Event
        var done: CheckedContinuation<Void, Never>?
    }

    /// The sources, by the observers each offers (interface segregation).
    struct Sources: Sendable {
        var requests: RequestLedger = .shared
        var changes: ChangeLog = .shared
        var decisions: DecisionLog = .shared
        var proposals: Observers<AgentEventEntry>?
        var tasks: Observers<TrackedTask>?
        var auth: Observers<AuthLifecycleController.Event>?
        var happenings: Observers<AppHappening>?
    }

    let store: SessionLogStore
    private let header: HeaderSource
    private(set) var journals: [UUID: SessionJournal] = [:]
    private var clients: [UUID: String] = [:]
    /// Each proposal's summary and session, as its call or decision said: the newest
    /// `rememberedProposals`. Not dropped when one is applied: an applied call ends after that.
    private var proposals: [UUID: (summary: String, session: UUID?)] = [:]
    private var proposalOrder: [UUID] = []
    static let rememberedProposals = 500
    /// Takes the sources' observers back.
    private let unhear: [@Sendable () -> Void]
    private let events: AsyncStream<Queued>.Continuation
    /// Where assistants read the app's events; nil tells none.
    let stream: AgentEventStream?
    private var feed = AgentEventFeed()

    init(store: SessionLogStore = SessionLogStore(), sources: Sources, stream: AgentEventStream? = nil,
         header: @escaping HeaderSource) {
        self.store = store
        self.stream = stream
        self.header = header
        let (stream, continuation) = AsyncStream.makeStream(of: Queued.self)
        self.events = continuation
        var unhear: [@Sendable () -> Void] = []
        func hear<Heard: Sendable>(_ observers: Observers<Heard>?, _ event: @escaping @Sendable (Heard) -> Event) {
            guard let observers else { return }
            let token = observers.observe { continuation.yield(Queued(event: event($0))) }
            unhear.append { observers.stopObserving(token) }
        }
        let requests = sources.requests
        let token = requests.observe { continuation.yield(Queued(event: .request($0))) }
        unhear.append { requests.stopObserving(token) }
        let changes = sources.changes
        hear(changes.observers) { .change($0) }
        hear(sources.decisions.observers) { .decision($0) }
        hear(sources.proposals) { .proposal($0) }
        hear(sources.tasks) { .task($0) }
        hear(sources.auth) { .auth($0) }
        // Heard on the thread it happens on: the work under way is the cause.
        hear(sources.happenings) { .happening($0, at: Date(), cause: .current) }
        self.unhear = unhear
        Task { [weak self] in
            for await queued in stream {
                await self?.handle(queued.event)
                queued.done?.resume()
            }
        }
    }

    /// Lets the sources go, and ends the task that takes the events.
    deinit {
        unhear.forEach { $0() }
        events.finish()
    }

    /// At launch: sessions a quit left open are closed, and old logs go.
    func start() {
        store.closeAbandoned(open: Set(journals.keys))
        store.applyRetention(open: Set(journals.keys))
    }

    func journal(for session: UUID) -> SessionJournal? { journals[session] }
    var openSessions: Set<UUID> { Set(journals.keys) }
    func client(of session: UUID) -> String? { clients[session] }

    // MARK: - The bridge

    func opened(_ session: UUID, client: String, relay: RelayIdentity?) async {
        await submit(.opened(session, client: client, relay: relay))
    }
    func callBegan(_ session: UUID, call: UUID, tool: String) async { await submit(.callBegan(session, call: call, tool: tool)) }
    func callEnded(_ session: UUID, call: UUID, tool: String, traced: AIToolRouter.Traced) async -> Int? {
        await submit(.callEnded(session, call: call, tool: tool, traced: traced))
        return callTokens.removeValue(forKey: call)
    }
    /// Each ended call's token, until its reply takes it.
    private var callTokens: [UUID: Int] = [:]
    func closed(_ session: UUID) async { await submit(.closed(session)) }

    /// Writes `entry` to `session`'s log, in its place among the others.
    func note(_ session: UUID, _ entry: SessionLogEntry) async { await submit(.note(session, entry)) }

    /// Waits until every event before now is told — for tests.
    func settle() async { await submit(.settled) }

    /// Queues `event` and waits until it is told.
    private func submit(_ event: Event) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            events.yield(Queued(event: event, done: done))
        }
    }

    private func open(_ session: UUID, client: String, relay: RelayIdentity?) async {
        // A relay's reconnection continues its session's log (plan 34 S).
        if let open = journals[session] {
            await open.record(SessionLogLine.reconnected(client, session: session, relay: relay))
            return
        }
        // Listed as open before anything waits: its file is there to be read or deleted.
        if let url = store.url(of: session), let journal = SessionJournal(continuing: url, store: store) {
            journals[session] = journal
            clients[session] = client
            await journal.record(SessionLogLine.reconnected(client, session: session, relay: relay))
            return
        }
        var header = await header(session, client)
        header.bridge = relay
        let journal = SessionJournal(header: header, store: store)
        let others = Array(journals.values)
        journals[session] = journal
        clients[session] = client
        await journal.record(SessionLogLine.opened(header))
        for other in others { await other.record(SessionLogLine.assistantArrived(client, session: session)) }
    }

    private func end(_ session: UUID, call: UUID, tool: String, traced: AIToolRouter.Traced) async {
        guard let journal = journals[session] else { return }
        if let proposal = traced.result.proposal { remember(proposal.id, proposal.summary, session) }
        let entry = await journal.record(SessionLogLine.call(tool: tool, call: call, session: session, traced: traced))
        callTokens[call] = entry.token
        await journal.callEnded(call)
    }

    private func close(_ session: UUID) async {
        guard let journal = journals.removeValue(forKey: session) else { return }
        await journal.close(.disconnected)
        let client = clients.removeValue(forKey: session) ?? "an assistant"
        for other in journals.values { await other.record(SessionLogLine.assistantLeft(client, session: session)) }
        store.applyRetention(open: Set(journals.keys))
    }

    // MARK: - Telling the journals

    private func handle(_ event: Event) async {
        switch event {
        case .opened(let session, let client, let relay): await open(session, client: client, relay: relay)
        case .callBegan(let session, let call, let tool):
            feed.called(call, tool)
            await journals[session]?.callBegan(call)
        case .callEnded(let session, let call, let tool, let traced): await end(session, call: call, tool: tool, traced: traced)
        case .closed(let session): await close(session)
        case .note(let session, let entry): await journals[session]?.record(entry)
        case .settled: break
        default:
            if case .decision(let decision) = event, let id = decision.cause.proposal, let subject = decision.subject {
                remember(id, subject, decision.cause.session)
            }
            if let stream {
                for told in feed.occurrences(for: event) {
                    await stream.append(told.name, told.data, session: told.session, at: told.at)
                }
            }
            await tell(event)
        }
    }

    private func remember(_ proposal: UUID, _ summary: String, _ session: UUID?) {
        if proposals.updateValue((summary, session), forKey: proposal) == nil { proposalOrder.append(proposal) }
        if proposalOrder.count > Self.rememberedProposals { proposals[proposalOrder.removeFirst()] = nil }
    }

    private func tell(_ event: Event) async {
        for journal in journals.values {
            let seen = SessionViewpoint(session: journal.session, clients: clients)
            if let entry = await entry(for: event, in: journal, seen: seen) { await journal.record(entry) }
        }
    }

    private func entry(for event: Event, in journal: SessionJournal, seen: SessionViewpoint) async -> SessionLogEntry? {
        switch event {
        case .request(.finished(let record)):
            // A failure: the call it belongs to tells it, while under way.
            guard let outcome = record.outcome, outcome.isFailure, outcome != .cancelled else { return nil }
            if record.cause.session == journal.session, await journal.isInFlight(record.cause.call) { return nil }
            return SessionLogLine.request(record, seen: seen)
        case .request(.serviceFailing(let service, let last)):
            return SessionLogLine.serviceFailing(service, last)
        case .request(.serviceRecovered(let service, let record)):
            return SessionLogLine.serviceRecovered(service, record)
        case .request(.started):
            return nil
        case .change(let change):
            return SessionLogLine.action(change, seen: seen)
        case .decision(let decision):
            return SessionLogLine.decision(decision, seen: seen)
        case .proposal(let event):
            let known = event.event.proposalID.flatMap { proposals[$0] }
            return SessionLogLine.proposal(event, subject: known?.summary, ours: known?.session == journal.session)
        case .task(let task):
            return SessionLogLine.task(task, seen: seen)
        case .auth(.signedIn(let username)):
            return SessionLogLine.signedIn(username)
        case .auth(.signedOut):
            return SessionLogLine.signedOut()
        case .happening, .opened, .callBegan, .callEnded, .closed, .note, .settled:
            // What the other sources tell is for listeners: the log has the calls and changes behind it.
            return nil
        }
    }
}

extension AgentEvent {
    /// The proposal it is about.
    var proposalID: UUID? {
        switch self {
        case .proposalArrived(let id, _, _), .proposalApplied(let id, _, _), .proposalRejected(let id, _),
             .proposalWithdrawn(let id, _), .proposalFailed(let id, _), .proposalExpired(let id, _):
            id
        case .hintsDismissed:
            nil
        }
    }
}

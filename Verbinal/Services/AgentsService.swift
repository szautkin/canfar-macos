// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import AppKit
#endif
import Foundation
import Observation
import os.log
import VerbinalKit
import MCPCore

/// Owns the lifecycle of the in-process MCP server.
///
/// Responsibilities:
///   * Start and stop a `SocketServer` (AF_UNIX, App Support container).
///   * Publish the listener path through `SocketSidecar` so the
///     `canfar-mcp` helper can find us at any time.
///   * Spawn one `MCPBridgeService` per accepted connection, each with
///     its own per-connection budget but a *shared* proposal store —
///     the strip UI shows all pending agents' proposals.
///   * Hold a `CapturingAuditSink` so the Settings UI can display
///     recent audit entries.
///
/// State surface (`@Observable`):
///   * `isEnabled`   — user toggle, persisted in UserDefaults.
///   * `isRunning`   — whether the listener is currently up.
///   * `connectionCount` — for the Settings status line.
///
/// Tools land in P4 by appending to `tools` before the first start.
/// Once started, the router is fixed for the lifetime of the listener.
@Observable
@MainActor
final class AgentsService {
    // MARK: - Public flags

    /// User-controlled toggle — defaults to *off* so an MCP client can
    /// only reach the app when the user explicitly opts in.
    var isEnabled: Bool {
        didSet {
            guard oldValue != isEnabled else { return }
            defaults.set(isEnabled, forKey: Self.userDefaultsKey)
            changes.done("change_setting", "Allow external AI agents to \(isEnabled ? "on" : "off")")
            applyToggle()
        }
    }

    /// When `true`, write proposals from connected agents auto-apply
    /// without requiring a strip click — the agent gets a synchronous
    /// success result instead of a "queued" placeholder. Defaults to
    /// `true` once `isEnabled` is on, on the philosophy that opting in
    /// to MCP at all is the trust signal; the user can dial it back
    /// here if they want strip-confirmed writes again. Persisted.
    var autoApplyWrites: Bool {
        get { permissions != .askForEverything }
        set { permissions = .migrating(autoApplyOn: newValue) }
    }

    /// What an assistant may do without asking, kind by kind (plan 30 A):
    /// what the person allows applies at once, the rest waits in Pending.
    /// Persisted; the old Auto-apply switch reads and sets it above.
    var permissions: ChangePermissions {
        didSet {
            guard oldValue != permissions else { return }
            if let data = try? JSONEncoder().encode(permissions) {
                defaults.set(data, forKey: Self.permissionsKey)
            }
            // It decides whether an assistant's changes wait for the person
            // (plan 23 C): each kind that changed, by its name.
            for kind in ChangeKind.allCases where oldValue.allows(kind) != permissions.allows(kind) {
                changes.done("change_setting", "\(kind.title): \(permissions.allows(kind) ? "allowed" : "ask me")")
            }
        }
    }

    /// Which kind a proposal is by what it acts on — what an assistant made,
    /// an upload over a file (plan 30 A6). Set where that can be looked up
    /// (macOS); without it, its tool's kind.
    var kindResolver: (@MainActor (PendingProposal) async -> ChangeKind)?
    /// Told when an assistant's change has applied, with what it answered.
    var onApplied: (@MainActor (PendingProposal, Data?) -> Void)?
    /// Each proposal's kind as resolved when it was decided.
    var resolvedKinds: [UUID: ChangeKind] = [:]
    /// Proposals whose apply failed: applied again, each is a retry, and a
    /// launch looks first for what the failed one may have made (plan 30 W4).
    var failedBefore: Set<UUID> = []

    /// A proposal's kind: as resolved when decided, else its tool's.
    func kind(of proposal: PendingProposal) -> ChangeKind {
        resolvedKinds[proposal.id] ?? ChangeCatalog.kind(of: proposal)
    }

    /// A call still working past its answer, on the activity bar until it ends (plan 30 L),
    /// timed from when it was made: begun at 45 s, it read 74 s of 120 (plan 74 S-4).
    nonisolated static let carryOn: @Sendable (String, String, Date) async -> (@Sendable (String?) async -> Void) = { tool, _, called in
        let task = await MainActor.run {
            TaskRegistry.shared.begin(.answer, String(localized: "Answering \(tool) for an assistant"), started: called)
        }
        // How it ended, in its own words: "the CADC archive search did not answer in time…".
        return { failure in
            await MainActor.run {
                if let failure { task.fail(failure) } else { task.succeed() }
            }
        }
    }

    func resolveKind(_ proposal: PendingProposal) async -> ChangeKind {
        let kind = await kindResolver?(proposal) ?? ChangeCatalog.kind(of: proposal)
        resolvedKinds[proposal.id] = kind
        return kind
    }

    /// The closing sentence of a proposing tool's description: its kind, and
    /// what the person's setting does with it now.
    func toolRule(_ tool: String) -> String? {
        ChangeCatalog.toolRule(tool, permissions: permissions)
    }

    /// When `true`, after an auto-applied write the app navigates the
    /// user's window to the section where the change is visible (saved
    /// queries → Search, observation notes / downloads → Research,
    /// VOSpace edits → Storage, sessions → Portal). Default ON so the
    /// user always sees motion when the agent does work; turn off to
    /// stay focused. Independent of the agent's explicit
    /// `navigate_to` tool, which always works.
    var followAgentActivity: Bool {
        didSet {
            guard oldValue != followAgentActivity else { return }
            defaults.set(followAgentActivity, forKey: Self.followActivityKey)
            changes.done("change_setting", "Follow the assistant's activity to \(followAgentActivity ? "on" : "off")")
        }
    }

    /// Closure the host wires so the auto-apply path can drive
    /// navigation. Optional because pre-bootstrap (and in tests) there
    /// may be no UI to drive. Set by AppState during initialize().
    var navigator: (@Sendable (AppMode) async -> Void)?

    /// AI Guide hook the host wires so `tools/list`/`tools/call` reflect the
    /// user's description overrides + guide tools. Optional (nil in tests / on
    /// iOS). Set by AppState during initialize(), before the listener starts.
    var aiGuideResolver: AIGuideResolver?

    /// What else the tool list is made from (AppState's AI Guide), watched
    /// with the permissions: each connection then looks whether its list
    /// changed, and tells its assistant (plan 96 tier 0).
    @ObservationIgnored var toolInputs: (@MainActor () -> Void)? {
        didSet { connections.watchTools { [weak self] in _ = self?.permissions; self?.toolInputs?() } }
    }

    /// Off, listening, or failed (plan 38; AgentsService+ServerState).
    private(set) var serverState: ServerState = .off
    private(set) var connectionCount: Int = 0
    /// Snapshot of pending proposals for SwiftUI binding. Refreshed
    /// after each enqueue/apply/reject so the strip stays current.
    /// Written only by AgentsService+Proposals, as the two below are.
    var pendingProposals: [PendingProposal] = []
    /// Why the last apply of a pending proposal failed, by id.
    var applyFailures: [UUID: String] = [:]
    /// Proposals being applied now — by the strip, auto-apply, or a
    /// background job — so the strip shows them as applying, not "Apply".
    var applyingIDs: Set<UUID> = []
    /// The refresh under way; the next one waits for it, so none publishes
    /// an older list over a newer one, or records an expiry twice.
    @ObservationIgnored var refreshing: Task<Void, Never>?
    /// Applies that outlived their call, for `get_job_status`.
    let applyJobs = ApplyJobRegistry()

    /// Path published to the sidecar; nil when not running. Surfaced for
    /// diagnostics in Settings.
    private(set) var socketPath: String?

    // MARK: - Wiring

    private let identity: MCPBridgeService.ServerIdentity
    private let auditSink: CapturingAuditSink
    let proposals: any ProposalStore
    /// The proposals' lifecycle and dismissed hints, shared across all
    /// connections: the session log's hub hears it, and tells the event
    /// stream. In-memory; not for the user-facing UI.
    let eventLog: EventLog
    /// Everything that happens in the app, as assistants are told it (plan 96): the session log's hub feeds it.
    let eventStream = AgentEventStream()
    /// User-facing persistent breadcrumb of agent activity. Distinct
    /// from `eventLog`: this survives app restarts and is what the
    /// toolbar wand popover, per-row badges, and "what did the agent
    /// do recently" surfaces all read from.
    let activityStore = AgentActivityStore()
    /// Transient live feed for the top-of-window agent-activity snackbar.
    /// Fed by a push audit sink on every dispatch (reads included);
    /// distinct from `activityStore` (persistent, writes only).
    let liveActivity = AgentLiveActivity()
    /// A sound when an agent starts using the app, and one when it stops.
    let sounds = AgentSounds()
    private let logger = Logger(subsystem: "com.codebg.Verbinal.agent", category: "service")

    /// Tools registered with the router. Mutate before the first
    /// `start()` — once the listener is up, the router is captured.
    private(set) var tools: [any AITool] = []

    /// Appliers map proposal `kind` → handler invoked when the user
    /// clicks Apply in the strip. Register before tools start producing
    /// proposals; safe to register at any time.
    let applierRegistry = ProposalApplierRegistry()
    /// Where an applied change is recorded (plan 23 C).
    let changes: ChangeLog = .shared
    /// Where each connected assistant's session log is kept (plan 23 L2);
    /// the app sets it before the server starts.
    var sessionRecorder: (any AgentSessionRecorder)?
    /// Whether the person has allowed a connection's session (plan 25); nil
    /// lets every call through.
    var sessionGate: (any AgentSessionGate)?
    /// Which session a relay's reconnection continues (plan 34 S).
    var sessionContinuity: (any AgentSessionContinuity)?
    /// Told when the person turns external AI agents off: their sessions end.
    var onTurnedOff: (@MainActor () -> Void)?

    private var server: SocketServer?
    /// Set only in `init`, read only in `deinit`.
    @ObservationIgnored nonisolated(unsafe) private var quitObserver: (any NSObjectProtocol)?
    /// Where `Verbinal mcp` finds the server, kept true (plan 36 2.2, 2.3).
    private let sidecar = SidecarKeeper()
    private var serverLoopTask: Task<Void, Never>?
    private(set) var router: AIToolRouter?
    /// Which listener a connection belongs to, so one closing after a restart
    /// is not counted off the new one.
    private var serverGeneration = 0
    /// One poller while any connection is served.
    private var poller: Task<Void, Never>?
    /// The appliers being registered; an apply waits for them.
    @ObservationIgnored var registering: Task<Void, Never>?
    /// In-flight agent connections. Each is served on its own task (see
    /// `serveConcurrently`) so one long-lived client can't starve the others.
    let connections = AgentConnectionRoster()

    // MARK: - Init

    private static let userDefaultsKey = "com.codebg.Verbinal.agents.allowExternalAgents"
    private static let autoApplyKey = "com.codebg.Verbinal.agents.autoApplyWrites"
    private static let permissionsKey = "com.codebg.Verbinal.agents.changePermissions"
    private static let followActivityKey = "com.codebg.Verbinal.agents.followAgentActivity"

    /// Who answers, and what every assistant is told first (plan 25 W).
    nonisolated static let serverIdentity = MCPBridgeService.ServerIdentity(
        name: "Verbinal",
        version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0",
        instructions: AgentSession.instructions + " Then call `describe_app` for the tool surface and the autonomy model. Call `get_current_view` to see the user's current screen and `autoApplyEnabled` — it tells you whether your writes apply immediately or queue for the user to review in the strip. Give every write a `why`. When something is slow or failed, read the reply's `timing` block, then `explain_log_entry` with its `logToken`, then `get_session_log` (its `now` says what is happening)."
    )

    /// Where the person's settings are kept; a test's own, so it never reads
    /// or writes the person's (plan 95 tier 3).
    private let defaults: UserDefaults

    init(
        identity: MCPBridgeService.ServerIdentity = AgentsService.serverIdentity,
        proposals injected: (any ProposalStore)? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.defaults = defaults
        self.identity = identity
        self.auditSink = CapturingAuditSink(capacity: 1000)
        // Build the event log first so the proposal store can fan-out
        // arrivals/applications/rejections/withdrawals to it.
        let log = EventLog()
        self.eventLog = log
        let journal = DiskPersistence<ProposalJournal>(
            subdirectory: "Verbinal",
            fileName: "pending_proposals.json",
            logger: Logger(subsystem: "com.codebg.Verbinal.agent", category: "proposals")
        )
        // A test hands in its own store, so it never reads or writes the person's.
        self.proposals = injected ?? InMemoryProposalStore(eventLog: log, journal: journal)
        self.isEnabled = defaults.bool(forKey: Self.userDefaultsKey)
        // First-launch default for the autonomy toggle: ON. Subsequent
        // launches honour whatever the user last set. UserDefaults
        // returns false for missing bools, so we register a default.
        defaults.register(defaults: [
            Self.autoApplyKey: true,
            Self.followActivityKey: true
        ])
        self.permissions = Self.storedPermissions(in: defaults)
        self.followAgentActivity = defaults.bool(forKey: Self.followActivityKey)
        #if os(macOS)
        // Quitting stops the listener, so its socket goes with it (plan 52 B);
        // sessions continue at the next launch (plan 34 S).
        quitObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                                              object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopServer() }
        }
        #endif
    }

    deinit {
        if let quitObserver { NotificationCenter.default.removeObserver(quitObserver) }
    }

    /// The person's choices; before there were any, the old switch's. Choices
    /// that are there and cannot be read ask for everything: they may have
    /// been stricter than the defaults.
    private static func storedPermissions(in defaults: UserDefaults) -> ChangePermissions {
        guard defaults.object(forKey: permissionsKey) != nil else {
            return .migrating(autoApplyOn: defaults.bool(forKey: autoApplyKey))
        }
        do {
            return try JSONDecoder().decode(ChangePermissions.self, from: defaults.data(forKey: permissionsKey) ?? Data())
        } catch {
            Logger(subsystem: "com.codebg.Verbinal.agent", category: "service")
                .error("stored permissions unreadable, asking for everything: \(error.localizedDescription, privacy: .public)")
            return .askForEverything
        }
    }

    // MARK: - Tool registration

    /// Register tools. Idempotent for identical tool sets but discards
    /// duplicates by name (the router preconditions on duplicate names,
    /// so we filter here for nicer diagnostics).
    func register(tools newTools: [any AITool]) {
        var byName: [String: any AITool] = Dictionary(
            uniqueKeysWithValues: tools.map { ($0.name, $0) }
        )
        for tool in newTools where byName[tool.name] == nil {
            byName[tool.name] = tool
        }
        self.tools = byName.values.sorted(by: { $0.name < $1.name })
    }

    /// Register one or more proposal appliers. Safe at any time.
    func register(appliers: [any ProposalApplier]) {
        let earlier = registering
        registering = Task { [applierRegistry] in
            await earlier?.value
            await applierRegistry.register(appliers)
        }
    }

    // MARK: - Audit

    /// Snapshot recent audit entries for the Settings audit viewer.
    func recentAuditEntries(limit: Int = 50) -> [AuditEntry] {
        let all = auditSink.snapshot()
        return Array(all.suffix(limit))
    }

    // MARK: - Lifecycle

    /// A unit-test host never serves (plan 36 1.1): it is Verbinal itself,
    /// unsandboxed, with its own preferences, and its server rewrote the real
    /// app's sidecar, so a running Verbinal answered "not running".
    nonisolated static var isTestHost: Bool { ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil }

    private func applyToggle() {
        if isEnabled {
            startServer()
        } else {
            // Off is off: every relay is told, and ends (plan 52 C3).
            stopServer(telling: "The person turned off external AI agents in Verbinal.")
            onTurnedOff?()
        }
    }

    /// Closes the connection serving `session` (plan 52 C2): its relay is
    /// told why, answers what it holds and exits, so its client sees its
    /// server end. A relay older than plan 52 is only disconnected.
    func closeConnection(serving session: UUID, telling reason: String) async {
        await connections.close(serving: session, telling: reason)
    }

    /// Diagnostics' Restart: a new listener, the same sessions. Each relay
    /// finds the new socket by itself (plan 52).
    func restartServer() {
        guard isEnabled else { return }
        stopServer()
        startServer()
    }

    /// Apply persisted state at app launch. Call once after init from
    /// the AppState bootstrap.
    func bootstrap() {
        Task { await refreshPending() }
        if isEnabled { startServer() }
    }

    /// The tool list as agents see it (`tools/list`): empty until the
    /// server has started. The tool-map tools read this.
    func publishedTools() async -> [ToolDefinitionWire] {
        guard let router else { return [] }
        return await PublishedManifest.tools(router: router, aiGuide: aiGuideResolver, rule: { [weak self] tool, _ in
            await self?.toolRule(tool)
        })
    }

    private func startServer() {
        guard !isRunning, !Self.isTestHost else { return }

        // Build the router *now* (so any pending tool registration is
        // captured). Audit entries fan out to our capturing sink AND
        // the os.log sink for system-wide visibility.
        let multiSink = MultiplexAuditSink(sinks: [auditSink, LoggingAuditSink()])
        // Live snackbar feed: the router pulses at dispatch START for
        // every external agent call (reads included) — Windows
        // `onAgentDispatchStart` parity — so the banner is up while a
        // slow call runs instead of only flashing after it completes.
        // The router fires this only for `.external` origins; hop to
        // the main actor to update the @Observable feed.
        let liveActivity = self.liveActivity
        let sounds = self.sounds
        let onDispatchStart: @Sendable (String, String) -> Void = { tool, label in
            Task { @MainActor in
                liveActivity.record(originLabel: label, toolName: tool)
                sounds.agentCalled()
            }
        }
        let hook = autoApplyHook()
        let router = AIToolRouter(tools: tools, auditSink: multiSink,
                                  autoApplyHook: hook, onDispatchStart: onDispatchStart,
                                  applyJobs: applyJobs,
                                  onCarryOn: Self.carryOn)
        self.router = router

        // What quits and crashes left, which every waiting relay would try (plan 52 B).
        let removed = SocketSidecar.removeDeadSockets()
        if removed > 0 { logger.notice("removed \(removed) leftover sockets") }
        // A fresh socket per instance (its PID): a crashed run's file confuses no one.
        let path = SocketSidecar.suggestedSocketPath()
        let server = SocketServer(socketPath: path)
        do {
            try server.start()
        } catch {
            logger.error("listener start failed: \(error.localizedDescription, privacy: .public)")
            self.serverState = .failed(Problem(.other, "Listener start failed: \(error.localizedDescription)"))
            return
        }
        self.server = server
        self.socketPath = path
        var warning: Problem?
        do {
            try sidecar.serving(at: path)
        } catch {
            logger.error("sidecar write failed: \(error.localizedDescription, privacy: .public)")
            // Server is up but helper won't find us — surface, don't fail.
            warning = Problem(.other, "Sidecar write failed: \(error.localizedDescription)")
        }
        self.serverState = .listening(warning: warning)
        self.connectionCount = 0

        // Accept loop: pull each connection off the stream and serve it on
        // its OWN task. Serving MUST NOT block the accept loop —
        // `serve(on:)` runs for the entire lifetime of a connection, and
        // MCP clients (Claude Desktop especially) hold an idle connection
        // open for the whole session. Awaiting `handle` serially here meant
        // the *first* connection monopolised the only consumer slot and
        // every later connection (Claude Code, a second client, or a stale
        // prior connection) was accepted but never serviced — the root
        // cause of "Verbinal never shows up as an MCP server".
        serverLoopTask = Task { [weak self] in
            guard let stream = self?.server?.connections else { return }
            for await transport in stream {
                guard let self = self else { break }
                self.serveConcurrently(transport)
            }
        }

        logger.notice("agents service started at \(path, privacy: .public)")
    }

    /// Stops listening and closes every connection — each relay told why,
    /// when there is a reason; without one, relays wait for the next server.
    private func stopServer(telling reason: String? = nil) {
        guard isRunning else { return }
        serverLoopTask?.cancel()
        serverLoopTask = nil
        server?.stop()
        server = nil
        router = nil
        serverGeneration += 1
        stopPolling()
        // Close any in-flight agent connections so their serve loops end
        // now instead of lingering until each client happens to hang up.
        connections.closeAll(telling: reason)
        sidecar.stopped()
        socketPath = nil
        serverState = .off
        connectionCount = 0
        logger.notice("agents service stopped")
    }

    // MARK: - Per-connection handler

    /// Serve one accepted connection on a dedicated task so concurrent
    /// clients are independent. The connection is on the roster for the
    /// duration so a shutdown can close it. See the accept loop in
    /// `startServer` for why serial serving was the MCP-server bug.
    private func serveConcurrently(_ transport: SocketTransport) {
        let token = connections.add(transport)
        Task { [weak self] in
            await self?.handle(connection: transport, token: token)
            self?.connections.remove(token)
        }
    }

    private func handle(connection transport: SocketTransport, token: UUID) async {
        guard let router = router else { return }
        let generation = serverGeneration
        connectionCount += 1
        startPolling()
        defer {
            if generation == serverGeneration {
                connectionCount -= 1
                if connectionCount == 0 { stopPolling() }
            }
        }

        // Each connection gets its own bridge + budget. Proposal store is
        // shared so the strip surfaces every agent's pending writes.
        let bridge = MCPBridgeService(
            router: router,
            identity: identity,
            services: .init(
                proposals: proposals,
                budget: ProposalBudget(),
                events: Self.eventCatalogue.map { MCPBridgeService.EventsOffer(stream: eventStream, catalogue: $0) },
                recorder: sessionRecorder,
                gate: sessionGate,
                continuity: sessionContinuity
            ),
            approval: .allowAll,  // P3 minimum: gate is the toggle. P8 adds per-client approval.
            aiGuide: aiGuideResolver,
            toolRule: { [weak self] tool, _ in await self?.toolRule(tool) }
        )
        connections.attach(bridge, to: token)

        await bridge.serve(on: transport)
        await transport.close()
        await refreshPending()
    }

    /// Keeps the strip current while assistants are connected: what they
    /// propose, and what expires, reaches the store without telling the app.
    /// Coarse (1 s) but trivial.
    private func startPolling() {
        guard poller == nil else { return }
        poller = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
                await self?.refreshPending()
            }
        }
    }

    private func stopPolling() {
        poller?.cancel()
        poller = nil
    }
}

/// Fan-out audit sink that delivers each entry to multiple downstream
/// sinks. Lets the service expose entries to the Settings UI *and* to
/// `os.log` simultaneously.
private struct MultiplexAuditSink: AuditSink {
    let sinks: [any AuditSink]

    func record(_ entry: AuditEntry) {
        for sink in sinks { sink.record(entry) }
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os
import VerbinalKit

/// The sessions remote compute needs from the platform.
protocol ComputeSessions: Sendable {
    func getSessions() async throws -> [Session]
    func getSessionEvents(id: String) async throws -> String
    func launchSession(_ params: SessionLaunchParams) async throws -> String?
    func deleteSession(id: String) async throws
}

/// The files remote compute needs in the person's home on /arc.
protocol ComputeFiles: Sendable {
    func uploadFile(username: String, remotePath: String, fileURL: URL) async throws
    /// Makes the folder at `path` and its parents, those not there.
    func ensureFolder(username: String, path: String) async throws
    /// The file's first `maxBytes`, or nil when it is not there (404).
    func readFile(username: String, path: String, maxBytes: Int) async throws -> Data?
    /// Removes the folder at `path` and what it holds: only one Verbinal
    /// made for itself (an analysis run's scratch, D4).
    func removeFolder(username: String, path: String) async throws
}

/// The names of a folder's folders in the person's home; nil when the
/// folder is not there (plan 55 2.9.4: the analysis package's versions).
protocol ComputeFolderListing: Sendable {
    func folderNames(username: String, path: String) async throws -> [String]?
}

/// When a folder in the person's home last changed — an entry added or
/// removed — nil when it is not there (plan 55: the user site's fingerprint,
/// read through storage, with no session needed).
protocol ComputeFolderChanges: Sendable {
    func folderChanged(username: String, path: String) async throws -> Date?
}

extension SessionService: ComputeSessions {}

extension VOSpaceBrowserService: ComputeFolderChanges {
    func folderChanged(username: String, path: String) async throws -> Date? {
        guard let node = try await node(username: username, path: path) else { return nil }
        return node.lastModified ?? .distantPast
    }
}

extension VOSpaceBrowserService: ComputeFolderListing {
    func folderNames(username: String, path: String) async throws -> [String]? {
        do {
            return try await listNodes(username: username, path: path).filter { $0.type == .container }.map(\.name)
        } catch NetworkError.httpError(404, _) {
            return nil
        }
    }
}

extension VOSpaceBrowserService: ComputeFiles {
    func readFile(username: String, path: String, maxBytes: Int) async throws -> Data? {
        do {
            return try await fetchBytes(username: username, path: path, offset: 0, maxBytes: maxBytes).data
        } catch NetworkError.httpError(404, _) {
            return nil
        }
    }

    func removeFolder(username: String, path: String) async throws {
        _ = try await deleteNode(username: username, path: path, recursive: true)
    }
}

enum RemoteComputeError: LocalizedError, Equatable {
    case signedOut
    case notSetUp
    /// The session cannot start, and why.
    case notReady(String)
    /// The session runs an image on which Verbinal's runner does not answer:
    /// what is sent waits in the inbox for good (plan 62). Said with its image.
    case noRunner(String)

    var errorDescription: String? {
        switch self {
        case .signedOut: return String(localized: "Sign in to CANFAR to use remote compute.")
        case .notSetUp: return String(localized: "No compute image is set — choose one in Settings ▸ AI Compute.")
        case .notReady(let why), .noRunner(let why): return why
        }
    }
}

/// Code run on a warm `contributed` session through the /arc file drop
/// (`RunCodeContract`): reuse — or launch, without waiting for Running —
/// the one session named `verbinal-compute`, put the request in its inbox,
/// and read the result from its out folder. The Remote Compute screen and
/// the assistant's tools do all of it through here, so they agree.
///
/// Every run is remembered with who sent it (`runs`) and watched until
/// its result arrives or it cannot still be going, so the history settles
/// whether or not anybody asks for the output.
@Observable
@MainActor
final class RemoteComputeService {
    nonisolated private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "RemoteCompute")

    /// What a session is launched from and at.
    struct Configuration: Equatable, Sendable {
        var image: String
        var cores: Int
        var ram: Int

        var isConfigured: Bool { !image.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    let runs: ComputeRunStore
    /// The images sessions have run on, to go back to one.
    let images: ComputeImageHistory
    private let sessions: any ComputeSessions
    private let files: any ComputeFiles
    private let username: @MainActor () -> String
    private let configuration: @MainActor () -> Configuration
    private let registryAuth: @MainActor () -> (username: String, secret: String)?
    private let pollInterval: Duration
    /// How long past a run's own timeout to wait before calling it lost: a
    /// cold session takes a minute or two, and only then picks the request up.
    private let startupAllowance: TimeInterval
    private let tasks: TaskRegistry
    /// Where each run sent is recorded (plan 23 C); the session it needs is
    /// recorded where sessions are launched.
    private let changes: ChangeLog
    @ObservationIgnored private var watchers: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var resuming = false
    /// How often watching was stopped: a resume under way across a stop watches nothing more.
    @ObservationIgnored private var stops = 0
    /// The launch under way, waited for rather than launched beside; and how many have ended,
    /// for one asked while the platform was not yet listing it.
    @ObservationIgnored private var launching: Task<Void, any Error>?
    @ObservationIgnored private var launches = 0
    /// Whose run folders are known to be there, this app run (plan 36 2.9).
    @ObservationIgnored private var treeReady: Set<String> = []
    /// Counts the sessions started or stopped here, whoever asked — the
    /// screen or an assistant's tool — so the screen re-reads at once
    /// (handout 31: Start stayed enabled after an assistant started one).
    private(set) var sessionChanges = 0

    init(runs: ComputeRunStore,
         images: ComputeImageHistory? = nil,
         sessions: any ComputeSessions,
         files: any ComputeFiles,
         username: @escaping @MainActor () -> String,
         configuration: @escaping @MainActor () -> Configuration,
         registryAuth: @escaping @MainActor () -> (username: String, secret: String)?,
         pollInterval: Duration = .seconds(5),
         startupAllowance: TimeInterval = 5 * 60,
         tasks: TaskRegistry = .shared,
         changes: ChangeLog = .shared) {
        self.tasks = tasks
        self.changes = changes
        self.runs = runs
        self.images = images ?? ComputeImageHistory(persistence: nil)
        self.sessions = sessions
        self.files = files
        self.username = username
        self.configuration = configuration
        self.registryAuth = registryAuth
        self.pollInterval = pollInterval
        self.startupAllowance = startupAllowance
    }

    var isSignedIn: Bool { !username().isEmpty }
    var current: Configuration { configuration() }

    /// The runs of the account signed in, newest first: another's code is not this one's to see,
    /// and its result is in its own storage.
    var history: [ComputeRun] { runs.runs.filter(belongs) }
    func run(_ id: String) -> ComputeRun? { runs.find(id).flatMap { belongs($0) ? $0 : nil } }

    private func belongs(_ run: ComputeRun) -> Bool {
        run.account == nil || !isSignedIn || run.account == username()
    }

    // MARK: - Where it stands

    /// The compute session whatever its state — a failed or terminating one
    /// too, since the screen must say so; a live one wins over a dead one.
    func currentSession() async throws -> Session? {
        let ours = try await sessions.getSessions().filter(Self.isComputeSession)
        return ours.first { RunCodeContract.isLive($0.status) } ?? ours.first
    }

    /// The one answer the screen and `get_compute_state` both give. The
    /// session is looked for whether or not an image is set here.
    func snapshot() async throws -> ComputeSnapshot {
        let config = configuration()
        let session = isSignedIn ? try await currentSession() : nil
        let state = ComputeState(configured: config.isConfigured, sessionStatus: session?.status)
        if state == .starting, let session, let why = await notReady(session) {
            return ComputeSnapshot(state: .notReady, session: session, configuration: config, problem: why)
        }
        return ComputeSnapshot(state: state, session: session, configuration: config, runner: await runner(on: session))
    }

    /// Whether Verbinal's runner answers on `session`, from its heartbeat;
    /// unknown with no live session, or when the heartbeat cannot be read.
    func runner(on session: Session?) async -> ComputeRunner {
        guard let session, RunCodeContract.isLive(session.status), isSignedIn else { return .unknown }
        let user = username()
        do {
            let data = try await files.readFile(username: user, path: ComputeRunner.statusPath, maxBytes: 64 * 1024)
            let status = data.flatMap(ComputeRunner.Status.read)
            let runner = ComputeRunner(session: session, status: status, user: user)
            // A heartbeat there but not whole is a write on its way, not a runner gone.
            return data != nil && status == nil && runner == .silent ? .unknown : runner
        } catch {
            return .unknown
        }
    }

    /// Why a starting session cannot start, from its platform events; nil
    /// while it may still start, or its events cannot be read.
    private func notReady(_ session: Session) async -> String? {
        guard let events = try? await sessions.getSessionEvents(id: session.id) else { return nil }
        return ComputeState.notReadyReason(events: events, image: session.containerImage)
    }

    // MARK: - The session

    /// Reuses the running or starting session, or launches one from
    /// `launch` (the Settings when nil) without waiting for it. Returns
    /// which, with the size a kept session has.
    @discardableResult
    func ensureSession(_ launch: Configuration? = nil) async throws -> ComputeStart {
        let asked = launch ?? configuration()
        guard let kept = try await reuseOrLaunch(launch) else {
            return .launched(cores: RunCodeContract.clampCores(asked.cores), ram: RunCodeContract.clampRam(asked.ram))
        }
        let drift = ComputeDrift(session: kept, configuration: asked)
        return ComputeState(configured: true, sessionStatus: kept.status) == .starting
            ? .reusedStarting(cores: kept.cpuAllocated, memory: kept.memoryAllocated, drift: drift)
            : .reused(cores: kept.cpuAllocated, memory: kept.memoryAllocated, drift: drift)
    }

    /// The image the next run goes to: the live session's, which it keeps
    /// until it is stopped, else the one a launch would start (the Settings'
    /// when `launch` is nil). What a check found is about this image — seen
    /// live, 2026-11-10: a check on the session's image was kept as the
    /// Settings' other one's.
    func imageForNextRun(_ launch: Configuration? = nil) async -> String {
        let running = (try? await warmSession())?.containerImage.trimmingCharacters(in: .whitespaces) ?? ""
        return running.isEmpty ? (launch ?? configuration()).image : running
    }

    /// The live session reused, or nil when one was launched from `launch`
    /// (the Settings when nil).
    private func reuseOrLaunch(_ launch: Configuration?) async throws -> Session? {
        let config = launch ?? configuration()
        guard config.isConfigured else { throw RemoteComputeError.notSetUp }
        let user = try signedInUser()
        let launchesBefore = launches
        if let live = try await warmSession() {
            // Code dropped in the inbox of a session that cannot start would never run.
            if ComputeState(configured: true, sessionStatus: live.status) == .starting, let why = await notReady(live) {
                throw RemoteComputeError.notReady(why)
            }
            // Nor in one on which no runner answers: it would wait there for good (plan 62).
            let runner = await runner(on: live)
            if runner == .silent { throw RemoteComputeError.noRunner(runner.said(image: live.containerImage)) }
            return live
        }
        // Two askers at once start one session between them.
        if let launching {
            try await launching.value
            return nil
        }
        guard launches == launchesBefore else { return nil }
        let credentials = registryAuth()
        let task = Task { [sessions] in
            // A failed one keeps the name until it is deleted: a new one replaces it.
            await Self.clearFailed(sessions)
            _ = try await sessions.launchSession(SessionLaunchParams(
                type: RunCodeContract.sessionType, name: RunCodeContract.sessionName, image: config.image,
                cores: RunCodeContract.clampCores(config.cores), ram: RunCodeContract.clampRam(config.ram), gpus: 0,
                cmd: nil, registryUsername: credentials?.username, registrySecret: credentials?.secret))
        }
        launching = task
        defer { launching = nil }
        try await task.value
        launches += 1
        sessionChanges += 1
        await ensureTree(user)
        return nil
    }

    /// Deletes the running or starting session, and every compute session
    /// that has ended; false when there is none. An expired session, which
    /// CANFAR lists as Failed until it is deleted, stayed: Stop deleted only
    /// a live one (QA 79 X2, the person 2026-11-21).
    /// `endedOnly` leaves a live session alone: clearing ended ones needs no permission.
    @discardableResult
    func stop(endedOnly: Bool = false) async throws -> Bool {
        let ours = try await sessions.getSessions().filter(Self.isComputeSession)
        let going = ours.filter { $0.hasEnded || (!endedOnly && RunCodeContract.isLive($0.status)) }
        // Said even when a later delete fails: one session did go.
        var deleted = false
        defer { if deleted { sessionChanges += 1 } }
        for session in going {
            try await sessions.deleteSession(id: session.id)
            deleted = true
        }
        return deleted
    }

    /// No compute session is live, and one has ended: stopping only clears
    /// what holds no work, so it needs no permission.
    func onlyEndedSessions() async -> Bool {
        guard let ours = try? await sessions.getSessions().filter(Self.isComputeSession) else { return false }
        return !ours.contains { RunCodeContract.isLive($0.status) } && ours.contains { $0.hasEnded }
    }

    // MARK: - Runs

    /// Sends `request` as `author`'s, starting the session if need be, and
    /// returns without waiting for the result — with how the session it
    /// went to differs from `launch` (the Settings when nil), when it does.
    /// A run someone waits on (`waitedOn`, an analysis) is looked for every
    /// second at first: most answer within seconds (plan 55 0.4b).
    @discardableResult
    func submit(_ request: RunCodeContract.Request, by author: ComputeRun.Author,
                launch: Configuration? = nil, purpose: ComputeRun.Purpose? = nil,
                waitedOn: Bool = false) async throws -> ComputeDrift? {
        let user = try signedInUser()
        let request = RunCodeContract.Request(id: request.id, language: request.language,
                                              code: RunCodeContract.normalizeNewlines(request.code),
                                              timeout_seconds: request.timeout_seconds)
        var run = ComputeRun(request, author: author, purpose: purpose)
        run.account = user
        runs.add(run)
        let task = task(for: run)
        let drift: ComputeDrift?
        do {
            // Sending the code is the change; its result comes later, to the task.
            drift = try await task.within {
                try await changes.run("run_code", "\(request.language) code \(request.id) on the compute session") {
                    try await send(request, as: user, launch: launch)
                }
            }
        } catch {
            runs.close(request.id, as: ComputeRun.notSent)
            task.fail(error.localizedDescription)
            throw error
        }
        task.stage(String(localized: "Waiting for the result"))
        watch(run, task, quickly: waitedOn)
        return drift
    }

    /// Runs still out from before: a sign-out or a quit stopped their
    /// watching, and one stayed "running" for days (plan 30 K). Each is
    /// watched again while it has time left; one past it is read once —
    /// its result may have come while no one watched — and closed as
    /// `noResult` when nothing is there. None stays running.
    func resumeWatching(now: Date = Date()) async {
        guard isSignedIn, !resuming else { return }
        resuming = true
        defer { resuming = false }
        let started = stops
        for run in history where watchers[run.id] == nil {
            // A sign-out while a result was being read.
            guard stops == started else { return }
            if !run.isFinished {
                if giveUpAt(run) > now {
                    let task = task(for: run)
                    task.stage(String(localized: "Waiting for the result"))
                    watch(run, task)
                } else {
                    await giveUp(run.id)
                }
                // A read that failed — the sign-in not settled, storage slow —
                // says nothing: the run stays open, looked at again next time.
                // One so read was closed with its result waiting (K0, 634F932B).
            } else if run.status == ComputeRun.noResult, now.timeIntervalSince(run.submittedAt) < Self.lateResultWindow {
                // A result can come after the app gave up: the request waits in
                // the inbox, and a session that comes up later runs it — eight
                // hours later, once (K0, 6278AB66). Read, it is taken.
                _ = try? await fetchOut(run.id)
            }
        }
    }

    /// How long after it was sent a run given up on is read again for a late result.
    static let lateResultWindow: TimeInterval = 2 * 24 * 3600

    /// Makes sure a session is there, and drops `request` in its inbox.
    private func send(_ request: RunCodeContract.Request, as user: String,
                      launch: Configuration?) async throws -> ComputeDrift? {
        let reused = try await reuseOrLaunch(launch)
        let drift = reused.flatMap { ComputeDrift(session: $0, configuration: launch ?? configuration()) }
        let running = reused?.containerImage.trimmingCharacters(in: .whitespaces) ?? ""
        let image = running.isEmpty ? (launch ?? configuration()).image : running
        runs.ranOn(request.id, image: image)
        // A just-launched session may not have made its inbox yet, and a missing parent 404s the PUT.
        await ensureTree(user)
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("runcode-\(RunCodeContract.sanitize(request.id))-\(UUID().uuidString).json")
        try JSONEncoder().encode(request).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            try await files.uploadFile(username: user, remotePath: RunCodeContract.inboxPath(id: request.id), fileURL: file)
        } catch {
            // The folders may be what went: the next run looks again.
            treeReady.remove(user)
            throw error
        }
        images.used(image)
        return drift
    }

    /// Reads a run's result; whoever reads it first records it.
    func fetchOut(_ id: String) async throws -> RunCodeContract.Fetched {
        let user = try signedInUser()
        let fetched = RunCodeContract.Fetched(
            try await files.readFile(username: user, path: RunCodeContract.outPath(id: id), maxBytes: RunCodeContract.maxResultBytes))
        if case .done(let result) = fetched { runs.complete(id, with: result) }
        return fetched
    }

    /// Stops watching every run — on sign-out.
    func stopWatching() {
        stops += 1
        watchers.values.forEach { $0.cancel() }
        watchers = [:]
    }

    /// A run's task on the activity bar, by who sent it: an analysis by its name.
    private func task(for run: ComputeRun) -> TaskHandle {
        return tasks.begin(.compute, "\(run.subject) on \(RunCodeContract.sessionName)", by: run.author == .agent ? .assistant : .person)
    }

    /// How long until a run is looked for again: every second for the first
    /// half-minute of one someone waits on, then the usual interval.
    nonisolated static func pollDelay(after elapsed: TimeInterval, quickly: Bool, interval: Duration) -> Duration {
        quickly && elapsed < quickWindow ? min(.seconds(1), interval) : interval
    }

    nonisolated static let quickWindow: TimeInterval = 30

    /// When a run with no result is given up on: its own timeout, and time
    /// for a cold session to pick it up.
    private func giveUpAt(_ run: ComputeRun) -> Date {
        run.submittedAt.addingTimeInterval(TimeInterval(run.timeoutSeconds) + startupAllowance)
    }

    private func watch(_ run: ComputeRun, _ task: TaskHandle, quickly: Bool = false) {
        let id = run.id
        let giveUpAt = giveUpAt(run)
        let interval = pollInterval
        let sent = run.submittedAt
        watchers[id]?.cancel()
        watchers[id] = Task { [weak self] in
            while Date() < giveUpAt, !Task.isCancelled {
                guard let self else { break }
                if await self.settled(id) { break }
                try? await Task.sleep(for: Self.pollDelay(after: Date().timeIntervalSince(sent), quickly: quickly, interval: interval))
            }
            // Stopped, or watched anew: this watch's line on the bar goes.
            guard let self, !Task.isCancelled else { return task.abandon() }
            // A last look, as it may have landed during the last wait.
            if self.runs.find(id)?.isFinished == false { await self.giveUp(id) }
            guard !Task.isCancelled else { return task.abandon() }
            self.watchers[id] = nil
            switch self.runs.find(id)?.state {
            case ComputeRun.succeeded: task.succeed()
            case ComputeRun.noResult: task.fail(String(localized: "No result came back"))
            // Storage could not be read: still out, looked at again later.
            case ComputeRun.running, nil: task.abandon()
            case let status?: task.fail(status)
            }
        }
    }

    /// Reads a run past its time once more, and closes it as `noResult` when there is no whole
    /// result there; a late one is still taken (`lateResultWindow`). A read that failed says
    /// nothing: the run stays open.
    private func giveUp(_ id: String) async {
        switch try? await fetchOut(id) {
        case .absent?, .incomplete?: runs.close(id, as: ComputeRun.noResult)
        case .done?, nil: break
        }
    }

    /// Whether the run is finished — read by someone else already, or now.
    private func settled(_ id: String) async -> Bool {
        if runs.find(id)?.isFinished == true { return true }
        if case .done = try? await fetchOut(id) { return true }
        return false
    }

    // MARK: - Plumbing

    /// Matched by name and type, not image, so it survives the registry
    /// prefix a launch adds — and so the Portal can tell it is the assistant's.
    static func isComputeSession(_ session: Session) -> Bool {
        session.sessionType.lowercased() == RunCodeContract.sessionType && session.sessionName == RunCodeContract.sessionName
    }

    /// Best effort: one that will not go is logged, and the launch says what it then finds.
    private static func clearFailed(_ sessions: any ComputeSessions) async {
        do {
            for session in try await sessions.getSessions()
            where isComputeSession(session) && ComputeState(configured: true, sessionStatus: session.status) == .failed {
                try await sessions.deleteSession(id: session.id)
            }
        } catch {
            logger.error("The failed compute session was not deleted: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func warmSession() async throws -> Session? {
        let all = try await sessions.getSessions()
        let id = RunCodeContract.reusableSessionID(
            in: all.map { .init(id: $0.id, type: $0.sessionType, name: $0.sessionName, status: $0.status) },
            name: RunCodeContract.sessionName)
        return all.first { $0.id == id }
    }

    private func signedInUser() throws -> String {
        let user = username()
        guard !user.isEmpty else { throw RemoteComputeError.signedOut }
        return user
    }

    /// The coordination tree, a level at a time; one already there is fine.
    private func ensureTree(_ user: String) async {
        guard !treeReady.contains(user) else { return }
        do {
            try await files.ensureFolder(username: user, path: RunCodeContract.inboxDir)
            try await files.ensureFolder(username: user, path: RunCodeContract.outDir)
            treeReady.insert(user)
        } catch {
            // The request's upload says what is wrong; the next run looks again.
        }
    }
}

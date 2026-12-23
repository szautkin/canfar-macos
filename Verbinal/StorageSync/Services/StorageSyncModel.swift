// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

// Held in part by plan 97's oracle O7 (SyncAttributionOracleTests): read docs/oracles.md before changing it.

import AppKit
import Foundation
import Observation
import VerbinalKit

/// One collection of the person's work, as its area gives it to the sync
/// (plan 36 3.1): its kind, and what to watch for its changes.
struct WorkCollection {
    let kind: any StorageKind
    /// Reads what changes when the collection does, for observation.
    let watch: @MainActor () -> Void
}

/// The storage sync as the app runs it (plan 34 V): at once after sign-in,
/// in the background and unseen; again when Verbinal comes back to the
/// front and the last sync is over 15 minutes old; a few seconds after a
/// collection the person keeps in VOSpace changes; and when asked. Nothing
/// after sign-out, and nothing for an account without CANFAR storage.
/// Settings ▸ Storage and the tools read its status.
@Observable
@MainActor
final class StorageSyncModel {
    /// What the sync is given of the app, at sign-in.
    struct Dependencies {
        let vospace: VOSpaceBrowserService
        /// The person's work, each collection from its area.
        let work: [WorkCollection]
        let importManifest: @Sendable (Data) async -> Bool
        let resumeRuns: @Sendable () async -> Int
    }

    /// As the sync last said it. Set here; a test sets it to show a state.
    var status: StorageSync.Status? {
        didSet {
            results.keeping = keeps("results")
            showPausedFromBefore()
            tellConflicts(since: oldValue)
        }
    }
    /// The kind syncing now, and how far it has got, as the sync says it.
    private(set) var current: StorageSync.Progress?

    /// The sync on the activity bar, while it moves enough to watch or is
    /// paused (plan 40). What the sync asks of storage names it (plan 97 F2).
    private var task: TaskHandle? {
        didSet { sync?.line.show(task?.id) }
    }
    private let tasks: TaskRegistry
    /// Where a finished result goes: the person's storage, while signed in.
    private let results: ResultDestination
    /// Each sign-in's sync is numbered: what a stopped one still says — its
    /// last run ending after a sign-out — is not this one's (plan 40).
    private var generation = 0
    /// A sync that moves fewer items than this is not on the bar: a note
    /// sent five seconds after it was written would fill the list with
    /// lines. Settings ▸ Storage and list_storage_kinds say it all the same.
    static let showFrom = 5

    init(tasks: TaskRegistry = .shared, happenings: Observers<AppHappening> = AppHappenings.shared,
         decisions: DecisionLog = .shared, results: ResultDestination? = nil) {
        self.results = results ?? .shared
        self.tasks = tasks
        self.happenings = happenings
        self.decisions = decisions
    }
    /// Where an assistant's change that woke the sync is recorded (plan 97 D1).
    private let decisions: DecisionLog
    /// Where a round's end and new conflicts are told, for assistants (plan 96 tier 4).
    private let happenings: Observers<AppHappening>

    /// Conflicts that began waiting since the status before, by collection. Those already waiting when
    /// the sync is first read are not new.
    private func tellConflicts(since before: StorageSync.Status?) {
        guard let before else { return }
        let was = Set(before.conflicts.map(\.id))
        let byCollection = Dictionary(grouping: status?.conflicts ?? [], by: \.kind)
        for collection in byCollection.keys.sorted() {
            let waiting = byCollection[collection] ?? []
            let new = waiting.filter { !was.contains($0.id) }.count
            if new > 0 { happenings.notify(.syncConflicts(collection: collection, new: new, waiting: waiting.count)) }
        }
    }
    /// Why the last change of the person's failed.
    private(set) var problem: String?
    private var sync: StorageSync?
    private var work: [WorkCollection] = []
    private var changed: [String: Task<Void, Never>] = [:]
    /// Hears Verbinal come back to the front; removed with it.
    private var activation: NotificationToken?
    private static let comeBackAfter: TimeInterval = 15 * 60
    /// How long a collection stays unchanged before its changes go. A test shortens it.
    var changeSettles: Duration = .seconds(5)

    // MARK: When VOSpace is slow or out of service (plan 44 E)

    /// After a failure, the wait before the next try: 1, 2, 4 … 30 minutes.
    /// A test shortens it.
    var retryWait: (_ failuresInARow: Int) -> TimeInterval = { StorageSync.retryWait(after: $0) }
    /// A sync waiting longer than this is on the bar, whatever it moves.
    var slowAfter: Duration = .seconds(10)
    /// Failed syncs in a row, since the last that went.
    private var failuresInARow = 0
    /// When the next try is, while one waits after a failure.
    private(set) var nextTry: Date?
    private var retry: Task<Void, Never>?
    private var slow: Task<Void, Never>?
    /// When the round under way began, for how long it took.
    private var roundBegan: Date?
    /// The last failed sync on the bar: only it offers Retry.
    private var failedTask: Int?
    private var watchingNetwork = false

    /// Whether the person keeps collection `id` in VOSpace — their choice,
    /// one collection at a time (plan 36 3.2), declared in the manifest so
    /// every device makes the same.
    func keeps(_ id: String) -> Bool {
        chosen[id]?.keep ?? status?.kinds.first { $0.id == id }?.declared ?? false
    }

    /// What the person just chose, while it is written (plan 44): the switch
    /// shows it at once — it waited for the collection's first sync, and
    /// snapped back meanwhile. Numbered, so an earlier choice's end does not
    /// take back a later one.
    private var chosen: [String: (keep: Bool, number: Int)] = [:]
    private var choices = 0

    /// False for an account without CANFAR storage: nothing is synced.
    var hasStorage: Bool? { status?.hasStorage }

    /// The kinds this build knows, given what each needs of the app.
    static func catalog(_ deps: Dependencies) -> StorageKindCatalog {
        StorageKindCatalog(kinds: deps.work.map(\.kind) + [
            ImagePackagesKind(importManifest: deps.importManifest),
            ComputeRunsKind(resume: deps.resumeRuns),
            CountedKind.stagedScripts,
            CountedKind.exports,
        ])
    }

    func signedIn(username: String, _ deps: Dependencies) {
        signedOut()
        generation += 1
        let mine = generation
        let remote = RetryingStorageRemote(base: VOSpaceStorageRemote(vospace: deps.vospace, username: username))
        let sync = StorageSync(remote: remote,
                               catalog: Self.catalog(deps), stateFile: StorageSyncState.file(for: username),
                               watcher: { [weak self] event in await self?.heard(event, from: mine) })
        self.sync = sync
        work = deps.work
        let vospace = deps.vospace
        results.send = { file, folder in
            try await ResultUpload(vospace: vospace, username: username).upload(file, to: folder)
        }
        run(.signedIn)
        for collection in work { watch(collection) }
        activation = NotificationToken(NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.cameBack() }
        })
    }

    /// A sync of a test's own, for the switches; and the collections it watches, as at sign-in. Like a
    /// sign-in's, it starts with no line on the bar: a line it is given later shows on it (`task`).
    func attach(_ sync: StorageSync, watching work: [WorkCollection] = []) {
        self.sync = sync
        self.work = work
        for collection in work { watch(collection) }
    }

    func signedOut() {
        generation += 1
        chosen = [:]
        retry?.cancel()
        retry = nil
        slow?.cancel()
        slow = nil
        failuresInARow = 0
        nextTry = nil
        changed.values.forEach { $0.cancel() }
        changed = [:]
        activation = nil
        results.send = nil
        failedTask.map(tasks.withdrawRetry)
        failedTask = nil
        problem = nil
        roundBegan = nil
        let stopping = sync
        Task { await stopping?.stop() }
        sync = nil
        status = nil
        current = nil
        work = []
        task?.abandon()
        task = nil
    }

    // MARK: - On the activity bar (plan 40)

    /// The task's id on the bar, for the tools.
    var taskID: Int? { task?.id }

    var isPaused: Bool { status?.paused != nil || (task.map { tasks.task($0.id)?.isPaused == true } ?? false) }

    /// Pauses the sync where it is — Settings ▸ Storage's Pause, or the
    /// bar's, through the registry.
    func pause(by initiator: Initiator = .person) {
        if let task {
            _ = tasks.pause(task.id, by: initiator)
            return
        }
        guard sync != nil else { return }
        task = beginTask(pausedBy: PauseMark(by: initiator, cause: Cause(), at: Date(), resumed: false))
        pauseSync(by: initiator)
    }

    /// Resumes it: it goes on from where it stopped.
    func resume(by initiator: Initiator = .person) {
        if let task, tasks.task(task.id)?.isPaused == true {
            _ = tasks.resume(task.id, by: initiator)
            return
        }
        resumeSync()
    }

    /// The sync on the bar: by whoever asked for the run under way, with
    /// their cause; else the app's, by its rule.
    private func beginTask(pausedBy: PauseMark?) -> TaskHandle {
        let asker = SyncAsker.current
        return tasks.begin(.storage, String(localized: "Syncing with your storage"), by: asker?.by ?? .app,
                           why: asker == nil ? StorageSync.rule : nil, cause: asker?.cause ?? Cause(),
                           pausing: .init(pause: { [weak self] by in self?.pauseSync(by: by) },
                                          resume: { [weak self] _ in self?.resumeSync() }),
                           pausedBy: pausedBy)
    }

    /// The registry marked it paused: the sync stops after the item under
    /// way, keeping who and why.
    private func pauseSync(by initiator: Initiator) {
        guard let sync else { return }
        let why = task.flatMap { tasks.task($0.id)?.pause?.cause.why }
        let mine = generation
        Task { [weak self] in
            await sync.pause(by: initiator, why: why)
            await self?.refresh(sync, from: mine)
        }
    }

    private func resumeSync() {
        guard let sync else { return }
        let mine = generation
        Task { [weak self] in
            await sync.resume()
            guard let self, self.generation == mine else { return }
            self.run(.asked)
        }
    }

    /// Paused before — on this Mac, before a relaunch or a sign-in — and
    /// still: on the bar, where the person and assistants resume it.
    private func showPausedFromBefore() {
        guard task == nil, let paused = status?.paused else { return }
        let by = Initiator(rawValue: paused.by) ?? .person
        task = beginTask(pausedBy: PauseMark(by: by, cause: Cause(why: paused.why), at: paused.at, resumed: false))
        if let kind = paused.kind { task?.stage(StorageKindCatalog.title(kind)) }
        if let done = paused.done { task?.count(done, of: paused.total) }
    }

    /// What the sync says as it goes; a stopped sync's words are not heard.
    func heard(_ event: StorageSync.Event, from sync: Int? = nil) {
        guard sync.map({ $0 == generation }) ?? true else { return }
        switch event {
        case .began:
            roundBegan = Date()
            // Slow, whatever it moves: on the bar after a while (plan 44 E5).
            slow?.cancel()
            let after = slowAfter
            slow = Task { [weak self] in
                try? await Task.sleep(for: after)
                guard !Task.isCancelled, let self, self.task == nil else { return }
                self.task = self.beginTask(pausedBy: nil)
                self.task?.stage(String(localized: "Waiting for your CANFAR storage…"))
            }
        case .progress(let count):
            current = count
            if task == nil, count.total >= Self.showFrom { task = beginTask(pausedBy: nil) }
            task?.stage(StorageKindCatalog.title(count.kind))
            task?.count(count.done, of: count.total)
        case .storage:
            // Known at the sync's first request: read the status now, so what
            // waits on it — Spec Viewer's projects — need not wait for the end.
            guard let running = self.sync else { return }
            let mine = generation
            Task { [weak self] in await self?.refresh(running, from: mine) }
        case .ended(let imported, let sent, let failure, let paused, let found, let toChoose):
            current = nil
            slow?.cancel()
            slow = nil
            guard !paused else { return }
            let seconds = roundBegan.map { Date().timeIntervalSince($0) } ?? 0
            roundBegan = nil
            // A failed round, or one that found what the person chooses, is on the bar whatever it moved
            // (plan 44 E1, plan 45): its line is told with its end (plan 97 tier 2).
            if failure != nil || found > 0 { _ = shownTask() }
            happenings.notify(.syncFinished(imported: imported, sent: sent, failed: failure != nil, found: found,
                                            toChoose: toChoose, task: task?.id, seconds: seconds))
            if let failure {
                // On the bar whatever it moved, with Retry and the next try
                // (plan 44 E1, E2): it was told only in Settings.
                failuresInARow += 1
                let wait = retryWait(failuresInARow)
                nextTry = Date().addingTimeInterval(wait)
                let failed = shownTask()
                failed.offerRetry(byAssistant: true) { [weak self] _ in self?.retryNow(asked: true) }
                failed.fail(Self.failed(failure, retryingIn: wait))
                failedTask.map(tasks.withdrawRetry)
                failedTask = failed.id
                task = nil
                scheduleRetry(after: wait)
            } else {
                failuresInARow = 0
                nextTry = nil
                retry?.cancel()
                retry = nil
                failedTask.map(tasks.withdrawRetry)
                failedTask = nil
                let moved = Self.moved(imported: imported, sent: sent)
                if found > 0 {
                    // Something for the person to choose: on the bar, whatever
                    // it moved (plan 45).
                    shownTask().succeed(moved + " · " + Self.toChoose(toChoose))
                } else {
                    task?.succeed(moved)
                }
                task = nil
            }
        }
    }

    /// The sync's line on the bar, begun if it has none.
    private func shownTask() -> TaskHandle {
        if let task { return task }
        let begun = beginTask(pausedBy: nil)
        task = begun
        return begun
    }

    /// A failure, and when Verbinal tries again.
    static func failed(_ why: String, retryingIn wait: TimeInterval) -> String {
        let minutes = max(1, Int((wait / 60).rounded()))
        return String(localized: "\(why) Verbinal tries again in \(minutes) min.")
    }

    private func scheduleRetry(after wait: TimeInterval) {
        retry?.cancel()
        let mine = generation
        retry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled, let self, self.generation == mine else { return }
            self.retryNow()
        }
    }

    /// Tries again now: the bar's Retry, its time come, or the network back. The bar's Retry is asked
    /// for, by the person or an assistant's retry_activity, and theirs; the others are the app's (plan 97 F1).
    func retryNow(asked: Bool = false) {
        retry?.cancel()
        retry = nil
        nextTry = nil
        run(asked ? .asked : .retry)
    }

    /// The network came back: a sync that failed is tried again at once.
    func networkCameBack() {
        guard nextTry != nil else { return }
        retryNow()
    }

    /// Hears the network come back, once for the app's life.
    func watchNetwork(_ monitor: NetworkPathMonitor) {
        guard !watchingNetwork else { return }
        watchingNetwork = true
        observe(monitor)
    }

    private func observe(_ monitor: NetworkPathMonitor) {
        withObservationTracking {
            _ = monitor.connectivity
        } onChange: { [weak self, weak monitor] in
            Task { @MainActor in
                guard let self, let monitor else { return }
                if monitor.connectivity == .satisfied { self.networkCameBack() }
                self.observe(monitor)
            }
        }
    }

    /// What a sync moved, in words.
    static func moved(imported: Int, sent: Int) -> String {
        switch (imported, sent) {
        case (0, 0): String(localized: "Nothing left to move")
        case (_, 0): String(localized: "\(imported) brought to this Mac")
        case (0, _): String(localized: "\(sent) sent to your storage")
        default: String(localized: "\(imported) brought to this Mac, \(sent) sent")
        }
    }

    /// What waits for the person, in words: "2 to choose in Settings ▸ Storage".
    static func toChoose(_ count: Int) -> String {
        String(localized: "\(count) to choose in Settings ▸ Storage")
    }

    // MARK: - Conflicts (plan 45)

    /// What the person decides: each change two devices made differently,
    /// and each removal one made of what the other changed.
    var conflicts: [SyncConflict] { status?.conflicts ?? [] }

    /// The person's choice on conflict `id` — Settings ▸ Storage's buttons,
    /// or an assistant's resolve_sync_conflict. What it changes on this Mac
    /// goes to storage at once, as a new revision.
    @discardableResult
    func resolve(_ id: String, choosing choice: SyncConflict.Choice) -> Task<Void, Never>? {
        guard let sync, let conflict = conflicts.first(where: { $0.id == id }) else { return nil }
        let mine = generation
        return Task { [weak self] in
            await sync.resolve(id, choosing: choice)
            await self?.refresh(sync, from: mine)
            if conflict.changes(choosing: choice) {
                await SyncAsker.$current.withValue(.now) { await sync.sync(.asked, only: conflict.kind) }
            }
            await self?.refresh(sync, from: mine)
        }
    }

    /// The package lists on their way from storage, or paused, for the
    /// discovery sheet's header (plan 40); nil when none are coming.
    var packageListsLine: String? {
        if let paused = status?.paused, paused.kind == "imagePackages" {
            return StorageKindCatalog.pausedLine(paused)
        }
        if let count = current, count.kind == "imagePackages", count.done < count.total {
            return String(localized: "Bringing package lists from your storage — \(count.done) of \(count.total)")
        }
        return nil
    }

    /// Whether package lists are still coming from the person's storage, in
    /// words, for the image tools (plan 40); nil when they are not.
    var packageListsNote: String? {
        if let paused = status?.paused, paused.kind == "imagePackages" {
            let at = paused.done.map { " at \($0) of \(paused.total ?? $0)" } ?? ""
            return "Package lists are still to come from the person's storage: the sync was paused\(at) by \(paused.by). Results may be incomplete; resume_activity resumes it."
        }
        if let count = current, count.kind == "imagePackages", count.done < count.total {
            return "Package lists are still coming from the person's storage: \(count.done) of \(count.total) so far. Results may be incomplete."
        }
        return nil
    }

    /// Sync Now.
    func syncNow() { run(.asked) }

    /// Runs a sync, and reads its status when it ends.
    @discardableResult
    func run(_ reason: StorageSync.Reason, only kind: String? = nil) -> Task<Void, Never>? {
        guard let sync else { return nil }
        let mine = generation
        let asker: SyncAsker.Who? = reason == .asked ? .now : nil
        // The app's unless asked for, and what follows it (the status read, what waits on it) too (plan 97 F1).
        let task = StorageSync.attributed(reason) {
            Task { [weak self] in
                await SyncAsker.$current.withValue(asker) { await sync.sync(reason, only: kind) }
                await self?.refresh(sync, from: mine)
            }
        }
        Task { [weak self] in await self?.refresh(sync, from: mine) }
        return task
    }

    /// The sync's status, read and set; not a stopped one's, nor over one
    /// asked for after it, which may come back first.
    private func refresh(_ sync: StorageSync, from generation: Int) async {
        readsAsked += 1
        let number = readsAsked
        let read = await sync.status()
        guard generation == self.generation, number > readsShown else { return }
        readsShown = number
        status = read
    }
    private var readsAsked = 0
    private var readsShown = 0

    private func cameBack() {
        guard let last = status?.lastSync, Date().timeIntervalSince(last) > Self.comeBackAfter else { return }
        run(.cameBack)
    }

    /// Keeps collection `id` in VOSpace, or no longer: declared in the
    /// manifest, or taken out, so every device does the same. A collection
    /// is kept only when the person chooses it; its files stay when they
    /// stop.
    @discardableResult
    func setKeeps(_ id: String, _ keep: Bool) -> Task<Void, Never>? {
        guard let sync else { return nil }
        problem = nil
        let mine = generation
        choices += 1
        let number = choices
        chosen[id] = (keep, number)
        return Task { [weak self] in
            do {
                try await sync.setDeclared([id], keep)
                // Written: the status says it now, before the first sync, which
                // comes after any sync under way.
                await self?.refresh(sync, from: mine)
                self?.chose(id, number)
                if keep { await SyncAsker.$current.withValue(.now) { await sync.sync(.asked, only: id) } }
            } catch {
                if self?.generation == mine { self?.problem = error.localizedDescription }
                self?.chose(id, number)
            }
            await self?.refresh(sync, from: mine)
        }
    }

    /// A choice written, or failed: the switch shows the manifest again,
    /// unless the person has chosen since.
    private func chose(_ id: String, _ number: Int) {
        if chosen[id]?.number == number { chosen[id] = nil }
    }

    /// A collection changed here: once it settles, its items go, while the
    /// person keeps it in VOSpace. The areas are watched, never told.
    private func watch(_ collection: WorkCollection) {
        // A watch from an earlier sign-in ends at its next change.
        let mine = generation
        withObservationTracking {
            collection.watch()
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == mine, self.sync != nil else { return }
                self.collectionChanged(collection.kind.id)
                self.watch(collection)
            }
        }
    }

    private func collectionChanged(_ id: String) {
        guard keeps(id) else { return }
        changed[id]?.cancel()
        let settles = changeSettles
        changed[id] = Task { [weak self] in
            try? await Task.sleep(for: settles)
            guard !Task.isCancelled, let self else { return }
            self.woke(id)
            self.run(.changed, only: id)
        }
    }

    /// An assistant's change woke the sync: the decision, under that change's cause, links it to the run,
    /// which is the app's (plan 97 D1). The person's own changes need no word.
    private func woke(_ id: String) {
        guard Cause.current.session != nil else { return }
        decisions.record(.syncWoken, "a change to \(id) goes to the person's storage with the app's next sync, "
                         + "by its rule: the sync's requests are the app's, not this session's")
    }
}

/// A block observer's token, removed with whoever holds it.
private final class NotificationToken {
    private let token: any NSObjectProtocol
    init(_ token: any NSObjectProtocol) { self.token = token }
    deinit { NotificationCenter.default.removeObserver(token) }
}

/// Who asked for the sync under way — the person's Sync Now or choice in
/// Settings ▸ Storage, an assistant's sync_storage or resume — carried with
/// the run, so the bar says who as the session log does; nil for the app's
/// own runs. An assistant's sync was "app" on the bar and "by the assistant"
/// in the log (handout 75's run, track A, A8).
enum SyncAsker {
    struct Who: Sendable {
        let by: Initiator
        let cause: Cause
        /// Whoever is acting now.
        static var now: Who { Who(by: Initiator.current, cause: Cause.current) }
    }

    @TaskLocal static var current: Who?
}

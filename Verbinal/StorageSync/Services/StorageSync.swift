// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O1 (SyncOracleTests), and its runs' attribution by plan 97's O7
// (SyncAttributionOracleTests): read docs/oracles.md before changing it.

import Foundation
import os.log
import VerbinalKit

/// Brings this device in line with the Verbinal data the person keeps in
/// VOSpace (plan 34 V). It knows the manifest and the catalogue, not the
/// features: it reads `.verbinal/` (one listing), the manifest only when
/// its size or date changed, then one listing of each declared kind's
/// folder, and hands each kind what changed. One sync at a time; it never
/// deletes.
actor StorageSync {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "StorageSync")

    /// Where a collection stands (plan 38): not kept in storage, waiting
    /// for its first sync, syncing now, synced (when), or why not.
    enum CollectionState: Equatable, Sendable {
        case off, waiting, syncing
        case synced(Date)
        case failed(String)

        /// Its state as an assistant reads it.
        var name: String {
            switch self {
            case .off: "off"
            case .waiting: "waiting"
            case .syncing: "syncing"
            case .synced: "synced"
            case .failed: "failed"
            }
        }

        /// The one reading of what the sync knows of a kind.
        static func of(declared: Bool, syncingNow: Bool, failure: String?, lastSync: Date?) -> Self {
            guard declared else { return .off }
            if syncingNow { return .syncing }
            if let failure { return .failed(failure) }
            return lastSync.map(Self.synced) ?? .waiting
        }
    }

    /// What the person and an assistant are told of a kind.
    struct KindStatus: Equatable, Sendable {
        let id: String
        let declared: Bool
        let folder: String
        let items: Int
        let bytes: Int64
        let lastSync: Date?
        let imported: Int
        let sent: Int
        let note: String?
        let failure: String?
        var state: CollectionState = .off
    }

    struct Status: Equatable, Sendable {
        /// Whether the account has CANFAR storage; nil until a sync looked.
        var hasStorage: Bool?
        var hasManifest: Bool
        var kinds: [KindStatus]
        var lastSync: Date?
        var lastFailure: String?
        var running: Bool
        /// Who paused it, why, when, and where it had got to (plan 40).
        var paused: StorageSyncState.Paused? = nil
        /// The kind syncing now, and how far it has got.
        var progress: Progress? = nil
        /// Its task on the activity bar, when it is there (the app's to say).
        var activityTask: Int? = nil
        /// What the person decides (plan 45).
        var conflicts: [SyncConflict] = []
    }

    /// How far a kind has got (plan 40).
    struct Progress: Equatable, Sendable {
        let kind: String
        let done: Int
        let total: Int
    }

    /// What a sync tells its watcher as it goes (plan 40).
    enum Event: Equatable, Sendable {
        /// A run begins: slow work shows on the bar (plan 44 E5).
        case began
        /// A kind's count.
        case progress(Progress)
        /// The run is over: what moved, and why it failed, if it did; or it
        /// was paused, and goes on when resumed. `found`: the conflicts it
        /// found; `toChoose`: all that wait for the person (plan 45).
        case ended(imported: Int, sent: Int, failure: String?, paused: Bool, found: Int = 0, toChoose: Int = 0)
        /// Whether the account has CANFAR storage, said as soon as it is
        /// known — at the run's first request, not its end: Spec Viewer's
        /// projects wait on it (2026-11-10: a run's project went to the Mac
        /// while a long sync went on).
        case storage(Bool)
    }

    /// Why a sync runs.
    enum Reason: String, Sendable {
        case signedIn, cameBack, changed, asked
        /// Tried again after a failure, its wait over (plan 44 E2).
        case retry
        /// An automatic sync does not look again for storage the account has
        /// not got; one asked for, or tried again, does.
        var isAutomatic: Bool { self != .asked && self != .retry }
        /// Waits out failures in a row: a sync after a change, or on coming
        /// back. A sign-in — each launch — tries once whatever failed before
        /// (plan 44 F-9): storage set back and Verbinal relaunched waited
        /// unseen for up to an hour, its results with it.
        var waitsOutFailures: Bool { self == .changed || self == .cameBack }
    }

    private let remote: any StorageRemote
    /// Its line on the activity bar, which the model shows: what it asks of storage names it (plan 97 F2).
    nonisolated let line = SyncLine()
    /// Why the app syncs, by its own rule: what its runs record, as the bar says it.
    static let rule = "the storage sync: what another device kept comes to this Mac, and this Mac's changes go"
    private let catalog: StorageKindCatalog
    private let stateFile: URL
    private let now: @Sendable () -> Date
    private var state: StorageSyncState
    private var running: Task<Void, Never>?
    /// The collection a sync is on now.
    private var syncing: String?
    /// What changed while a sync ran: it goes when that sync ends (nil: every kind).
    private var queued: Set<String>? = []
    /// The conflicts this run found (plan 45).
    private var foundThisRun = 0
    /// The person's last choice of what to keep, still being written.
    private var declaring: Task<Void, Error>?
    /// Whether the account has CANFAR storage, once a sync looked: without
    /// it nothing is read or written, and only a sync asked for looks again.
    private var hasStorage: Bool?
    private var stopped = false
    /// The kinds whose folder outside `.verbinal` was looked for since sign-in.
    private var lookedFor: Set<String> = []
    /// The kind syncing now, and how far it has got.
    private var progress: Progress?
    /// Who hears how a sync goes: each kind's count and each run's end.
    private let watcher: (@Sendable (Event) async -> Void)?
    /// Items taken since the state was last written: it is written at most
    /// every `saveEvery` items or `saveAfter` seconds while a kind runs.
    private var takenSinceSave = 0
    private var savedAt = Date.distantPast
    static let saveEvery = 25
    static let saveAfter: TimeInterval = 5

    init(remote: any StorageRemote, catalog: StorageKindCatalog, stateFile: URL,
         now: @escaping @Sendable () -> Date = { Date() },
         watcher: (@Sendable (Event) async -> Void)? = nil) {
        self.remote = OnTheLine(base: remote, line: line)
        self.catalog = catalog
        self.stateFile = stateFile
        self.now = now
        self.watcher = watcher
        self.state = StorageSyncState.load(from: stateFile)
    }

    /// Signed out: nothing more runs.
    func stop() {
        stopped = true
        running?.cancel()
    }

    // MARK: - Pausing (plan 40)

    /// Pauses the sync where it is, for `by`: the item under way finishes,
    /// what was taken is kept, and nothing runs — after sign-in, on coming
    /// back, after a change, or asked — until it is resumed. Kept with the
    /// state, so a relaunch does not resume it.
    func pause(by: Initiator, why: String?) {
        guard state.paused == nil else { return }
        state.paused = .init(by: by.rawValue, why: why, at: now(), kind: progress?.kind,
                             done: progress?.done, total: progress?.total)
        state.save(to: stateFile)
        running?.cancel()
    }

    /// Resumes it: the next sync goes on from where it stopped.
    func resume() {
        guard state.paused != nil else { return }
        state.paused = nil
        state.save(to: stateFile)
    }

    var isPaused: Bool { state.paused != nil }

    // MARK: - Syncing

    /// Syncs every declared kind, or only `kind`. While a sync is under way,
    /// a kind — changed, or just turned on — goes when it ends (plan 44: a
    /// collection turned on then had no first sync), and a whole sync asked
    /// for waits for it; an automatic sync waits longer after each failure.
    func sync(_ reason: Reason, only kind: String? = nil) async {
        guard !stopped, state.paused == nil else { return }
        if let running {
            if let kind {
                queued?.insert(kind)
                return
            }
            guard reason == .changed else { return await running.value }
            queued = nil
            return
        }
        if reason.isAutomatic, hasStorage == false { return }
        if reason.waitsOutFailures, let wait = backOff(), now().timeIntervalSince(state.lastSync ?? .distantPast) < wait {
            return
        }
        var only: Set<String>? = kind.map { [$0] }
        var why = reason
        while true {
            let task = Self.attributed(why) { Task(priority: .background) { [only, why] in await self.run(why, only: only) } }
            running = task
            await task.value
            running = nil
            guard !stopped, state.paused == nil, queued?.isEmpty != true else { break }
            only = queued
            queued = []
            why = .changed
        }
    }

    /// Whose work a run is (plan 97 F1, D1). One asked for is its asker's, as the caller's context carries
    /// it; any other is the app's, by its rule. A task inherits its starter's context: a run woken by an
    /// assistant's change carried that change's proposal and session, so the app's sync was told as the
    /// assistant's own (`mine`), and what a running sync took on after it ran as its starter's.
    static func attributed<T>(_ reason: Reason, _ start: () -> T) -> T {
        guard reason != .asked else { return start() }
        return WorkContext.apps(rule).begin { SyncAsker.$current.withValue(nil) { start() } }
    }

    /// How long an automatic sync waits after failures in a row: 1, 2, 4 …
    /// minutes, at most an hour; nil after a success.
    private func backOff() -> TimeInterval? {
        guard state.failuresInARow > 0 else { return nil }
        return min(3600, 60 * pow(2, Double(state.failuresInARow - 1)))
    }

    private func run(_ reason: Reason, only kindIDs: Set<String>?) async {
        Self.logger.info("sync (\(reason.rawValue, privacy: .public)) begins")
        await watcher?(.began)
        foundThisRun = 0
        var imported = 0, sent = 0
        var failure: String?
        do {
            let manifest = try await currentManifest()
            for id in StorageKindCatalog.order {
                guard !Task.isCancelled, !stopped else { break }
                guard kindIDs?.contains(id) ?? true, let kind = catalog.kind(id),
                      let declared = manifest?.kinds[id] else { continue }
                syncing = id
                await sync(kind, declared: declared)
                syncing = nil
                progress = nil
                let kept = state.kinds[id]
                imported += kept?.imported ?? 0
                sent += kept?.sent ?? 0
                if failure == nil, let kindFailure = kept?.failure { failure = kindFailure }
            }
            state.lastSync = now()
            state.lastFailure = nil
            state.failuresInARow = 0
        } catch {
            state.lastSync = now()
            state.lastFailure = error.localizedDescription
            state.failuresInARow += 1
            failure = error.localizedDescription
            Self.logger.notice("sync failed: \(error.localizedDescription, privacy: .public)")
        }
        syncing = nil
        progress = nil
        state.save(to: stateFile)
        await watcher?(.ended(imported: imported, sent: sent, failure: failure, paused: state.paused != nil,
                              found: foundThisRun, toChoose: state.conflicts.count))
    }

    /// A kind's count, for its watcher and its status.
    private func counted(_ kind: String, _ done: Int, _ total: Int) async {
        let count = Progress(kind: kind, done: done, total: total)
        progress = count
        // The item under way when it was paused finishes: where it stopped.
        if state.paused != nil {
            state.paused?.kind = kind
            state.paused?.done = done
            state.paused?.total = total
        }
        await watcher?(.progress(count))
    }

    /// What this device knows of a folder after a sync (plan 44 A2): each
    /// file as it was listed before the sync, and those the sync wrote as it
    /// wrote them. A file another device wrote while it ran — there, or over
    /// one this sync wrote — is still to come. A write the kind read back as
    /// its own has the stamp it had then, so another device's write after
    /// it, of any size, differs (plan 95 D9); one it did not, as listed
    /// before. Kinds that do not read back know theirs by size.
    static func known(listed: [StorageItem], seen: [StorageItem], written: [String: Int64],
                      own: [String: StorageItem.Stamp?] = [:], in folder: String) -> [String: StorageItem.Stamp] {
        let before = Dictionary(listed.map { ($0.name, $0.stamp) }, uniquingKeysWith: { first, _ in first })
        var known: [String: StorageItem.Stamp] = [:]
        for item in seen {
            if let reported = own[item.name] {
                if let stamp = reported ?? before[item.name] { known[item.name] = stamp }
            } else if let size = written["\(folder)/\(item.name)"], item.size == size {
                known[item.name] = item.stamp
            } else if let stamp = before[item.name] {
                known[item.name] = stamp
            }
        }
        return known
    }

    /// This installation, for the items' history: made once, and kept.
    private func device() -> SyncDevice {
        if let device = state.device { return device }
        let device = SyncDevice.new()
        state.device = device
        state.save(to: stateFile)
        return device
    }

    /// The person's choice on conflict `id`: the kind applies it — a change
    /// here, which the next sync sends — and it is no longer asked (plan 45).
    func resolve(_ id: String, choosing choice: SyncConflict.Choice) async {
        guard let conflict = state.conflicts.first(where: { $0.id == id }) else { return }
        await catalog.kind(conflict.kind)?.resolve(conflict, choosing: choice)
        state.conflicts.removeAll { $0.id == id }
        // Removed by this choice: nothing else of the item is left to choose.
        if conflict.removes(choosing: choice) {
            state.conflicts.removeAll { $0.kind == conflict.kind && $0.fileName == conflict.fileName }
        }
        state.save(to: stateFile)
    }

    /// An item a kind took: kept at once, the state written now and then.
    private func took(_ item: StorageItem, of kind: String) {
        state.kinds[kind, default: .init()].items[item.name] = item.stamp
        takenSinceSave += 1
        if takenSinceSave >= Self.saveEvery || now().timeIntervalSince(savedAt) >= Self.saveAfter {
            state.save(to: stateFile)
            takenSinceSave = 0
            savedAt = now()
        }
    }

    private func sync(_ kind: any StorageKind, declared: StorageManifest.Kind) async {
        var kindState = state.kinds[kind.id] ?? .init()
        guard declared.format <= kind.format else {
            kindState.note = "written by a newer Verbinal (format \(declared.format)): left as it is"
            state.kinds[kind.id] = kindState
            return
        }
        do {
            let folder = kind.itemsFolder(in: declared.folder)
            let items = (try await remote.list(folder) ?? []).filter { !$0.isFolder }
            // A stamp a build before kept, to the second, cannot tell a
            // write of the same size in that second: such an item is read
            // once, and its exact stamp kept after (plan 95 D17).
            let changed = items.filter { kindState.items[$0.name] != $0.stamp || kindState.items[$0.name]?.toTheSecond == true }
            let id = kind.id
            let writes = WrittenSizes()
            let own = OwnStamps()
            let outcome = try await kind.sync(StorageKindContext(
                folder: declared.folder, items: items, changed: changed, memory: kindState.memory,
                remote: WriteRecordingRemote(base: remote, written: writes), device: device(),
                progress: { [weak self] done, total in await self?.counted(id, done, total) },
                took: { [weak self] item in await self?.took(item, of: id) },
                waiting: state.conflicts.filter { $0.kind == id },
                wrote: { name, stamp in await own.wrote(name, stamp) }))
            // Paused or stopped halfway: what it took is kept, item by item;
            // the rest is still to come, not seen.
            if Task.isCancelled { return }
            // What it sent changed the folder: look again, so the next sync
            // does not take its own writes for someone else's.
            let seen = outcome.sent > 0 ? (try await remote.list(folder) ?? items).filter { !$0.isFolder } : items
            kindState.items = Self.known(listed: items, seen: seen, written: await writes.sizes, own: await own.stamps,
                                         in: folder)
            kindState.bytes = seen.compactMap(\.size).reduce(0, +)
            kindState.lastSync = now()
            kindState.imported = outcome.imported
            kindState.sent = outcome.sent
            kindState.note = outcome.note
            kindState.failure = nil
            if let memory = outcome.memory { kindState.memory = memory }
            // The kind's conflicts as it keeps them: found now, waiting still
            // and kept current, or no longer asked (plan 95 F1).
            state.conflicts.removeAll { $0.kind == id }
            state.conflicts += outcome.conflicts
            foundThisRun += outcome.found
        } catch {
            if Task.isCancelled { return }
            kindState = state.kinds[kind.id] ?? kindState
            kindState.failure = error.localizedDescription
        }
        state.kinds[kind.id] = kindState
    }

    /// Whether the account has CANFAR storage: asked until it says yes, and
    /// told the watcher when first known, or when it changes.
    private func knowStorage() async throws -> Bool {
        guard hasStorage != true else { return true }
        let has = try await remote.hasHome()
        if has != hasStorage {
            hasStorage = has
            await watcher?(.storage(has))
        }
        return has
    }

    // MARK: - The manifest

    /// The manifest: as last read when it has not changed, read again when
    /// it has, written when there is none and Verbinal's folders are there,
    /// and added to when one of them came after it. None for an account
    /// without CANFAR storage.
    private func currentManifest() async throws -> StorageManifest? {
        guard try await knowStorage() else { return nil }
        let root = try await remote.list(".verbinal") ?? []
        guard let item = root.first(where: { $0.name == "manifest.json" }) else { return try await firstManifest() }
        let manifest: StorageManifest
        // A stamp a build before kept, to the second: read once (plan 95 D17).
        if item.stamp == state.manifestStamp, state.manifestStamp?.toTheSecond == false, let data = state.manifest,
           let kept = try? StorageManifest.decode(data) {
            manifest = kept
        } else {
            let data = try await remote.read(StorageManifest.path)
            manifest = try StorageManifest.decode(data)
            state.manifestStamp = item.stamp
            state.manifest = data
        }
        return try await declaringFound(in: manifest, root: root)
    }

    /// The manifest, with the kinds of Verbinal's own data whose folder is
    /// there though it does not declare them — it was written before the
    /// folder was, when the person kept their first collection there
    /// (plan 40 A). One write declares them all. A folder in `.verbinal` is
    /// seen in its listing; one elsewhere is looked for once a sign-in. The
    /// kinds the person chooses are never declared this way.
    private func declaringFound(in manifest: StorageManifest, root: [StorageItem]) async throws -> StorageManifest {
        var found: [any StorageKind] = []
        for kind in catalog.kinds where kind.declaredWhenFound && !manifest.declares(kind.id) {
            let inVerbinal = kind.defaultFolder.hasPrefix(".verbinal/") ? String(kind.defaultFolder.dropFirst(".verbinal/".count)) : nil
            if let inVerbinal, !inVerbinal.contains("/") {
                if root.contains(where: { $0.isFolder && $0.name == inVerbinal }) { found.append(kind) }
            } else if lookedFor.insert(kind.id).inserted, try await remote.list(kind.defaultFolder) != nil {
                found.append(kind)
            }
        }
        guard !found.isEmpty else { return manifest }
        var latest = try await latestManifest() ?? manifest
        let adding = found.filter { !latest.declares($0.id) }
        guard !adding.isEmpty else { return latest }
        for kind in adding {
            latest.kinds[kind.id] = .init(folder: kind.defaultFolder, format: kind.format, since: now())
        }
        try await write(latest, why: "Verbinal declares in VOSpace the kinds of its data found there, for every device: "
                        + adding.map(\.id).joined(separator: ", "))
        return latest
    }

    /// No manifest: one declaring the kinds whose folders are there — the
    /// person's probes, runs, scripts and exports from before. Nothing when
    /// there are none: Verbinal makes no folder of its own for nothing.
    private func firstManifest() async throws -> StorageManifest? {
        var manifest = StorageManifest()
        for kind in catalog.kinds where kind.declaredWhenFound {
            if try await remote.list(kind.defaultFolder) != nil {
                manifest.kinds[kind.id] = .init(folder: kind.defaultFolder, format: kind.format, since: now())
            }
        }
        guard !manifest.kinds.isEmpty else { return nil }
        try await write(manifest, why: "Verbinal declares in VOSpace the kinds of its data kept there, for every device")
        return manifest
    }

    private func write(_ manifest: StorageManifest, why: String) async throws {
        let data = manifest.encoded()
        try await Initiator.$current.withValue(.app) {
            try await Cause.$current.withValue(Cause(why: why)) {
                try await remote.write(data, to: StorageManifest.path)
            }
        }
        let item = try await remote.list(".verbinal")?.first { $0.name == "manifest.json" }
        state.manifestStamp = item?.stamp
        state.manifest = data
    }

    /// Declares `kinds` in the manifest — the person keeps their work in
    /// VOSpace — or, with `declared` false, takes them out; their files
    /// stay. One write, whatever the number.
    func setDeclared(_ kindIDs: [String], _ declared: Bool) async throws {
        // One at a time (plan 44): two choices made at once each read the
        // manifest before the other wrote, and the second wrote over the first.
        let before = declaring
        let mine = Task { [before] in
            _ = await before?.result
            try await self.declare(kindIDs, declared)
        }
        declaring = mine
        try await mine.value
    }

    private func declare(_ kindIDs: [String], _ declared: Bool) async throws {
        guard try await knowStorage() else { throw NoStorage() }
        var manifest = try await latestManifest() ?? StorageManifest()
        let changing = kindIDs.compactMap { catalog.kind($0) }.filter { manifest.declares($0.id) != declared }
        guard !changing.isEmpty else { return }
        for kind in changing {
            if declared {
                manifest.kinds[kind.id] = .init(folder: kind.defaultFolder, format: kind.format, since: now())
            } else {
                manifest.kinds.removeValue(forKey: kind.id)
            }
        }
        let what = changing.map(\.id).joined(separator: ", ")
        try await write(manifest, why: declared
            ? "the person keeps their work in VOSpace, for every device: \(what)"
            : "the person no longer keeps their work in VOSpace (\(what)); its files stay")
        state.save(to: stateFile)
    }

    /// The manifest as it is now in VOSpace, read whatever was kept: a write
    /// starts from it, so another device's kinds are not lost.
    private func latestManifest() async throws -> StorageManifest? {
        guard try await remote.list(".verbinal")?.contains(where: { $0.name == "manifest.json" }) == true else { return nil }
        return try StorageManifest.decode(try await remote.read(StorageManifest.path))
    }

    /// The account has no CANFAR storage: nothing can be kept there.
    struct NoStorage: LocalizedError {
        var errorDescription: String? {
            String(localized: "Your account has no CANFAR storage, so your work stays on this Mac.")
        }
    }

    // MARK: - Status

    func status() async -> Status {
        let manifest = state.manifest.flatMap { try? StorageManifest.decode($0) }
        let kinds = StorageKindCatalog.order.compactMap { id -> KindStatus? in
            guard let kind = catalog.kind(id) else { return nil }
            let kept = state.kinds[id]
            return KindStatus(id: id, declared: manifest?.declares(id) ?? false,
                              folder: manifest?.kinds[id]?.folder ?? kind.defaultFolder,
                              items: kept?.items.count ?? 0, bytes: kept?.bytes ?? 0, lastSync: kept?.lastSync,
                              imported: kept?.imported ?? 0, sent: kept?.sent ?? 0, note: kept?.note, failure: kept?.failure,
                              state: .of(declared: manifest?.declares(id) ?? false, syncingNow: syncing == id,
                                         failure: kept?.failure, lastSync: kept?.lastSync))
        }
        return Status(hasStorage: hasStorage, hasManifest: manifest != nil, kinds: kinds, lastSync: state.lastSync,
                      lastFailure: state.lastFailure, running: running != nil, paused: state.paused, progress: progress,
                      conflicts: await titled(state.conflicts))
    }

    /// Each conflict named as its item reads here now, in the app's language:
    /// a conflict keeps the words it was found with, and those were English
    /// on a French Mac (QA 83, 83-H-1). One whose item the person removed
    /// here since is not listed: nothing of it is left to choose (plan 95).
    private func titled(_ conflicts: [SyncConflict]) async -> [SyncConflict] {
        var titles: [String: String] = [:]
        var gone: Set<String> = []
        for id in Set(conflicts.map(\.kind)) {
            guard let kind = catalog.kind(id) else { continue }
            let own = conflicts.filter { $0.kind == id }
            titles.merge(await kind.titles(of: own)) { first, _ in first }
            gone.formUnion(await kind.gone(of: own))
        }
        return conflicts.filter { !gone.contains($0.id) }.map { conflict in titles[conflict.id].map(conflict.titled) ?? conflict }
    }
}

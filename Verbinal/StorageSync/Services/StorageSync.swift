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

    private let remote: any StorageRemote
    /// Its line on the activity bar, which the model shows: what it asks of storage names it (plan 97 F2).
    nonisolated let line = SyncLine()
    /// Why the app syncs, by its own rule: what its runs record, as the bar says it.
    static let rule = "the storage sync: what another device kept comes to this Mac, and this Mac's changes go"
    private let catalog: StorageKindCatalog
    private let stateFile: URL
    private let now: @Sendable () -> Date
    private var state: StorageSyncState
    /// The pass under way; there until it and what it queued have ended.
    private var running: Task<Void, Never>?
    /// Whether that pass is of every kind.
    private var runningAll = false
    /// Those waiting for the sync under way, and what it queued, to end.
    private(set) var waiters: [CheckedContinuation<Void, Never>] = []
    /// What is held, one at a time, and who waits for it: a kind, for its
    /// sync or a choice on a conflict of its; the manifest, for a write.
    private var turns: [String: [CheckedContinuation<Void, Never>]] = [:]
    /// The collection a sync is on now.
    private var syncing: String?
    /// What changed while a sync ran: it goes when that sync ends (nil: every kind).
    private(set) var queued: Set<String>? = []
    /// The conflicts this run found (plan 45).
    private var foundThisRun = 0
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

    /// Signed out: nothing more runs, and no manifest is written.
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

    /// Syncs every declared kind, or only `kind`. While a sync is under way, a
    /// change goes when it ends (plan 44: a collection turned on then had no
    /// first sync). Any other reason waits for it to end, then runs what it did
    /// not cover, as its asker's; an automatic sync waits longer after each failure.
    func sync(_ reason: Reason, only kind: String? = nil) async {
        guard !stopped, state.paused == nil else { return }
        if let running {
            if reason == .changed {
                if let kind { queued?.insert(kind) } else { queued = nil }
                return
            }
            let covered = kind == nil && runningAll && !running.isCancelled
            await withCheckedContinuation { waiters.append($0) }
            if !covered { await sync(reason, only: kind) }
            return
        }
        if reason.isAutomatic, hasStorage == false { return }
        if reason.waitsOutFailures, state.failuresInARow > 0, failedBefore(kind),
           now().timeIntervalSince(state.lastSync ?? .distantPast) < Self.retryWait(after: state.failuresInARow) {
            return
        }
        var only: Set<String>? = kind.map { [$0] }
        var why = reason
        while true {
            let task = Self.attributed(why) { Task(priority: .background) { [only, why] in await self.run(why, only: only) } }
            running = task
            runningAll = only == nil
            await task.value
            guard !stopped, state.paused == nil, queued?.isEmpty != true else { break }
            only = queued
            queued = []
            why = .changed
        }
        running = nil
        let waited = waiters
        waiters = []
        waited.forEach { $0.resume() }
    }

    /// Whose work a run is (plan 97 F1, D1). One asked for is its asker's, as the caller's context carries
    /// it; any other is the app's, by its rule. A task inherits its starter's context: a run woken by an
    /// assistant's change carried that change's proposal and session, so the app's sync was told as the
    /// assistant's own (`mine`), and what a running sync took on after it ran as its starter's.
    static func attributed<T>(_ reason: Reason, _ start: () -> T) -> T {
        guard reason != .asked else { return start() }
        return WorkContext.apps(rule).begin { SyncAsker.$current.withValue(nil) { start() } }
    }

    /// Whether what a sync of `kind` — nil: of all — would do failed last time.
    /// One collection's failure does not hold back another's changes.
    private func failedBefore(_ kind: String?) -> Bool {
        guard state.lastFailure == nil, let kind else { return true }
        return state.kinds[kind]?.failure != nil
    }

    /// How long to wait after failures in a row: 1, 2, 4 … minutes, at most 30.
    static func retryWait(after failuresInARow: Int) -> TimeInterval {
        min(30 * 60, 60 * pow(2, Double(max(0, failuresInARow - 1))))
    }

    // MARK: - One at a time

    /// Waits for `key`, and holds it until `give`: first come, first served.
    private func take(_ key: String) async {
        guard turns[key] != nil else {
            turns[key] = []
            return
        }
        await withCheckedContinuation { turns[key]?.append($0) }
    }

    private func give(_ key: String) {
        guard var waiting = turns[key], !waiting.isEmpty else {
            turns[key] = nil
            return
        }
        let next = waiting.removeFirst()
        turns[key] = waiting
        next.resume()
    }

    private static let manifestTurn = "manifest"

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
                // A choice on one of its conflicts is applied first, or after.
                await take(id)
                defer { give(id) }
                guard !Task.isCancelled, !stopped else { break }
                syncing = id
                let moved = await sync(kind, declared: declared)
                syncing = nil
                progress = nil
                imported += moved.imported
                sent += moved.sent
                if failure == nil { failure = moved.failure }
            }
            // Paused or signed out halfway: neither a sync that went nor one that failed.
            if !cutShort {
                state.lastSync = now()
                state.lastFailure = nil
                // Another collection's failure, left as it was by a sync of this one, still counts.
                let failing = state.kinds.contains { $0.value.failure != nil && manifest?.kinds[$0.key] != nil }
                state.failuresInARow = failure != nil ? state.failuresInARow + 1 : failing ? state.failuresInARow : 0
            }
        } catch {
            if !cutShort {
                state.lastSync = now()
                state.lastFailure = error.localizedDescription
                state.failuresInARow += 1
                failure = error.localizedDescription
                Self.logger.notice("sync failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        syncing = nil
        progress = nil
        state.save(to: stateFile)
        await watcher?(.ended(imported: imported, sent: sent, failure: failure, paused: state.paused != nil,
                              found: foundThisRun, toChoose: state.conflicts.count))
    }

    /// Whether the run under way was paused, or its sign-in ended.
    private var cutShort: Bool { Task.isCancelled || stopped || state.paused != nil }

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
        guard let kindID = state.conflicts.first(where: { $0.id == id })?.kind else { return }
        // Not while the kind syncs, nor twice over: the sync, or the choice before, ends first.
        await take(kindID)
        defer { give(kindID) }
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

    /// What this run moved of the kind, and why it failed, if it did.
    private typealias Moved = (imported: Int, sent: Int, failure: String?)

    private func sync(_ kind: any StorageKind, declared: StorageManifest.Kind) async -> Moved {
        var kindState = state.kinds[kind.id] ?? .init()
        guard declared.format <= kind.format else {
            kindState.note = String(localized: "written by a newer Verbinal (format \(declared.format)): left as it is")
            (kindState.imported, kindState.sent, kindState.failure) = (0, 0, nil)
            state.kinds[kind.id] = kindState
            return (0, 0, nil)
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
            if Task.isCancelled { return (0, 0, nil) }
            // The kind's conflicts and memory as it keeps them: found now,
            // waiting still and kept current, or no longer asked (plan 95 F1).
            // Kept first: what it did stands, whatever the listing below says.
            state.conflicts.removeAll { $0.kind == id }
            state.conflicts += outcome.conflicts
            foundThisRun += outcome.found
            // What it sent changed the folder: look again, so the next sync
            // does not take its own writes for someone else's.
            var seen = items
            if outcome.sent > 0 {
                do {
                    seen = (try await remote.list(folder) ?? items).filter { !$0.isFolder }
                } catch {
                    // As listed before: what it sent is read once at the next sync.
                    Self.logger.notice("\(id, privacy: .public): not listed after sending: \(error.localizedDescription, privacy: .public)")
                }
            }
            kindState.items = Self.known(listed: items, seen: seen, written: await writes.sizes, own: await own.stamps,
                                         in: folder)
            kindState.bytes = seen.compactMap(\.size).reduce(0, +)
            kindState.lastSync = now()
            kindState.imported = outcome.imported
            kindState.sent = outcome.sent
            kindState.note = outcome.note
            kindState.failure = nil
            if let memory = outcome.memory { kindState.memory = memory }
        } catch {
            if Task.isCancelled { return (0, 0, nil) }
            kindState = state.kinds[kind.id] ?? kindState
            kindState.failure = error.localizedDescription
            (kindState.imported, kindState.sent) = (0, 0)
        }
        state.kinds[kind.id] = kindState
        return (kindState.imported, kindState.sent, kindState.failure)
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
        // Its reads and writes, and a choice of what to keep, one at a time.
        await take(Self.manifestTurn)
        defer { give(Self.manifestTurn) }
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
            } else if !lookedFor.contains(kind.id) {
                // Looked for once it has been listed: a listing that failed is tried again.
                if try await remote.list(kind.defaultFolder) != nil { found.append(kind) }
                lookedFor.insert(kind.id)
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
        guard !stopped else { throw CancellationError() }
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
        await take(Self.manifestTurn)
        defer { give(Self.manifestTurn) }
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

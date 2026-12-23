// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O3 (ProjectSaveOracleTests): read docs/oracles.md before changing it.

import Foundation
import Observation
import os
import VerbinalKit

/// Remote Analysis's projects (plan 55 tier 1.3, plan 69): where they can be kept, which
/// there are, the one open, and its saving. CANFAR storage first; on this
/// Mac when the person is signed out, has no storage, or chooses so — said
/// once. A project in storage is cached here, so it opens offline and its
/// edits go up when the network is back, merged by revision (plan 45).
@Observable
@MainActor
final class SpecProjectStore {
    /// Whether projects can go to the person's storage, and why not.
    enum Storage: Equatable {
        case signedOut
        /// Signed in; the account's storage not known yet.
        case checking
        /// Signed in to an account without CANFAR storage.
        case none
        case available
    }

    struct Entry: Equatable, Identifiable {
        let name: String
        let place: SpecProjectPlace
        var id: String { "\(place.rawValue)/\(name)" }
    }

    enum Status: Equatable {
        case idle
        case saving
        case saved(Date)
        /// Kept here; it goes to storage when the network is back.
        case waiting(String)
        case failed(String)
    }

    struct Open: Equatable {
        let entry: Entry
        var project: SpecProject
        /// The revision last read or written.
        var rev: Int
        /// The project as storage had it then: the merge's base.
        var base: SpecProject?
    }

    private(set) var storage = Storage.signedOut
    private(set) var entries: [Entry] = []
    /// The projects' titles, by entry, as their files say them (plan 67).
    var titles: [String: String] = [:]
    /// The projects in storage are being listed.
    private(set) var listing = false
    /// Storage could not be listed: its projects are those this Mac kept.
    private(set) var storageUnreachable = false
    /// Written by this store's own files alone, as `status` is.
    var open: Open?
    var status = Status.idle
    /// The saves on the activity bar: a slow one, a failed one (2026-11-28).
    @ObservationIgnored let saveActivity = RepeatedWork(.analysis)
    /// "Kept on this Mac" has been said, as the bar observes it.
    private(set) var saidKeptHere = false
    /// The copy on this Mac of the project open from storage, which the
    /// person may remove now that storage has it: the same project — made
    /// at the same moment — under its name, or under its name from before
    /// names were kept as storage takes them. Never one made apart under a
    /// name like it (plan 55 2.9: found live, 2026-11-09 — "NGC 6720 North"
    /// with its runs was offered for removal as the copy of a new
    /// "NGC_6720_North").
    var macCopyOfOpen: Entry?
    /// The last save asked for: each waits for the one before it, so no two
    /// write at once from one revision.
    @ObservationIgnored private var lastSave: Task<Void, Never>?
    /// What each project's last save wrote: the revision and base of one left
    /// while a later save waits.
    @ObservationIgnored private var written: [String: (rev: Int, base: SpecProject?)] = [:]
    /// The latest open, create or close: an earlier open whose read ends after
    /// it never takes its place.
    @ObservationIgnored private var opening = 0
    /// The listing asked for and not yet begun, and the latest one.
    @ObservationIgnored private var nextListing: Task<Void, Never>?
    @ObservationIgnored private var lastListing: Task<Void, Never>?

    @ObservationIgnored private var storagePlace: (any ProjectPlace)?
    /// The person's storage, for a project's files kept there (`vos:`).
    @ObservationIgnored private(set) var remote: (any StorageRemote)?
    @ObservationIgnored private var hasStorage: () -> Bool? = { nil }
    @ObservationIgnored let macPlace: any LocalProjectPlace
    @ObservationIgnored private let persistence: DiskPersistence<DeviceState>?
    @ObservationIgnored let changes: ChangeLog
    @ObservationIgnored private(set) var device: DeviceState

    /// What this Mac keeps of the projects: its id for revisions, storage
    /// projects as last read (to open offline, and as the merge's base),
    /// and bookmarks to the person's own files.
    struct DeviceState: Codable, Equatable {
        var device = SyncDevice.new()
        var cached: [String: Cached] = [:]
        var bookmarks: [String: Data] = [:]
        /// "Kept on this Mac" has been said.
        var saidKeptHere = false
        /// Whose storage `cached` is, and other accounts' copies, set aside
        /// with their unsent edits until they sign in again. Optional: files
        /// written before them still read.
        var account: String?
        var others: [String: [String: Cached]]?

        struct Cached: Codable, Equatable {
            var data: Data
            /// Edits made while storage could not be reached.
            var unsent = false
            /// Theirs unsent: the project file storage had when they were
            /// made, their merge's base (plan 95 O3, P5).
            var base: Data?
        }
    }

    init(mac: (any LocalProjectPlace)? = nil, persistence: DiskPersistence<DeviceState>? = SpecProjectStore.productionPersistence,
         changes: ChangeLog = .shared) {
        macPlace = mac ?? MacProjectPlace.standard
        self.persistence = persistence
        self.changes = changes
        if case .value(let stored)? = persistence?.readResult() { device = stored } else { device = DeviceState() }
        saidKeptHere = device.saidKeptHere
    }

    nonisolated static let productionPersistence: DiskPersistence<DeviceState>? = AppSupport.isTestHost ? nil
        : DiskPersistence(subdirectory: "Verbinal", fileName: "spec_projects.json",
                          logger: Logger(subsystem: "com.codebg.Verbinal", category: "SpecProjects"))

    // MARK: - Where projects go

    /// Signed in: projects can go to storage when the account has it.
    func signedIn(remote: any StorageRemote, account: String? = nil, hasStorage: @escaping () -> Bool?) {
        if let account { keepCopies(of: account) }
        storagePlace = StorageProjectPlace(remote: remote)
        self.remote = remote
        self.hasStorage = hasStorage
        refreshStorage()
        answerWatch += 1
        watchStorageAnswer(answerWatch)
    }

    /// Which sign-in's watch is current: an earlier one stops at its next change.
    @ObservationIgnored private var answerWatch = 0

    /// The account's storage is known after sign-in, when the sync has asked:
    /// the projects there are listed then — Open Project showed this Mac's
    /// alone until something else listed them again (found live, 2026-11-09).
    private func watchStorageAnswer(_ watch: Int) {
        withObservationTracking {
            _ = hasStorage()
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self, watch == self.answerWatch, self.storagePlace != nil else { return }
                let before = self.storage
                self.refreshStorage()
                // Watching again before the listing: an answer given while it runs is heard.
                self.watchStorageAnswer(watch)
                if self.storage != before { await self.refresh() }
            }
        }
    }

    func signedOut() {
        answerWatch += 1
        storagePlace = nil
        remote = nil
        hasStorage = { nil }
        storage = .signedOut
        listing = false
        storageUnreachable = false
        entries.removeAll { $0.place == .storage }
    }

    /// This Mac's copies of storage's projects are one account's: another's are
    /// set aside, never shown, merged or sent as this one's, and one of its
    /// projects left open is closed.
    private func keepCopies(of account: String) {
        guard device.account != account else { return }
        if let previous = device.account {
            var others = device.others ?? [:]
            others[previous] = device.cached
            device.cached = others.removeValue(forKey: account) ?? [:]
            device.others = others
            titles = titles.filter { !$0.key.hasPrefix("\(SpecProjectPlace.storage.rawValue)/") }
            written = [:]
            if open?.entry.place == .storage { close() }
        }
        device.account = account
        persist()
    }

    /// What the account says now about its storage.
    func refreshStorage() {
        guard storagePlace != nil else { storage = .signedOut; return }
        switch hasStorage() {
        case true?: storage = .available
        case false?: storage = .none
        case nil: storage = .checking
        }
    }

    /// What the list of projects waits on, or why storage's are not all
    /// there: said where the person chooses one, so a list of this Mac's
    /// alone does not read as all there are (the person, 2026-11-09).
    var listNote: String? {
        switch storage {
        case .checking: return String(localized: "Checking your CANFAR storage: its projects show here when it answers")
        case .available where listing: return String(localized: "Loading the projects in your CANFAR storage…")
        case .available where storageUnreachable:
            return String(localized: "Your CANFAR storage cannot be reached: its projects as this Mac last saw them")
        default: return nil
        }
    }

    /// The list is still coming.
    var listIsLoading: Bool { storage == .checking || (storage == .available && listing) }

    /// Where a new project goes unless the person says otherwise.
    var defaultPlace: SpecProjectPlace { storage == .available ? .storage : .mac }

    /// Why a project cannot go to storage now; nil when it can.
    var storageUnavailable: String? {
        switch storage {
        case .available: nil
        case .signedOut: String(localized: "Signed out: projects are kept on this Mac. Sign in to keep them in your CANFAR storage.")
        case .checking: String(localized: "Your CANFAR storage is being checked: for now, projects are kept on this Mac.")
        case .none: String(localized: "Your account has no CANFAR storage: projects are kept on this Mac.")
        }
    }

    /// "Kept on this Mac" is said once, then the badge says it.
    func keptHereSaid() {
        saidKeptHere = true
        device.saidKeptHere = true
        persist()
    }

    // MARK: - The projects there are

    /// Askers before a listing begins share it; one asked while it runs has
    /// the next, so each sees what was there when it asked.
    func refresh() async {
        if let nextListing { return await nextListing.value }
        let before = lastListing
        let task = Task {
            await before?.value
            nextListing = nil
            await list()
        }
        nextListing = task
        lastListing = task
        await task.value
    }

    private func list() async {
        refreshStorage()
        var found = ((try? await macPlace.projects()) ?? []).map { Entry(name: $0, place: .mac) }
        if storage == .available, let storagePlace {
            listing = true
            let signIn = answerWatch
            let kept = Set(device.cached.keys)
            let names = try? await storagePlace.projects()
            // Signed out, or in again, while it was read: that sign-in's projects, not this one's.
            guard signIn == answerWatch else { return }
            if let names {
                found += names.map { Entry(name: $0, place: .storage) }
                storageUnreachable = false
                prune(kept, keeping: names)
            } else {
                // Offline: the projects this Mac has cached.
                found += device.cached.keys.compactMap { key in
                    key.hasPrefix("storage/") ? Entry(name: String(key.dropFirst(8)), place: .storage) : nil
                }
                storageUnreachable = true
            }
            listing = false
        }
        entries = found.sorted { ($0.name.lowercased(), $0.place.rawValue) < ($1.name.lowercased(), $1.place.rawValue) }
        await readTitles()
        await findMacCopy()
    }

    /// Copies of projects storage no longer lists — deleted elsewhere — go;
    /// one with edits not yet sent stays.
    private func prune(_ kept: Set<String>, keeping names: [String]) {
        let listed = Set(names.map { Entry(name: $0, place: .storage).id })
        let gone = kept.subtracting(listed).filter { device.cached[$0]?.unsent == false }
        guard !gone.isEmpty else { return }
        for id in gone { device.cached[id] = nil }
        persist()
    }

    // MARK: - One project

    /// Where projects of `kind` are kept; storage refused, with why, when it cannot be.
    func place(_ kind: SpecProjectPlace) throws -> any ProjectPlace {
        switch kind {
        case .mac: return macPlace
        case .storage:
            guard storage == .available, let storagePlace else {
                throw Problem(.refused, storageUnavailable ?? String(localized: "Your CANFAR storage cannot be reached"))
            }
            return storagePlace
        }
    }

    /// Where `entry`'s `project.json` is: its path in the person's storage, or on this Mac.
    func location(of entry: Entry) -> String {
        entry.place == .mac ? macPlace.location(entry.name) : StorageProjectPlace.path(entry.name)
    }

    /// Makes `project` in `kind`, and opens it — a change, recorded as one.
    /// `preflighted`: the caller has just listed the projects and found the title free.
    func create(_ project: SpecProject, in kind: SpecProjectPlace, preflighted: Bool = false) async throws {
        var project = project
        project.title = project.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let why = Self.problem(with: project.title) { throw Problem(.refused, why, retry: false) }
        if !preflighted {
            await refresh()
            if let why = await titleTaken(project.title, in: kind) { throw Problem(.refused, why, retry: false) }
        }
        // Its folder, as storage takes the title; one taken some other way takes the time, never a number (D6).
        var folder = Self.keptName(project.title)
        if existing(named: folder) != nil { folder += "_" + Self.stamp(Date()) }
        let entry = Entry(name: folder, place: kind)
        // The title as the person typed it; the folder, as storage takes a name (plan 67).
        let file = SpecProjectFile(project: project, rev: 1, device: device.device)
        let place = try place(kind)
        let what = kind == .storage ? "the project “\(entry.name)” in your CANFAR storage at \(place.location(entry.name))"
            : "the project “\(entry.name)” on this Mac"
        try await changes.run("create_project", what) { try await place.write(try file.data(), entry.name) }
        if kind == .storage { cache(file, entry, unsent: false) }
        opening += 1
        open = Open(entry: entry, project: project, rev: 1, base: kind == .storage ? project : nil)
        status = .saved(Date())
        await refresh()
    }

    /// Reads `entry` and makes it the open project; from this Mac's copy
    /// when storage cannot be reached.
    @discardableResult
    func open(_ entry: Entry) async throws -> SpecProject {
        opening += 1
        let request = opening
        let data: Data?
        var reached = true
        do {
            data = try await place(entry.place).read(entry.name)
        } catch {
            // Storage out of reach: this Mac's copy, when it has one.
            guard entry.place == .storage, let cached = device.cached[entry.id] else { throw error }
            reached = false
            data = cached.data
        }
        guard let data else { throw Problem(.notFound, String(localized: "No project “\(entry.name)” there"), retry: false) }
        // Outside the reading's catch: a file this Verbinal cannot read is said so, never taken for storage out of reach.
        let file = try SpecProjectFile(data: data)
        guard request == opening else { throw ProjectOpenSuperseded() }
        if !reached { status = .waiting(String(localized: "Opened from this Mac's copy: your storage cannot be reached")) }
        // Edits kept here while storage could not be reached, with their base. Storage reached: opened as this
        // Mac has them and sent now, merged by their base; storage's copy had been opened, the edits dropped (P5).
        let kept = entry.place == .storage ? device.cached[entry.id].flatMap { $0.unsent ? $0 : nil } : nil
        let keptBase = kept?.base.flatMap { try? SpecProjectFile(data: $0).project }
        if reached, let kept, let mine = try? SpecProjectFile(data: kept.data) {
            open = Open(entry: entry, project: mine.project, rev: mine.rev, base: keptBase)
            await save(mine.project, force: true)
            await findMacCopy()
            guard request == opening else { throw ProjectOpenSuperseded() }
            return open?.project ?? mine.project
        }
        if reached {
            if entry.place == .storage { cache(file, entry, unsent: false) }
            status = .idle
        }
        // Opened from this Mac's unsent copy, its base stays theirs: never the copy itself.
        open = Open(entry: entry, project: file.project, rev: file.rev,
                    base: entry.place == .storage ? keptBase ?? file.project : nil)
        await findMacCopy()
        return file.project
    }

    /// Says why something the person asked of the open project — `what` —
    /// was not done, when the place they asked is gone: on the activity bar,
    /// and by the project's title (2026-11-28: no line of its own there).
    func tell(_ why: String, about what: String) {
        status = .failed(why)
        TaskRegistry.shared.begin(.analysis, what).fail(why)
    }

    func close() {
        opening += 1
        open = nil
        macCopyOfOpen = nil
        status = .idle
    }

    /// Writes the open project as `project`: one revision on. In storage,
    /// another device's revision is merged first (plan 45: the field merge,
    /// storage's where both changed the same field); offline, it is kept here
    /// and sent with the next save. One save writes at a time.
    /// `force`: written again though nothing changed — the activity bar's Retry.
    func save(_ project: SpecProject, force: Bool = false) async {
        guard var current = open, force || project != current.project || isUnsent(current.entry) else { return }
        current.project = project
        open = current
        status = .saving
        let before = lastSave
        let turn = Task {
            await before?.value
            await write(project, of: current, force: force)
        }
        lastSave = turn
        await turn.value
    }

    /// Every save asked for so far has ended.
    func settleSaves() async { await lastSave?.value }

    /// One save's turn. Of the project still open, what it holds now is
    /// written; of one left meanwhile, `snapshot`.
    private func write(_ snapshot: SpecProject, of asked: Open, force: Bool) async {
        var current = asked
        if let open, open.entry == asked.entry {
            current = open
        } else {
            if let last = written[asked.entry.id], last.rev > current.rev { (current.rev, current.base) = (last.rev, last.base) }
            current.project = snapshot
        }
        let project = current.project
        let inStorage = current.entry.place == .storage
        if open?.entry == current.entry { status = .saving }
        // How it ended, on the activity bar: slow, failed, or waiting for storage.
        let number = saveActivity.began(inStorage ? String(localized: "Save “\(project.title)” to your storage")
                                                  : String(localized: "Save “\(project.title)”"))
        func ended(_ outcome: Status) {
            if open?.entry == current.entry { status = outcome }
            let why: String? = switch outcome {
            case .failed(let why), .waiting(let why): why
            default: nil
            }
            saveActivity.ended(number, failed: why) { [weak self] in
                Task { await self?.saveAgain() }
            }
        }
        do {
            let place = try place(current.entry.place)
            var next = project
            var rev = current.rev
            if inStorage {
                // Gone from storage since it was read — deleted on another device, or in Storage: never
                // written back by a save from here (plan 67 §6). What this Mac has stays open.
                guard let data = try await place.read(current.entry.name) else {
                    return ended(.failed(String(localized: "“\(project.title)” is no longer in your CANFAR storage — deleted on another device, or in Storage — and is not saved there again.")))
                }
                let theirs = try SpecProjectFile(data: data)
                // Two devices writing at once from one revision give the same number: the writer tells them apart.
                if theirs.rev > current.rev || (theirs.rev == current.rev && theirs.device != device.device.id) {
                    next = try SpecProjectFile.merge(base: current.base, mine: project, theirs: theirs.project)
                }
                rev = max(rev, theirs.rev)
            }
            let file = SpecProjectFile(project: next, rev: rev + 1, device: device.device)
            try await place.write(try file.data(), current.entry.name)
            titles[current.entry.id] = next.title
            written[current.entry.id] = (file.rev, inStorage ? next : nil)
            if inStorage { cache(file, current.entry, unsent: false) }
            if let now = open, now.entry == current.entry {
                // Edited while this was on its way: the edits stay, over what was written, for the save waiting.
                var kept = next
                if now.project != project {
                    kept = next == project ? now.project
                        : (try? SpecProjectFile.merge(base: project, mine: now.project, theirs: next)) ?? now.project
                }
                open = Open(entry: current.entry, project: kept, rev: file.rev, base: inStorage ? next : nil)
            }
            ended(.saved(Date()))
        } catch let newer as SpecProjectFile.Newer {
            // Storage's is of a format this Verbinal cannot read (plan 67 3.2): never written over. This Mac's
            // changes stay here, and the reason is said — it is not that storage cannot be reached.
            keepUnsent(current)
            ended(.failed(newer.localizedDescription))
        } catch {
            guard inStorage else { return ended(.failed(Problem(error).message)) }
            keepUnsent(current)
            // A refusal, or a file that cannot be read, does not pass when storage answers.
            let lasting = error is DecodingError || error is CocoaError || (error as? Problem)?.kind == .refused
            ended(lasting ? .failed(Problem(error).message)
                  : .waiting(String(localized: "Kept on this Mac; it goes to your storage when it can be reached")))
        }
    }

    /// The open project written again, as it is: Retry on the activity bar.
    func saveAgain() async {
        guard let open else { return }
        await save(open.project, force: true)
    }

    private func isUnsent(_ entry: Entry) -> Bool { device.cached[entry.id]?.unsent == true }

    /// The base of edits kept unsent: the one they had, when they were kept unsent before.
    private func unsentBase(_ current: Open) -> Data? {
        if let kept = device.cached[current.entry.id], kept.unsent, let base = kept.base { return base }
        return current.base.flatMap { try? SpecProjectFile(project: $0, rev: current.rev, device: device.device).data() }
    }

    /// Edits storage does not have, kept here with their base.
    private func keepUnsent(_ current: Open) {
        let file = SpecProjectFile(project: current.project, rev: current.rev, device: device.device)
        cache(file, current.entry, unsent: true, base: unsentBase(current))
    }

    func cache(_ file: SpecProjectFile, _ entry: Entry, unsent: Bool, base: Data? = nil) {
        guard let data = try? file.data() else { return }
        device.cached[entry.id] = DeviceState.Cached(data: data, unsent: unsent, base: base)
        persist()
    }

    // MARK: - The person's own files

    /// Remembers how to open `url` again, under `identity`.
    func remember(_ url: URL, as identity: String) {
        guard !FileOrigins.isPortable(identity), device.bookmarks[identity] == nil else { return }
        #if os(macOS)
        let options: URL.BookmarkCreationOptions = [.withSecurityScope]
        #else
        let options: URL.BookmarkCreationOptions = []
        #endif
        guard let bookmark = try? url.bookmarkData(options: options, includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        device.bookmarks[identity] = bookmark
        persist()
    }

    /// A file of the person's this Mac can open again; nil when it cannot.
    func bookmarked(_ identity: String) -> URL? {
        guard let bookmark = device.bookmarks[identity] else { return nil }
        #if os(macOS)
        let options: URL.BookmarkResolutionOptions = [.withSecurityScope]
        #else
        let options: URL.BookmarkResolutionOptions = []
        #endif
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, options: options, relativeTo: nil, bookmarkDataIsStale: &stale)
        else { return nil }
        // Stale: still resolved this time, maybe not the next; made again.
        if stale {
            let scoped = url.startAccessingSecurityScopedResource()
            device.bookmarks[identity] = nil
            remember(url, as: identity)
            if device.bookmarks[identity] == nil { device.bookmarks[identity] = bookmark }
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        return url
    }

    /// Forgets what this Mac keeps of a project deleted: its cached copy
    /// and its title.
    func forget(_ entry: Entry) {
        device.cached[entry.id] = nil
        titles[entry.id] = nil
        persist()
    }

    private func persist() {
        _ = persistence?.write(device)
    }
}

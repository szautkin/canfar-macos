// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os
import VerbinalKit

/// Spec Viewer's projects (plan 55 tier 1.3): where they can be kept, which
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
    /// The projects in storage are being listed.
    private(set) var listing = false
    /// Storage could not be listed: its projects are those this Mac kept.
    private(set) var storageUnreachable = false
    private(set) var open: Open?
    private(set) var status = Status.idle

    @ObservationIgnored private var storagePlace: (any ProjectPlace)?
    /// The person's storage, for a project's files kept there (`vos:`).
    @ObservationIgnored private(set) var remote: (any StorageRemote)?
    @ObservationIgnored private var hasStorage: () -> Bool? = { nil }
    @ObservationIgnored private let macPlace: any LocalProjectPlace
    @ObservationIgnored private let persistence: DiskPersistence<DeviceState>?
    @ObservationIgnored private let changes: ChangeLog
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

        struct Cached: Codable, Equatable {
            var data: Data
            /// Edits made while storage could not be reached.
            var unsent = false
        }
    }

    init(mac: (any LocalProjectPlace)? = nil, persistence: DiskPersistence<DeviceState>? = SpecProjectStore.productionPersistence,
         changes: ChangeLog = .shared) {
        macPlace = mac ?? MacProjectPlace.standard
        self.persistence = persistence
        self.changes = changes
        if case .value(let stored)? = persistence?.readResult() { device = stored } else { device = DeviceState() }
    }

    nonisolated static let productionPersistence: DiskPersistence<DeviceState>? = AppSupport.isTestHost ? nil
        : DiskPersistence(subdirectory: "Verbinal", fileName: "spec_projects.json",
                          logger: Logger(subsystem: "com.codebg.Verbinal", category: "SpecProjects"))

    // MARK: - Where projects go

    /// Signed in: projects can go to storage when the account has it.
    func signedIn(remote: any StorageRemote, hasStorage: @escaping () -> Bool?) {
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
                if self.storage != before { await self.refresh() }
                self.watchStorageAnswer(watch)
            }
        }
    }

    func signedOut() {
        answerWatch += 1
        storagePlace = nil
        remote = nil
        hasStorage = { nil }
        storage = .signedOut
        entries.removeAll { $0.place == .storage }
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
        device.saidKeptHere = true
        persist()
    }

    // MARK: - The projects there are

    func refresh() async {
        refreshStorage()
        var found = ((try? await macPlace.projects()) ?? []).map { Entry(name: $0, place: .mac) }
        if storage == .available, let storagePlace {
            listing = true
            if let names = try? await storagePlace.projects() {
                found += names.map { Entry(name: $0, place: .storage) }
                storageUnreachable = false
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
        await findMacCopy()
    }

    /// The projects that hold any of `identities` (plan 67 3.5), from their
    /// files: this Mac's read here; storage's from this Mac's copy when it
    /// has one, else read there. One that cannot be read is passed over.
    func entries(holding identities: [String]) async -> [Entry] {
        let wanted = Set(identities)
        var found: [Entry] = []
        for entry in entries {
            guard let file = await file(of: entry) else { continue }
            if file.project.sources.contains(where: { wanted.contains($0.identity) }) { found.append(entry) }
        }
        return found
    }

    /// `entry`'s file: this Mac's read here; storage's from this Mac's copy
    /// when it has one, else read there. Nil when it cannot be read.
    func file(of entry: Entry) async -> SpecProjectFile? {
        var data = entry.place == .storage ? device.cached[entry.id]?.data : nil
        if data == nil { data = try? await place(entry.place).read(entry.name) }
        return data.flatMap { try? SpecProjectFile(data: $0) }
    }

    /// The project of `name`, in either place, as kept: one name, one
    /// project — a name like another's would read as its copy.
    func existing(named name: String) -> Entry? {
        let kept = Self.keptName(name)
        return entries.first { Self.keptName($0.name).caseInsensitiveCompare(kept) == .orderedSame }
    }

    /// A folder's time, when its name is taken: the same on every Mac (UTC).
    nonisolated static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }

    /// Why `name` cannot name a project; nil when it can.
    nonisolated static func problem(with name: String) -> String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return String(localized: "Name the project") }
        if keptName(name).isEmpty { return String(localized: "A project's name needs a letter or a digit") }
        return nil
    }

    /// The name a project named `name` is kept under, here and in storage
    /// alike: its folder's, one CANFAR storage can take (`StorageName`) —
    /// "NGC 6720 North" is kept as "NGC_6720_North".
    nonisolated static func keptName(_ name: String) -> String {
        StorageName.safe(name.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: - One project

    private func place(_ kind: SpecProjectPlace) throws -> any ProjectPlace {
        switch kind {
        case .mac: return macPlace
        case .storage:
            guard storage == .available, let storagePlace else {
                throw Problem(.refused, storageUnavailable ?? String(localized: "Your CANFAR storage cannot be reached"))
            }
            return storagePlace
        }
    }

    /// Where `entry`'s `project.json` is: its path in the person's storage,
    /// or on this Mac.
    func location(of entry: Entry) -> String {
        entry.place == .mac ? macPlace.location(entry.name) : StorageProjectPlace.path(entry.name)
    }

    /// Makes `project` in `kind`, and opens it — a change, recorded as one.
    func create(_ project: SpecProject, in kind: SpecProjectPlace) async throws {
        if let why = Self.problem(with: project.title) { throw Problem(.refused, why, retry: false) }
        await refresh()
        // One title, one project (plan 67 D6): the same as storage writes it, whatever its case — a
        // project's file says its title; one that cannot be read, its folder.
        let same = Self.keptName(project.title).lowercased()
        for there in entries {
            let title = await file(of: there)?.project.title ?? there.name
            guard Self.keptName(title).lowercased() == same else { continue }
            // The person's own date: a title is read by them (a folder's time is UTC, the same on every Mac).
            let today = Date().formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
            let offered = "\(project.title.trimmingCharacters(in: .whitespacesAndNewlines)) \(today)"
            let why = there.place == kind ? String(localized: "There is a project “\(title)” there already: one name, one project. Name it “\(offered)”?")
                : there.place == .mac ? String(localized: "There is a project “\(title)” on this Mac already: one name, one project. Name it “\(offered)”?")
                : String(localized: "There is a project “\(title)” in your CANFAR storage already: one name, one project. Name it “\(offered)”?")
            throw Problem(.refused, why, retry: false)
        }
        // Its folder, as storage takes the title; one taken some other way takes the time, never a number (D6).
        var folder = Self.keptName(project.title)
        if existing(named: folder) != nil { folder += "_" + Self.stamp(Date()) }
        let entry = Entry(name: folder, place: kind)
        // The title as the person typed it; the folder, as storage takes a name (plan 67).
        let named = project
        let file = SpecProjectFile(project: named, rev: 1, device: device.device)
        let place = try place(kind)
        let what = kind == .storage ? "the Spec Viewer project “\(entry.name)” in your CANFAR storage at \(place.location(entry.name))"
            : "the Spec Viewer project “\(entry.name)” on this Mac"
        try await changes.run("create_spec_project", what) { try await place.write(try file.data(), entry.name) }
        if kind == .storage { cache(file, entry, unsent: false) }
        open = Open(entry: entry, project: named, rev: 1, base: kind == .storage ? named : nil)
        status = .saved(Date())
        await refresh()
    }

    /// Reads `entry` and makes it the open project; from this Mac's copy
    /// when storage cannot be reached.
    @discardableResult
    func open(_ entry: Entry) async throws -> SpecProject {
        var file: SpecProjectFile?
        do {
            if let data = try await place(entry.place).read(entry.name) { file = try SpecProjectFile(data: data) }
        } catch where entry.place == .storage {
            if let cached = device.cached[entry.id] { file = try SpecProjectFile(data: cached.data) }
            status = .waiting(String(localized: "Opened from this Mac's copy: your storage cannot be reached"))
        }
        guard let file else { throw Problem(.notFound, String(localized: "No project “\(entry.name)” there"), retry: false) }
        if entry.place == .storage, case .waiting = status {} else {
            if entry.place == .storage { cache(file, entry, unsent: false) }
            status = .idle
        }
        open = Open(entry: entry, project: file.project, rev: file.rev, base: entry.place == .storage ? file.project : nil)
        await findMacCopy()
        return file.project
    }

    func close() {
        open = nil
        macCopyOfOpen = nil
        status = .idle
    }

    /// Writes the open project as `project`: one revision on. In storage,
    /// a newer revision from another device is merged first (plan 45: the
    /// field merge, storage's where both changed the same field); offline,
    /// it is kept here and sent with the next save.
    func save(_ project: SpecProject) async {
        guard var current = open, project != current.project || isUnsent(current.entry) else { return }
        current.project = project
        open = current
        status = .saving
        do {
            let place = try place(current.entry.place)
            var next = project
            var rev = current.rev
            if current.entry.place == .storage, let data = try await place.read(current.entry.name) {
                let theirs = try SpecProjectFile(data: data)
                if theirs.rev > current.rev {
                    next = try SpecProjectFile.merge(base: current.base, mine: project, theirs: theirs.project)
                }
                rev = max(rev, theirs.rev)
            }
            let file = SpecProjectFile(project: next, rev: rev + 1, device: device.device)
            try await place.write(try file.data(), current.entry.name)
            if current.entry.place == .storage { cache(file, current.entry, unsent: false) }
            guard open?.entry == current.entry else { return }
            open = Open(entry: current.entry, project: next, rev: file.rev,
                        base: current.entry.place == .storage ? next : nil)
            status = .saved(Date())
        } catch let newer as SpecProjectFile.Newer {
            // Storage's is of a format this Verbinal cannot read (plan 67 3.2): never written over. This Mac's
            // changes stay here, and the reason is said — it is not that storage cannot be reached.
            if let file = try? SpecProjectFile(project: project, rev: current.rev, device: device.device).data() {
                device.cached[current.entry.id] = DeviceState.Cached(data: file, unsent: true)
                persist()
            }
            status = .failed(newer.localizedDescription)
        } catch {
            guard current.entry.place == .storage else { status = .failed(Problem(error).message); return }
            if let file = try? SpecProjectFile(project: project, rev: current.rev, device: device.device).data() {
                device.cached[current.entry.id] = DeviceState.Cached(data: file, unsent: true)
                persist()
            }
            status = .waiting(String(localized: "Kept on this Mac; it goes to your storage when it can be reached"))
        }
    }

    private func isUnsent(_ entry: Entry) -> Bool { device.cached[entry.id]?.unsent == true }

    private func cache(_ file: SpecProjectFile, _ entry: Entry, unsent: Bool) {
        guard let data = try? file.data() else { return }
        device.cached[entry.id] = DeviceState.Cached(data: data, unsent: unsent)
        persist()
    }

    // MARK: - Its runs (plan 55 2.3)

    /// Keeps `run` in the open project: its record, `runs/<id>/run.json`,
    /// beside `project.json`, and its line in the runs table. Nothing is
    /// written over — each run has its own folder.
    func keep(_ run: AnalysisRun) async throws {
        guard let current = open else { return }
        let entry = SpecProject.Run(run)
        let place = try place(current.entry.place)
        let data = try run.data()
        try await changes.run("save_analysis_run", "the run \(run.id) of \(run.analysis) in the project “\(current.entry.name)”") {
            try await place.writeFile(data, entry.record, of: current.entry.name)
        }
        guard open?.entry == current.entry, let latest = open?.project else { return }
        var project = latest
        project.runs.removeAll { $0.id == entry.id }
        project.runs.append(entry)
        await save(project)
    }

    /// Keeps a run that failed in the open project's runs table, marked
    /// (plan 59 2.6): no record, as nothing came back.
    func keep(failed entry: SpecProject.Run) async {
        guard var project = open?.project else { return }
        project.runs.removeAll { $0.id == entry.id }
        project.runs.append(entry)
        await save(project)
    }

    /// Takes run `id` out of the open project's runs table (plan 55
    /// 2.9.3c); its files are removed by whoever deletes it.
    func forget(run id: String) async {
        guard var project = open?.project, project.runs.contains(where: { $0.id == id }) else { return }
        project.runs.removeAll { $0.id == id }
        await save(project)
    }

    /// The open project's latest run with `key`, read from its record.
    func run(forCacheKey key: String) async -> AnalysisRun? {
        guard let current = open, let entry = current.project.runs.last(where: { $0.cacheKey == key }),
              let place = try? place(current.entry.place),
              let data = try? await place.readFile(entry.record, of: current.entry.name) else { return nil }
        return try? AnalysisRun.decoded(from: data)
    }

    /// The open project's run `id`, read from its record.
    func run(id: String) async -> AnalysisRun? {
        guard let current = open, let entry = current.project.runs.first(where: { $0.id == id }),
              let place = try? place(current.entry.place),
              let data = try? await place.readFile(entry.record, of: current.entry.name) else { return nil }
        return try? AnalysisRun.decoded(from: data)
    }

    /// Writes a file into the open project's folder: a product brought back
    /// from a run on CANFAR for a project on this Mac.
    func writeFile(_ data: Data, _ path: String) async throws {
        guard let current = open else { throw Problem(.refused, String(localized: "No project is open to keep it in"), retry: false) }
        try await place(current.entry.place).writeFile(data, path, of: current.entry.name)
    }

    // MARK: - From this Mac to storage

    /// The open project can be copied to the person's storage: it is on
    /// this Mac, they have storage, and it has no project of that name.
    var canCopyToStorage: Bool {
        guard let open, open.entry.place == .mac, storage == .available else { return false }
        return storageHasName == nil
    }

    /// The project in storage under the open one's name, as kept: why it
    /// cannot be copied there.
    var storageHasName: String? {
        guard let open, open.entry.place == .mac else { return nil }
        return entries.first { $0.place == .storage && $0.name == Self.keptName(open.entry.name) }?.name
    }

    /// The copy on this Mac of the project open from storage, which the
    /// person may remove now that storage has it: the same project — made
    /// at the same moment — under its name, or under its name from before
    /// names were kept as storage takes them. Never one made apart under a
    /// name like it (plan 55 2.9: found live, 2026-11-09 — "NGC 6720 North"
    /// with its runs was offered for removal as the copy of a new
    /// "NGC_6720_North").
    private(set) var macCopyOfOpen: Entry?

    private func findMacCopy() async {
        guard let open, open.entry.place == .storage else { macCopyOfOpen = nil; return }
        for entry in entries where entry.place == .mac && Self.keptName(entry.name) == Self.keptName(open.entry.name) {
            if await isCopy(entry.name, of: open.project) { macCopyOfOpen = entry; return }
        }
        macCopyOfOpen = nil
    }

    /// Whether the project `name` on this Mac is `stored`: made at the
    /// same moment (a file keeps it to the second).
    private func isCopy(_ name: String, of stored: SpecProject) async -> Bool {
        guard let data = try? await macPlace.read(name), let file = try? SpecProjectFile(data: data) else { return false }
        return abs(file.project.created.timeIntervalSince(stored.created)) < 1
    }

    /// Copies the project `name` on this Mac to the person's storage — as
    /// `shown`, when it is open — and opens it from there if it was open.
    /// One named before names were kept as storage takes them goes under
    /// its kept name: "NGC 6720 North" as "NGC_6720_North".
    /// The Mac's copy stays until the person removes it (plan 55: moving is
    /// the person's confirmed, reversible action).
    func copyToStorage(_ name: String, as shown: SpecProject? = nil) async throws {
        let from = Entry(name: name, place: .mac), to = Entry(name: Self.keptName(name), place: .storage)
        let storagePlace = try place(.storage)
        await refresh()
        guard entries.contains(from) else { throw Problem(.notFound, String(localized: "No project “\(name)” on this Mac"), retry: false) }
        if let why = Self.problem(with: name) { throw Problem(.refused, why, retry: false) }
        guard !entries.contains(to) else {
            throw Problem(.refused, String(localized: "Your storage has a project “\(to.name)” already"), retry: false)
        }
        var project: SpecProject
        if let shown {
            project = shown
        } else {
            guard let data = try await macPlace.read(name) else { throw Problem(.notFound, String(localized: "No project “\(name)” on this Mac"), retry: false) }
            project = try SpecProjectFile(data: data).project
        }
        let file = SpecProjectFile(project: project, rev: 1, device: device.device)
        try await changes.run("copy_spec_project_to_storage",
                              "the Spec Viewer project “\(name)” to your CANFAR storage at \(storagePlace.location(to.name))") {
            try await storagePlace.write(try file.data(), to.name)
        }
        cache(file, to, unsent: false)
        if open?.entry == from {
            open = Open(entry: to, project: project, rev: 1, base: project)
            status = .saved(Date())
        }
        await refresh()
    }

    /// Removes the project `name` from this Mac — only when storage has it
    /// too, the same project (made at the same moment), and it is not the
    /// one open from this Mac.
    func removeFromMac(_ name: String) async throws {
        let entry = Entry(name: name, place: .mac)
        await refresh()
        guard entries.contains(entry) else { throw Problem(.notFound, String(localized: "No project “\(name)” on this Mac"), retry: false) }
        guard let stored = entries.first(where: { $0.place == .storage && Self.keptName($0.name) == Self.keptName(name) }) else {
            throw Problem(.refused, String(localized: "“\(name)” is only on this Mac: copy it to your storage first"), retry: false)
        }
        let theirs: SpecProject
        if let open, open.entry == stored {
            theirs = open.project
        } else {
            guard let data = try await place(.storage).read(stored.name) else {
                throw Problem(.refused, String(localized: "“\(name)” is only on this Mac: copy it to your storage first"), retry: false)
            }
            theirs = try SpecProjectFile(data: data).project
        }
        guard await isCopy(name, of: theirs) else {
            throw Problem(.refused, String(localized: "“\(name)” on this Mac is not a copy of “\(stored.name)” in your storage: they were made apart. Nothing was removed."), retry: false)
        }
        guard open?.entry != entry else { throw Problem(.refused, String(localized: "“\(name)” is open from this Mac: close it first"), retry: false) }
        try await changes.run("remove_spec_project_from_mac", "the Spec Viewer project “\(name)” on this Mac") {
            try await macPlace.remove(name)
        }
        await refresh()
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
        return try? URL(resolvingBookmarkData: bookmark, options: options, relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    private func persist() {
        _ = persistence?.write(device)
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os.log
import VerbinalKit

/// Persists metadata for downloaded observations: in the app's database,
/// each record by its key (plan 36 5.1).
@Observable
@MainActor
final class ObservationStore {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "ObservationStore")
    nonisolated static let defaultFileName = "downloaded_observations.json"
    private let records: ResearchRecords
    /// Where the records are kept: their file, or the database once the
    /// person moved them there (plan 36 5.1).
    private(set) var recordsPlace: ResearchRecords.Place
    /// Spotlight indexer — every save/remove fans out so the user can find
    /// their downloaded observations from the macOS Spotlight bar by target
    /// name, collection, instrument, etc. Optional so unit tests can opt out.
    private let spotlight: ObservationSpotlightIndexer?
    private(set) var observations: [DownloadedObservation] = []

    /// Where each change to Research is recorded — here, where the screen's
    /// and an assistant's are both made (plan 23 C). A download's own record
    /// is its download's, not a second change.
    private let changes: ChangeLog

    /// - Parameters:
    ///   - fileName: the JSON file Research was kept in before, read into
    ///     the database once. Another name — a test's — has a database of its
    ///     own, shared by every store of that name, as they shared the file.
    ///   - database: where the records are kept; the app's own by default.
    init(
        fileName: String = ObservationStore.defaultFileName,
        spotlight: ObservationSpotlightIndexer? = ObservationSpotlightIndexer(),
        changes: ChangeLog = .shared,
        database: AppDatabase? = nil
    ) {
        self.changes = changes
        let legacy = DiskPersistence<[DownloadedObservation]>(subdirectory: "Verbinal", fileName: fileName, logger: Self.logger)
        let db = database ?? (fileName == Self.defaultFileName ? .shared : Self.database(named: fileName))
        self.records = ResearchRecords(database: db, legacy: legacy)
        self.recordsPlace = records.place
        self.spotlight = spotlight
        // File existence is surfaced via DownloadedObservation.fileExists — do not prune on load.
        // Pruning on launch would silently destroy metadata for files on remounted/offline volumes.
        // Newest first, whatever order an older build wrote them in (QA L9).
        self.observations = (records.all() ?? []).sorted { $0.downloadedAt > $1.downloadedAt }
        // Refresh the Spotlight index off-disk on launch so coverage stays
        // current across schema changes / out-of-process index loss.
        if !observations.isEmpty {
            spotlight?.reindexAll(observations)
        }
    }

    /// The database of the stores named `fileName`, other than the app's.
    private static var databases: [String: AppDatabase] = [:]
    private static func database(named fileName: String) -> AppDatabase {
        if let kept = databases[fileName] { return kept }
        // Never the person's database in place of a store of its own.
        do {
            let made = try AppDatabase.makeInMemory()
            databases[fileName] = made
            return made
        } catch {
            preconditionFailure("No in-memory database for \(fileName): \(error)")
        }
    }

    /// Keeps `observation`, replacing Research's record of the same
    /// observation and cutout — as the same record (its id), so a download
    /// into a record without a file, or a re-download, is still the record
    /// an agent or a link knows. Returns what is stored.
    @discardableResult
    func save(_ observation: DownloadedObservation) -> DownloadedObservation {
        var stored = observation.mergingStorageTwin()
        if let idx = observations.firstIndex(where: { $0.recordKey == observation.recordKey }) {
            stored.id = observations[idx].id
            observations.remove(at: idx)
        }
        // Newest first: a re-download comes to the top with its new date.
        let place = observations.firstIndex { $0.downloadedAt <= stored.downloadedAt } ?? observations.endIndex
        observations.insert(stored, at: place)
        records.saved(stored, all: observations)
        spotlight?.index(stored)
        return stored
    }

    /// The record `record` duplicates: it was kept under the slash form, and
    /// Research keeps the observation under the corrected id already, so
    /// the check leaves it rather than make two records one (plan 21 N3:
    /// the second `1525350`, with the empty `pkg-….txt`). Nil for any other.
    func original(of record: DownloadedObservation) -> DownloadedObservation? {
        guard PublisherID(record.publisherID) == nil, let likely = PublisherID.likely(record.publisherID) else { return nil }
        var corrected = record
        corrected.publisherID = likely
        return observations.first { $0.id != record.id && $0.recordKey == corrected.recordKey }
    }

    /// Completes the record `id` — as it is now, not as it was when the
    /// archive was asked, so a download that finished meanwhile stands —
    /// from the archive's answer (`ResearchRecordDetails`). True when that
    /// changed it (plan 19 R1).
    @discardableResult
    func complete(recordID id: UUID, from archive: CAOM2Observation?) -> Bool {
        guard let current = observations.first(where: { $0.id == id }) else { return false }
        let completed = ResearchRecordDetails.completing(current, from: archive)
        guard completed != current else { return false }
        save(completed)
        return true
    }

    /// Gives the record `id` the publisher ID it should have had — one kept
    /// under the slash form (plan 19 R3). Nil when there is no such record,
    /// or Research already keeps one under the corrected ID.
    @discardableResult
    func correctPublisherID(of id: UUID, to publisherID: String) -> DownloadedObservation? {
        guard let idx = observations.firstIndex(where: { $0.id == id }) else { return nil }
        var corrected = observations[idx]
        corrected.publisherID = publisherID
        guard !observations.contains(where: { $0.id != id && $0.recordKey == corrected.recordKey }) else { return nil }
        let was = observations[idx].publisherID
        spotlight?.deindex(observations[idx])
        observations[idx] = corrected
        let written = records.saved(corrected, all: observations)
        spotlight?.index(corrected)
        note(written, "correct_publisher_id", "the publisher ID of Research record \(corrected.observationID), \(was) → \(publisherID)")
        return corrected
    }

    /// Keeps an observation without its file. One Research already has is
    /// left as it is. Returns the record, and whether it is new.
    func keep(_ observation: DownloadedObservation) -> (record: DownloadedObservation, added: Bool) {
        if let existing = observations.first(where: { $0.recordKey == observation.recordKey }) {
            return (existing, false)
        }
        let kept = save(observation.withoutFile())
        changes.done("save_observation_to_research", "\(Self.describe(kept)) to Research")
        return (kept, true)
    }

    /// Forgets a record's main file (the caller deletes it), keeping the
    /// observation. Nil when the id is not in Research.
    @discardableResult
    func forgetFile(of id: UUID) -> DownloadedObservation? {
        guard let record = observations.first(where: { $0.id == id }) else { return nil }
        return forget(record.withoutLocalCopy(), file: (record.localPath as NSString).lastPathComponent)
    }

    /// Forgets the record's file `name` — the main one when that is its
    /// name (plan 34 F) — keeping the observation. Nil when the id is not
    /// in Research.
    @discardableResult
    func forgetFile(named name: String, of id: UUID) -> DownloadedObservation? {
        guard let record = observations.first(where: { $0.id == id }) else { return nil }
        return forget(record.forgetting(fileNamed: name), file: name)
    }

    private func forget(_ updated: DownloadedObservation, file: String) -> DownloadedObservation? {
        guard let idx = observations.firstIndex(where: { $0.id == updated.id }) else { return nil }
        observations[idx] = updated
        let written = records.saved(updated, all: observations)
        spotlight?.index(updated)
        note(written, "remove_downloaded_file", "the file \(file) of \(Self.describe(updated))")
        return updated
    }

    func remove(_ observation: DownloadedObservation) {
        observations.removeAll { $0.id == observation.id }
        let written = records.removed([observation], all: observations)
        spotlight?.deindex(observation)
        note(written, "delete_downloaded_observation", "Research record \(Self.describe(observation))")
    }

    func clear() {
        let count = observations.count
        let gone = observations
        observations.removeAll()
        let written = records.removed(gone, all: observations)
        spotlight?.deindexAll()
        note(written, "clear_research_archive", "the Research archive (\(count) records)")
    }

    /// The change, in the log: made, or not kept on disk.
    private func note(_ written: Bool, _ kind: String, _ what: String) {
        if written {
            changes.done(kind, what)
        } else {
            changes.failed(kind, what, because: "Research's records could not be written")
        }
    }

    // MARK: - Where the records are kept (plan 36 5.1)

    /// Moves Research's records into the database: the person's action alone.
    @discardableResult
    func moveIntoDatabase() throws -> ResearchRecords.Moved {
        let moved = try records.moveIntoDatabase()
        settleMove(moved, String(localized: "Research's records into the database"))
        return moved
    }

    /// Moves them back into their file: the person's action alone.
    @discardableResult
    func moveBackToFile() throws -> ResearchRecords.Moved {
        let moved = try records.moveBackToFile()
        settleMove(moved, String(localized: "Research's records back into their file"))
        return moved
    }

    private func settleMove(_ moved: ResearchRecords.Moved, _ what: String) {
        recordsPlace = records.place
        reload()
        changes.done("move_research_records", "\(what) (\(moved.records))")
    }

    /// "M31 (1525350, CFHT)" — how a change names a record.
    static func describe(_ record: DownloadedObservation) -> String {
        let details = [record.observationID, record.collection].filter { !$0.isEmpty }.joined(separator: ", ")
        return record.targetName.isEmpty ? details : "\(record.targetName) (\(details))"
    }

    /// Research keeps the complete observation (its cutouts aside).
    func contains(publisherID: String) -> Bool {
        observations.contains { $0.publisherID == publisherID && !$0.isCutout }
    }

    /// The complete observation's record, when Research keeps it.
    func whole(publisherID: String) -> DownloadedObservation? {
        observations.first { $0.publisherID == publisherID && !$0.isCutout }
    }

    /// Re-read the persisted archive. MCP tools and the Research UI
    /// must see ids downloaded in a previous session (or by the other
    /// store instance before they were unified).
    @discardableResult
    func reload() -> [DownloadedObservation] {
        // Records that cannot be read now stay as they are, not emptied.
        guard let read = records.all() else { return observations }
        let fresh = read.sorted { $0.downloadedAt > $1.downloadedAt }
        if fresh != observations { observations = fresh }
        return observations
    }

    /// Look up by id, reloading from disk once on a miss so a stale
    /// in-memory snapshot doesn't report `unknownTarget` for an archive
    /// row that `list_downloaded_observations` (or the UI) already shows.
    func observation(id: UUID) -> DownloadedObservation? {
        if let hit = observations.first(where: { $0.id == id }) { return hit }
        reload()
        return observations.first(where: { $0.id == id })
    }

    /// Resolve a downloaded-observation id from a full UUID (with or
    /// without hyphens) or a unique 8+ hex prefix. Agents often paste
    /// the truncated form from logs (`966B5ED7`). Ambiguous prefixes
    /// return nil.
    func observation(matching raw: String) -> DownloadedObservation? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let uuid = Self.parseUUID(trimmed) {
            return observation(id: uuid)
        }
        let hex = trimmed.replacingOccurrences(of: "-", with: "")
        guard hex.count >= 8, hex.count < 32, hex.allSatisfy(\.isHexDigit) else {
            return nil
        }
        let prefix = hex.uppercased()
        func matches() -> [DownloadedObservation] {
            observations.filter {
                $0.id.uuidString.replacingOccurrences(of: "-", with: "").uppercased().hasPrefix(prefix)
            }
        }
        var found = matches()
        if found.isEmpty {
            reload()
            found = matches()
        }
        return found.count == 1 ? found[0] : nil
    }

    /// The record id `raw` most likely means when it names none: one hex
    /// digit added, dropped or changed — a typed id, as a QA pass's
    /// `475879F9E-122A-…` for `475879F9-122A-…`. Nil unless exactly one
    /// record is that close (plan 21 N1). Never acted on, only named.
    func likelyID(for raw: String) -> UUID? {
        let wanted = Self.hexDigits(raw)
        guard (31...33).contains(wanted.count) else { return nil }
        let close = observations.filter { Self.oneEditApart(Self.hexDigits($0.id.uuidString), wanted) }
        return close.count == 1 ? close[0].id : nil
    }

    private static func hexDigits(_ text: String) -> [Character] {
        Array(text.uppercased().filter { $0 != "-" && !$0.isWhitespace })
    }

    /// Whether `a` and `b` differ by one added, dropped or changed character.
    static func oneEditApart(_ a: [Character], _ b: [Character]) -> Bool {
        guard a != b, abs(a.count - b.count) <= 1 else { return false }
        var i = 0, j = 0, edits = 0
        while i < a.count, j < b.count {
            if a[i] == b[j] { i += 1; j += 1; continue }
            edits += 1
            if edits > 1 { return false }
            if a.count > b.count { i += 1 } else if a.count < b.count { j += 1 } else { i += 1; j += 1 }
        }
        return edits + (a.count - i) + (b.count - j) <= 1
    }

    /// A record by any name an agent or a person has for it: its id (or a
    /// unique 8+ hex prefix), its publisher ID, or — when only one record
    /// has it — its observation ID.
    func record(identifiedBy raw: String) -> DownloadedObservation? {
        let wanted = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wanted.isEmpty else { return nil }
        if let byID = observation(matching: wanted) { return byID }
        if let byPublisher = whole(publisherID: wanted) { return byPublisher }
        let byObservation = observations.filter { $0.observationID == wanted && !$0.isCutout }
        return byObservation.count == 1 ? byObservation[0] : nil
    }

    /// Canonical UUID from hyphenated or 32-char hex form.
    static func parseUUID(_ raw: String) -> UUID? {
        if let uuid = UUID(uuidString: raw) { return uuid }
        let hex = raw.replacingOccurrences(of: "-", with: "")
        guard hex.count == 32, hex.allSatisfy(\.isHexDigit) else { return nil }
        let s = hex.uppercased()
        let i8 = s.index(s.startIndex, offsetBy: 8)
        let i12 = s.index(s.startIndex, offsetBy: 12)
        let i16 = s.index(s.startIndex, offsetBy: 16)
        let i20 = s.index(s.startIndex, offsetBy: 20)
        return UUID(uuidString: "\(s[..<i8])-\(s[i8..<i12])-\(s[i12..<i16])-\(s[i16..<i20])-\(s[i20...])")
    }
}

extension ObservationStore {
    /// The identity every device shares of a file kept for one of the
    /// records: `caom:<record key>/<file name>` (plan 36 4.2); nil for a
    /// file of none. Names are compared first, so few paths are resolved.
    func portableIdentity(of url: URL) -> String? {
        let name = url.lastPathComponent
        let wanted = Self.place(url)
        for record in observations {
            let paths = [record.localPath] + record.keptFiles.map(\.localPath)
            for path in paths where !path.isEmpty && (path as NSString).lastPathComponent == name {
                if Self.place(ofKept: path) == wanted { return "caom:\(record.recordKey)/\(name)" }
            }
        }
        return nil
    }
}

extension ObservationStore {
    /// The file at `url`, one of a record's, was sent to the person's
    /// storage at `path`: the record says so (plan 36 5.1).
    func noteInStorage(_ url: URL, at path: String) {
        let wanted = Self.place(url), name = url.lastPathComponent
        func same(_ local: String) -> Bool {
            !local.isEmpty && (local as NSString).lastPathComponent == name && Self.place(ofKept: local) == wanted
        }
        for record in observations {
            var updated = record
            if same(record.localPath) {
                updated.storagePath = path
            } else if let index = record.keptFiles.firstIndex(where: { same($0.localPath) }) {
                updated.files?[index].storagePath = path
            } else {
                continue
            }
            save(updated)
            return
        }
    }

    /// `place`, of a path as a record keeps it, which may start with `~`.
    static func place(ofKept path: String) -> String {
        #if os(macOS)
        place(URL(fileURLWithPath: LocalFolderAccessStore.expandedPath(path)))
        #else
        place(URL(fileURLWithPath: (path as NSString).expandingTildeInPath))
        #endif
    }

    /// Where a file is, as a record keeps it: in the person's own Downloads,
    /// not the sandbox's name for it (plan 44 B13 — a result sent from the
    /// container's path never found its record, kept by the person's path).
    #if os(macOS)
    static func place(_ url: URL, container: URL = LocalFolderAccessStore.downloadsRoot,
                      user: URL = LocalFolderAccessStore.userFacingDownloadsRoot) -> String {
        FileIdentity.key(URL(fileURLWithPath: LocalFolderAccessStore.userFacingPath(for: url, container: container, user: user)))
    }
    #else
    static func place(_ url: URL) -> String { FileIdentity.key(url) }
    #endif
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os.log
import VerbinalKit

/// A downloaded temporary file put in the download folder, ready to be
/// kept in Research: its path, its size, and a security-scoped bookmark so
/// a later launch can open it again (plan 34 F). The temporary file is
/// removed when the move fails. Every download Verbinal keeps lands here.
enum DownloadPlacement {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "DownloadPlacement")

    struct Placed: Sendable {
        let localPath: String
        let size: Int64?
        let bookmark: Data?
    }

    /// `asResult`: a new result, which goes to the person's storage too when
    /// they keep results there; false for one brought from storage.
    static func place(_ tempURL: URL, named name: String, downloads: DownloadService,
                      asResult: Bool = true) async throws -> Placed {
        let finalURL: URL
        do {
            finalURL = try DownloadsFolder.move(tempURL, named: name)
        } catch {
            await downloads.deleteFileLoggingFailure(at: tempURL)
            DownloadService.discardStaging(of: tempURL)
            throw ProposalApplyError.backendError("moving \(name) into \(DownloadsFolder.url.lastPathComponent) failed: \(error.localizedDescription)")
        }
        DownloadService.discardStaging(of: tempURL)
        if asResult { await ResultDestination.shared.kept(finalURL, area: .research) }
        #if os(macOS)
        var bookmark: Data?
        do {
            bookmark = try finalURL.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        } catch {
            logger.warning("No bookmark for \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
        let path = LocalFolderAccessStore.userFacingPath(for: finalURL)
        #else
        let bookmark: Data? = nil
        let path = finalURL.path
        #endif
        return Placed(localPath: path, size: await downloads.fileSize(at: finalURL), bookmark: bookmark)
    }
}

/// An observation's files in Research (plan 34 F): the one way one is
/// downloaded — from the Files tab, Research's detail, or an assistant —
/// and the one way it is removed. It knows the store and the download
/// service; the views ask it what state each file is in.
@Observable
@MainActor
final class ResearchFiles {
    /// Where a file comes from.
    enum Source: Sendable, Equatable {
        /// Its archive URI, as the Files tab lists it.
        case artifact(uri: String)
        /// Its name among the plane's files, as `get_data_links` gives it.
        case named(String)

        var name: String {
            switch self {
            case .artifact(let uri): (uri as NSString).lastPathComponent
            case .named(let name): name
            }
        }
    }

    /// What a file of an observation is to Research.
    enum State: Equatable {
        case notKept
        case downloading
        case kept(KeptFile)
    }

    enum Failure: LocalizedError, Equatable {
        case downloading(String)
        case busy(String)

        var errorDescription: String? {
            switch self {
            case .downloading(let name): String(localized: "\(name) is downloading already.")
            case .busy(let name): String(localized: "\(name) is being transferred or removed already.")
            }
        }
    }

    private let store: ObservationStore
    private let downloads: DownloadService
    /// Downloads under way, by record and file.
    private(set) var downloading: Set<String> = []
    /// Files being transferred or removed, by record and name: nothing else
    /// is done to one meanwhile, so two removals never take both its copies.
    private(set) var busy: Set<String> = []
    /// Told when a download made a new record: the app completes it from
    /// the archive.
    var onNewRecord: ((DownloadedObservation) -> Void)?

    init(store: ObservationStore, downloads: DownloadService) {
        self.store = store
        self.downloads = downloads
    }

    private static func key(_ publisherID: String, _ name: String) -> String { "\(publisherID)\n\(name)" }

    func isBusy(_ name: String, of recordID: UUID) -> Bool { busy.contains(Self.key(recordID.uuidString, name)) }

    /// Runs `work` as the only thing being done to the record's file `name`.
    func holding<T>(_ name: String, of recordID: UUID, _ work: () async throws -> T) async throws -> T {
        let key = Self.key(recordID.uuidString, name)
        guard !busy.contains(key) else { throw Failure.busy(name) }
        busy.insert(key)
        defer { busy.remove(key) }
        return try await work()
    }

    /// The state of the observation's file `name`.
    func state(of name: String, publisherID: String) -> State {
        if downloading.contains(Self.key(publisherID, name)) { return .downloading }
        guard let file = store.whole(publisherID: publisherID)?.keptFile(named: name) else { return .notKept }
        return .kept(file)
    }

    /// Downloads the file into the download folder and keeps it with the
    /// observation `details` describes — Research's record of it, or a new
    /// one. Never over another file. Returns the record and the file.
    @discardableResult
    func download(_ source: Source, for details: DownloadedObservation,
                  attribution: AgentAttribution? = nil) async throws -> (record: DownloadedObservation, file: KeptFile) {
        let name = source.name
        let key = Self.key(details.publisherID, name)
        guard !downloading.contains(key) else { throw Failure.downloading(name) }
        // The main file is the record's own slot, never a second entry of its name.
        if let kept = store.whole(publisherID: details.publisherID), let main = kept.anyFile(named: name), main.isMain,
           main.places.onMac, main.local.problem == nil {
            return (kept, main)
        }
        downloading.insert(key)
        defer { downloading.remove(key) }

        let fetched: (tempURL: URL, suggestedFilename: String)
        switch source {
        case .artifact(let uri): fetched = try await downloads.downloadToTemp(artifactURI: uri, publisherID: details.publisherID)
        case .named(let file): fetched = try await downloads.downloadToTemp(publisherID: details.publisherID, file: file)
        }
        let placed = try await DownloadPlacement.place(fetched.tempURL, named: name, downloads: downloads)
        var uri: String?
        if case .artifact(let artifactURI) = source { uri = artifactURI }
        let file = KeptFile(name: name, uri: uri, localPath: placed.localPath, bookmarkData: placed.bookmark,
                            size: placed.size, downloadedAt: Date(), agentAttribution: attribution)

        let existing = store.whole(publisherID: details.publisherID)
        let base = existing ?? details.withoutFile()
        if base.anyFile(named: name)?.isMain == true {
            var updated = base
            updated.localPath = file.localPath
            updated.bookmarkData = file.bookmarkData
            updated.fileSize = file.size ?? updated.fileSize
            updated.agentAttribution = attribution
            let stored = store.save(updated)
            return (stored, stored.mainKeptFile ?? file)
        }
        let stored = store.save(base.keeping(file))
        if existing == nil { onNewRecord?(stored) }
        return (stored, file)
    }

    /// Deletes the record's file `name` from this computer — the main one
    /// when that is its name — and forgets it; the observation and its
    /// notes stay. Nil when Research has no such record or file.
    @discardableResult
    func remove(fileNamed name: String, of id: UUID) async throws -> DownloadedObservation? {
        try await holding(name, of: id) { try await delete(fileNamed: name, of: id) }
    }

    /// `remove`, for a caller already `holding` the file.
    func delete(fileNamed name: String, of id: UUID) async throws -> DownloadedObservation? {
        guard let record = store.observation(id: id), let file = record.keptFile(named: name) else { return nil }
        if let url = file.local.bookmarked()?.url ?? file.local.readableURL {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if FileManager.default.fileExists(atPath: url.path) { try await downloads.deleteFile(at: url) }
        }
        return store.forgetFile(named: name, of: id)
    }
}

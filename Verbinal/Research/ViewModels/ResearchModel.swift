// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os.log
import VerbinalKit
import Observation

/// Orchestrates the Research module: downloaded observations, active downloads, file management.
@Observable
@MainActor
final class ResearchModel {
    static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "Research")

    let observationStore: ObservationStore
    let downloadService: DownloadService
    /// Cuts part of an observation's file on CADC's side.
    let cutoutService: CutoutService
    let noteStore: ObservationNoteStore
    /// An observation's files, one by one (plan 34 F).
    let files: ResearchFiles
    /// Its files between this Mac and the person's storage.
    let transfer: ResearchFileTransfer
    #if os(macOS)
    let exportService = ExportService()
    #endif

    var activeDownloads: [UUID: DownloadProgress] = [:]
    /// The record on screen, as the store has it now: whoever changes it, the
    /// detail follows, and one removed is no longer selected.
    var selectedObservation: DownloadedObservation? {
        get {
            guard let selected else { return nil }
            return observationStore.observations.first { $0.id == selected.id } ?? (selectedIsKept ? nil : selected)
        }
        set {
            selected = newValue
            selectedIsKept = observationStore.observations.contains { $0.id == newValue?.id }
        }
    }
    private var selected: DownloadedObservation?
    /// Research kept the record when it was selected.
    private var selectedIsKept = false
    /// The Move To sheet, while it is open (plan 46): here, so assistants
    /// open and read it as the person sees it.
    var moveTo: MoveToModel?
    /// Free space in the person's storage, while they are signed in.
    @ObservationIgnored var storageFree: (@Sendable () async -> Int64?)?
    var filterText = "" {
        didSet { if oldValue != filterText { scheduleNoteSearch() } }
    }
    /// PublisherIDs of observations whose NOTE text/tags match `filterText`,
    /// refreshed (debounced) off the render path so the FTS read never runs
    /// inside `filteredObservations`'s body evaluation.
    private(set) var noteMatchedPublisherIDs: Set<String> = []
    private var noteSearchTask: Task<Void, Never>?
    /// The last download's outcome (plan 38): under way, saved (where it
    /// went), or why not — said for a moment, then put away.
    private(set) var lastDownload: Phase<String> = .idle
    var lastSuccess: String? { if case .ready(let message) = lastDownload { message } else { nil } }
    var downloadProblem: Problem? { lastDownload.problem }

    /// Opens Move To for `record`, the active one (plan 46).
    @discardableResult
    func openMoveTo(_ record: DownloadedObservation, to: MoveToPlan.Place? = nil, keepCopy: Bool = true,
                    keepOnly: Bool? = nil) -> MoveToModel {
        let sheet = MoveToModel(record: record, transfer: transfer, store: observationStore, to: to, keepCopy: keepCopy,
                                keepOnly: keepOnly)
        sheet.onChange = { [weak self] updated in
            if self?.selectedObservation?.id == updated.id { self?.selectedObservation = updated }
        }
        moveTo = sheet
        let free = storageFree
        Task { await sheet.load(free: free) }
        return sheet
    }

    /// The person put the download's problem away.
    func dismissDownloadProblem() { lastDownload.dismiss() }

    /// The download `lastDownload` tells of: only its own clean-up puts that away.
    private var newestDownload: UUID?

    /// Called when the person opens a FITS file: the app's router opens it in
    /// the viewer named, or the one its content is for (plan 56).
    var onOpenFile: ((URL, AppState.FileViewer?) -> Void)?

    /// Where a record just added gets its details (set by the app, one
    /// archive client for Research and the check of older records).
    var archive: (any ArchiveObservations)?
    /// The records being looked up now.
    @ObservationIgnored private var completing: Set<UUID> = []
    /// Where the lookup of a record just added shows.
    @ObservationIgnored var tasks: TaskRegistry = .shared

    // Defaults are constructed inline at the @MainActor init site
    // rather than as parameter defaults — parameter defaults are
    // evaluated in the caller's isolation context, and `@State
    // var researchModel = ResearchModel()` in a SwiftUI view
    // doesn't always inherit MainActor at the syntactic position
    // where defaults run, so the compiler refuses to call the
    // MainActor-isolated `ObservationStore.init`. Putting the
    // construction inside the body forces it onto the actor.
    init(observationStore: ObservationStore? = nil,
         downloadService: DownloadService = DownloadService(),
         noteStore: ObservationNoteStore? = nil) {
        self.observationStore = observationStore ?? ObservationStore()
        self.downloadService = downloadService
        self.noteStore = noteStore ?? ObservationNoteStore()
        self.cutoutService = CutoutService(downloads: downloadService)
        self.files = ResearchFiles(store: self.observationStore, downloads: downloadService)
        self.transfer = ResearchFileTransfer(store: self.observationStore, files: self.files, downloads: downloadService)
        files.onNewRecord = { [weak self] record in self?.completeFromArchive(record) }
    }

    /// Makes this the Research the app's file services ask. Only the app's own
    /// model calls it: another one must not take its place.
    func connectAppHooks() {
        let store = observationStore
        FileOrigins.shared.research = { [weak store] url in store?.portableIdentity(of: url) }
        FileOrigins.shared.archive = { [weak store] key in
            store?.observations.first { $0.recordKey == key }.map {
                ObservationSource.Archive(collection: $0.collection, observationID: $0.observationID,
                                          publisherID: $0.publisherID, cutout: $0.isCutout)
            }
        }
        ResultDestination.shared.sent = { [weak store] url, path in store?.noteInStorage(url, at: path) }
    }

    var filteredObservations: [DownloadedObservation] {
        guard !filterText.isEmpty else { return observationStore.observations }
        let filter = ResearchFilter(filterText, noteMatches: noteMatchedPublisherIDs)
        return observationStore.observations.filter(filter.keeps)
    }

    /// Debounced refresh of the note-text/tag FTS matches for `filterText`.
    private func scheduleNoteSearch() {
        noteSearchTask?.cancel()
        let query = filterText
        guard !query.isEmpty else { noteMatchedPublisherIDs = []; return }
        noteSearchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            self.noteMatchedPublisherIDs = Set(self.noteStore.searchPublisherIDs(matching: query))
        }
    }

    var activeDownloadList: [DownloadProgress] {
        Array(activeDownloads.values).sorted { $0.observation.downloadedAt > $1.observation.downloadedAt }
    }

    var hasActiveDownloads: Bool {
        activeDownloads.values.contains { $0.state == .downloading }
    }

    // MARK: - Download

    /// What one download came to, for whoever asked for it.
    typealias DownloadOutcome = (message: String, isError: Bool)

    /// Download an observation from Search: fetch to temp, let the person
    /// choose where it goes, keep it in Research. With the search's cutout
    /// boxes ticked, only the part they ask for of the first file CADC can
    /// cut that way — or the whole file when none can.
    @discardableResult
    func downloadObservation(
        from result: SearchResult,
        columns: SearchResultColumns,
        dataLink: DataLinkResult?,
        searchCutout: SearchCutout = SearchCutout()
    ) async -> DownloadOutcome {
        let record = DownloadedObservation.from(result: result, columns: columns, localPath: "", dataLink: dataLink)
        if searchCutout.isRequested,
           let spec = await cutoutService.options(publisherID: record.publisherID).sources.lazy
               .compactMap({ searchCutout.spec(for: $0.file) }).first {
            return await downloadCutout(of: record, spec)
        } else {
            return await download(record)
        }
    }

    /// Fetch `record`'s file into the download folder, and keep the record
    /// with it — the same record (id, notes) when Research already has the
    /// observation, as for one kept without its file. No question: the
    /// person sees and chooses the folder (plan 34 F).
    @discardableResult
    func download(_ record: DownloadedObservation) async -> DownloadOutcome {
        let downloadID = UUID()
        activeDownloads[downloadID] = DownloadProgress(id: downloadID, observation: record)
        let attempt = lastDownload.begin()
        newestDownload = downloadID

        do {
            // Step 1: Download to temp — a cutout is cut again, not fetched whole.
            let tempURL: URL, suggestedFilename: String
            var companions: [URL] = []
            if let spec = record.cutout {
                let files = try await cutoutMaker(for: spec.cutBy).make(publisherID: record.publisherID, spec: spec)
                (tempURL, companions) = (files.cutout, files.companions)
                suggestedFilename = spec.fileName
            } else {
                (tempURL, suggestedFilename) = try await downloadService.downloadToTemp(publisherID: record.publisherID)
            }

            activeDownloads[downloadID]?.state = .completed

            // Step 2: into the download folder, never over another file.
            let placed: DownloadPlacement.Placed
            do {
                placed = try await DownloadPlacement.place(tempURL, named: suggestedFilename, downloads: downloadService)
            } catch {
                await discardCompanions(companions)
                throw error
            }
            let companionNote = Self.words(placeCompanions(companions, beside: URL(fileURLWithPath: placed.localPath)))

            // Step 3: keep it, with the bookmark that opens it again.
            var observation = record
            observation.localPath = placed.localPath
            observation.bookmarkData = placed.bookmark
            observation.fileSize = placed.size
            observation.downloadedAt = Date()

            let stored = observationStore.save(observation)
            if selectedObservation?.recordKey == stored.recordKey { selectedObservation = stored }
            completeFromArchive(stored)
            let saved = String(localized: "Saved in \(DownloadsFolder.url.lastPathComponent): \((placed.localPath as NSString).lastPathComponent)") + (companionNote.map { " — \($0)" } ?? "")
            lastDownload.finish(attempt, with: .success(saved))

            // Clean up active download indicator
            scheduleStatusDismiss(of: downloadID, after: 2)
            return (saved, false)

        } catch {
            activeDownloads[downloadID]?.state = .failed(error.localizedDescription)
            lastDownload.finish(attempt, with: .failure(error))
            // Auto-remove failed entry after a short delay
            scheduleStatusDismiss(of: downloadID, after: 6)
            return (Problem(error).message, true)
        }
    }

    // MARK: - Cutouts

    /// The complete observation's file on this computer, readable.
    func localFile(publisherID: String) -> URL? {
        guard let record = observationStore.whole(publisherID: publisherID) else { return nil }
        guard record.hasMainFile else { return Self.onlyKeptFileHere(record) }
        #if os(macOS)
        if let url = resolvedURL(for: record) { return url }
        #endif
        return record.resolvedReadableURL
    }

    /// A record with no main file keeps its files by name — an HST `_x1d`,
    /// fetched alone: its one file on this Mac is the file to cut. Cutting
    /// it said "none is on this computer" while it was (QA 76, 76-R-1).
    /// Several are no single file: none is chosen.
    static func onlyKeptFileHere(_ record: DownloadedObservation) -> URL? {
        let here = record.keptFiles.filter { !$0.localPath.isEmpty }
        guard here.count == 1, let file = here.first else { return nil }
        return file.local.grantedURL
    }

    /// Who makes a cutout the given way.
    func cutoutMaker(for method: CutoutMethod) -> CutoutMaker {
        switch method {
        case .soda:
            return SodaCutoutMaker(service: cutoutService)
        case .local:
            return LocalCutoutMaker(file: { [weak self] publisherID in self?.localFile(publisherID: publisherID) })
        }
    }

    /// The ways an observation's files can be cut — the downloaded file on
    /// this computer first — and, when CADC can cut none, why.
    func cutoutSources(publisherID: String) async -> (sources: [any CutoutSource], problems: [String]) {
        let options = await cutoutService.options(publisherID: publisherID)
        let local = localFile(publisherID: publisherID)
        // Its headers read off the main actor: a gzip is uncompressed first (QA 76 V2).
        let sources = await Task.detached(priority: .userInitiated) {
            CutoutSources.combine(local: local, soda: options.sources, artifacts: options.artifacts)
        }.value
        return (sources, options.problems)
    }

    /// Cut part of `details`' file on CADC's side and keep it in Research as
    /// a cutout of the observation, beside the complete one.
    @discardableResult
    func downloadCutout(of details: DownloadedObservation, _ spec: CutoutSpec) async -> DownloadOutcome {
        var record = details.withoutFile()
        record.id = UUID()
        record.cutout = spec
        record.agentAttribution = nil
        return await download(record)
    }

    /// Where a cutout's companions went, when that is not beside it.
    struct CompanionPlaces: Equatable {
        var elsewhere: [String] = []
        var lost: [String] = []
    }

    /// A cutout's companions, beside it — or in Downloads when the sandbox
    /// grants only the file the person chose.
    func placeCompanions(_ companions: [URL], beside cutout: URL) -> CompanionPlaces {
        var places = CompanionPlaces()
        for companion in companions {
            let name = companion.lastPathComponent
            if let placed = try? DownloadsFolder.move(companion, named: name, into: cutout.deletingLastPathComponent()) {
                ResultDestination.shared.kept(placed, area: .research)
                continue
            }
            do {
                let placed = try DownloadsFolder.move(companion, named: name)
                ResultDestination.shared.kept(placed, area: .research)
                places.elsewhere.append(placed.lastPathComponent)
            } catch {
                Self.logger.error("Companion \(name, privacy: .public) not saved: \(error.localizedDescription, privacy: .public)")
                try? FileManager.default.removeItem(at: companion)
                places.lost.append(name)
            }
        }
        companions.first.map(DownloadService.discardStaging)
        return places
    }

    /// The companions of a cutout that could not be kept.
    func discardCompanions(_ companions: [URL]) async {
        for companion in companions { await downloadService.deleteFileLoggingFailure(at: companion) }
        companions.first.map(DownloadService.discardStaging)
    }

    private static func words(_ places: CompanionPlaces) -> String? {
        var notes: [String] = []
        if !places.elsewhere.isEmpty { notes.append(String(localized: "\(places.elsewhere.joined(separator: ", ")) saved in Downloads")) }
        if !places.lost.isEmpty { notes.append(String(localized: "\(places.lost.joined(separator: ", ")) could not be saved")) }
        return notes.isEmpty ? nil : notes.joined(separator: " — ")
    }

    /// Keep an observation from Search in Research without its file.
    /// One already there is left as it is; returns whether it was added.
    @discardableResult
    func saveToResearch(from result: SearchResult, columns: SearchResultColumns, dataLink: DataLinkResult? = nil) -> Bool {
        let kept = observationStore.keep(DownloadedObservation.from(result: result, columns: columns, localPath: "", dataLink: dataLink))
        if kept.added { completeFromArchive(kept.record) }
        return kept.added
    }

    /// A record just added, brought up to the archive in the background, on
    /// the activity bar: one added from Search kept only what the search row
    /// had, and stayed blank where it had nothing (plan 19 R1).
    func completeFromArchive(_ record: DownloadedObservation) {
        guard let archive else { return }
        let name = record.observationID.isEmpty ? record.publisherID : record.observationID
        let tasks = tasks
        // One lookup of a record at a time.
        guard completing.insert(record.id).inserted else { return }
        Task { [weak self] in
            let observation = await tasks.track(.research, String(localized: "Archive details of \(name)")) { _ in
                await archive.observation(publisherID: record.publisherID, within: ResearchRecordRepair.requestSeconds)
            }
            guard let self else { return }
            self.completing.remove(record.id)
            if self.observationStore.complete(recordID: record.id, from: observation),
               self.selectedObservation?.id == record.id {
                self.selectedObservation = self.observationStore.observations.first { $0.id == record.id }
            }
        }
    }

    /// Delete `observation`'s file from this computer and keep the
    /// observation — its details and notes — so Download brings it back.
    func removeFile(_ observation: DownloadedObservation) async throws {
        try await removeFile(named: observation.mainFile.name, of: observation)
    }

    /// Delete `observation`'s file `name` — one of its files, or its main
    /// one — from this computer, and keep the observation (plan 34 F).
    func removeFile(named name: String, of observation: DownloadedObservation) async throws {
        if let kept = try await files.remove(fileNamed: name, of: observation.id), selectedObservation?.id == kept.id {
            selectedObservation = kept
        }
    }

    /// Takes the download's row away after a moment, and its message unless a
    /// newer download has one.
    private func scheduleStatusDismiss(of downloadID: UUID, after seconds: TimeInterval) {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self else { return }
            activeDownloads.removeValue(forKey: downloadID)
            guard newestDownload == downloadID else { return }
            if case .ready = lastDownload { lastDownload = .idle } else { lastDownload.dismiss() }
        }
    }

    /// Research has this observation's file.
    func hasMainFile(publisherID: String) -> Bool {
        observationStore.whole(publisherID: publisherID)?.hasMainFile ?? false
    }

    /// Research keeps this observation, with its file or without.
    func isInResearch(publisherID: String) -> Bool {
        observationStore.contains(publisherID: publisherID)
    }

    // MARK: - File Management

    /// - Parameter removing: wraps the record's removal, once its files are
    ///   gone — a screen animates it there.
    func deleteObservation(_ observation: DownloadedObservation,
                           removing: @escaping @MainActor (() -> Void) -> Void = { $0() }) {
        // Its files, the main one and the others (plan 34 F).
        let files = observation.localFiles
        // Delete the file off the main actor (DownloadService is an actor),
        // then apply the @Observable state mutations explicitly back on the
        // MainActor. The closure already inherits this model's @MainActor
        // isolation, but the explicit annotation + [weak self] make the
        // hop-back unambiguous under strict concurrency and avoid a strong
        // self capture for the lifetime of the file delete.
        Task { @MainActor [weak self] in
            // The file may already be gone (handled as a no-op). Any genuine
            // deletion failure is logged under category Downloads for
            // diagnostics rather than surfaced to the user mid-delete.
            for file in files {
                // Outside Verbinal's own folders, only the bookmark's scope lets it go.
                guard let url = file.bookmarked()?.url ?? file.readableURL else { continue }
                let scoped = url.startAccessingSecurityScopedResource()
                await self?.downloadService.deleteFileLoggingFailure(at: url)
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            guard let self else { return }
            // Remove metadata only after file deletion is attempted.
            removing {
                if self.selected?.id == observation.id { self.selectedObservation = nil }
                self.observationStore.remove(observation)
            }
        }
    }
}

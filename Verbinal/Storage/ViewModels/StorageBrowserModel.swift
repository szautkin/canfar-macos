// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import VerbinalKit
#if os(macOS)
import AppKit
#endif

/// Manages VOSpace file browser state: navigation, listing, sorting, operations.
@Observable
@MainActor
final class StorageBrowserModel {
    private let service: VOSpaceBrowserService
    /// Whose storage this browses.
    let username: String

    /// Opens a file in a viewer: the one named, else the one its content is
    /// for (the app's router, plan 56).
    var onOpenFile: ((URL, AppState.FileViewer?) -> Void)?

    var nodes: [VOSpaceNode] = [] { didSet { resort() } }
    var currentPath = ""
    /// The folder `nodes` list, as a path from the home; nil before the first
    /// listing. `currentPath` can be ahead of it while a folder opens.
    private(set) var listedPath: String?
    /// The folder a listing is opening, when it is another than the one
    /// listed: the screen says so instead of showing the last folder's files
    /// under the new folder's name (the person, 2026-11-28: Show in Storage
    /// seemed unanswered while a slow listing ran). Nil once it is answered.
    private(set) var opening: String?
    var selectedNode: VOSpaceNode?
    /// The folder's listing: loading, listed (when), or why not (plan 38) —
    /// and why an operation on it failed; the last listing stays.
    private(set) var listing: Phase<Date> = .idle
    /// True while a (possibly recursive) delete is in flight.
    var isDeleting = false
    /// In-flight upload or download — drives the shared status-bar progress /
    /// cancel control. Nil when idle.
    var activeTransfer: StorageTransfer?
    /// In-flight transfer work — cancelled by the status-bar × control.
    @ObservationIgnored private var transferWork: Task<Void, Never>?
    /// The newest transfer's number: a cancelled one, unwinding, touches nothing of it.
    @ObservationIgnored private var transferRound = 0
    /// The same for a delete's progress, which may arrive after it is done.
    @ObservationIgnored private var deleteRound = 0
    var statusMessage = ""

    /// True while any byte-streaming transfer is running (upload or download).
    var isTransferring: Bool { activeTransfer != nil }
    /// Busy chrome: listing, transfer, or delete.
    var isBusy: Bool { listing.isWorking || isTransferring || isDeleting }

    /// The person put the problem away.
    func dismissProblem() {
        listing.dismiss()
        statusMessage = Self.itemCount(nodes.count)
    }

    enum SortKey: String, CaseIterable { case name, size, date }
    enum SortOrder { case ascending, descending }
    var sortKey: SortKey = .name { didSet { resort() } }
    var sortOrder: SortOrder = .ascending { didSet { resort() } }

    /// The public files and folders here that usually hold secrets.
    var exposedSecrets: [VOSpaceNode] { sortedNodes.filter(\.isExposedSecret) }

    var breadcrumbs: [BreadcrumbSegment] {
        BreadcrumbSegment.fromPath(currentPath)
    }

    /// `nodes` in the order shown, sorted when they or the sort change.
    private(set) var sortedNodes: [VOSpaceNode] = []

    private func resort() {
        // Single stable pass: folders sort ahead of files, ties broken by the
        // active sort key. `sorted(by:)` is stable, so equal-priority nodes keep
        // their key order. Descending reverses the whole folders-then-files list
        // (folders are no longer guaranteed first when descending), matching the
        // prior two-filter behaviour exactly.
        let ascending = nodes.sorted { lhs, rhs in
            if lhs.isContainer != rhs.isContainer { return lhs.isContainer }
            switch sortKey {
            case .name:
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .size:
                return (lhs.sizeBytes ?? 0) < (rhs.sizeBytes ?? 0)
            case .date:
                return (lhs.lastModified ?? .distantPast) < (rhs.lastModified ?? .distantPast)
            }
        }
        sortedNodes = sortOrder == .ascending ? ascending : ascending.reversed()
    }

    private let tasks: TaskRegistry

    init(service: VOSpaceBrowserService, username: String, tasks: TaskRegistry = .shared) {
        self.service = service
        self.username = username
        self.tasks = tasks
    }

    // MARK: - Navigation

    /// Navigate to `path`, committing the breadcrumb only after the listing
    /// succeeds. On failure the previous folder stays on screen and the
    /// error is surfaced in the status bar — previously we advanced the
    /// path first, so a 404/5xx left the user looking at the old listing
    /// under a wrong breadcrumb with no visible error (the center error
    /// pane only appears when `nodes` is empty).
    func navigateTo(_ path: String) async {
        selectedNode = nil
        await loadFolder(at: path, commitPath: true)
    }

    /// Opens `path` straight away — even while the first listing is still
    /// loading, which it then answers too.
    func show(_ path: String) async {
        selectedNode = nil
        let before = currentPath
        currentPath = path
        // A listing stopped or failed leaves the list as it was, and so the
        // path, as navigateTo does: never a breadcrumb naming a folder the
        // list is not (QA 77, 77-T-1). The folder listed, not the one before:
        // that may be an earlier Show in Storage that never answered.
        if await loadFolder(at: path, commitPath: false) == .notShown, currentPath == path { currentPath = listedPath ?? before }
    }

    func goUp() async {
        guard !currentPath.isEmpty else { return }
        let parent: String
        if let lastSlash = currentPath.lastIndex(of: "/") {
            parent = String(currentPath[currentPath.startIndex..<lastSlash])
        } else {
            parent = ""
        }
        selectedNode = nil
        await loadFolder(at: parent, commitPath: true)
    }

    func refresh() async {
        await loadFolder(at: currentPath, commitPath: false)
    }

    func openNode(_ node: VOSpaceNode) async {
        if node.isContainer {
            await navigateTo(homePath(of: node))
        }
    }

    // MARK: - Operations

    func loadCurrentFolder() async {
        await loadFolder(at: currentPath, commitPath: false)
    }

    /// Load the listing for `path`. When `commitPath` is true (navigation),
    /// `currentPath` updates only on success so a backend failure never
    /// orphans the breadcrumb. Refresh keeps the path and replaces `nodes`
    /// only on success so a flaky refresh doesn't blank the list.
    /// What became of a listing: shown, overtaken by a newer one, or not
    /// shown — stopped, or failed.
    private enum Listed { case shown, overtaken, notShown }

    @discardableResult
    private func loadFolder(at path: String, commitPath: Bool) async -> Listed {
        // The last listing asked for is the one shown: an earlier one that
        // answers late must not replace it (its Attempt is not the newest).
        let attempt = listing.begin()
        opening = path == listedPath ? nil : path
        do {
            let listed = try await service.listNodes(username: username, path: path)
            guard listing.finish(attempt, with: .success(Date())) else { return .overtaken }
            nodes = listed
            listedPath = path
            opening = nil
            if commitPath { currentPath = path }
            statusMessage = Self.itemCount(listed.count)
            return .shown
        } catch {
            guard listing.finish(attempt, with: .failure(error)) else { return .overtaken }
            opening = nil
            // Keep the last successful listing + path; put the failure in
            // the status line so it's always visible (empty-state error
            // pane only covers the first-load / wiped-list case).
            if let problem = listing.problem { statusMessage = problem.message }
            return .notShown
        }
    }

    /// A listed node, as a path from the home folder. By its own path: while
    /// another folder opens, `currentPath` is not where the node is.
    private func homePath(of node: VOSpaceNode) -> String {
        guard node.path.isEmpty else { return node.path }
        let folder = listedPath ?? currentPath
        return folder.isEmpty ? node.name : "\(folder)/\(node.name)"
    }

    /// "1 item", "12 items" — the catalogue's plural rule (plan 30 N8).
    static func itemCount(_ count: Int) -> String {
        String(localized: "\(count) items")
    }

    /// Takes public access away — the person's own click, through the same
    /// ACL call `set_vospace_acl` makes; groups are left as they are.
    func makePrivate(_ targets: [VOSpaceNode]) async {
        guard !targets.isEmpty else { return }
        let label = targets.count == 1 ? targets[0].name : String(localized: "\(targets.count) items")
        let paths = targets.map(homePath(of:))
        do {
            try await tasks.track(.storage, String(localized: "Make \(label) private")) { [service, username] _ in
                for path in paths {
                    try await service.setNodeACL(username: username, path: path, groupRead: nil, groupWrite: nil, isPublic: false)
                }
            }
            await loadCurrentFolder()
            statusMessage = String(localized: "Made \(label) private")
        } catch {
            await loadCurrentFolder()
            reportError(error.localizedDescription)
        }
    }

    func deleteSelected() async {
        guard let node = selectedNode, !isDeleting else { return }
        let path = homePath(of: node)
        // Folders always walk children first — ARC refuses DELETE on
        // non-empty containers (matches confirm copy + MCP recursive).
        let recursive = node.isContainer
        let task = tasks.begin(.storage, String(localized: "Delete \(node.name)"))
        isDeleting = true
        listing.dismiss()
        statusMessage = recursive
            ? String(format: String(localized: "Deleting folder %@…"), node.name)
            : String(format: String(localized: "Deleting %@…"), node.name)
        deleteRound += 1
        let round = deleteRound
        defer { isDeleting = false }
        do {
            let count = try await service.deleteNode(
                username: username,
                path: path,
                recursive: recursive
            ) { [weak self] deleted, _ in
                Task { @MainActor [weak self] in
                    guard let self, round == self.deleteRound else { return }
                    self.statusMessage = String(localized: "Deleting… \(deleted) items")
                }
            }
            deleteRound += 1
            selectedNode = nil
            let doneMessage = count == 1
                ? String(localized: "Deleted \(node.name)")
                : String(
                    format: String(localized: "Deleted %lld items"),
                    Int64(count)
                )
            await loadCurrentFolder()
            // Refresh replaces status with the item count — restore the
            // delete summary so the user sees what just happened.
            statusMessage = doneMessage
            task.succeed(doneMessage)
        } catch is CancellationError {
            deleteRound += 1
            listing.dismiss()
            task.abandon()
            await loadCurrentFolder()
            statusMessage = String(localized: "Delete cancelled")
        } catch {
            deleteRound += 1
            task.fail(error.localizedDescription)
            await loadCurrentFolder()
            reportError(error.localizedDescription)
        }
    }

    /// Makes the folder `name` here; answers why it could not, nil when it did.
    @discardableResult
    func createFolder(name: String) async -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/") else {
            let why = String(localized: "Invalid folder name")
            reportError(why)
            return why
        }
        do {
            try await tasks.track(.storage, String(localized: "New folder \(trimmed)")) { [service, username, currentPath] _ in
                try await service.createFolder(username: username, parentPath: currentPath, folderName: trimmed)
            }
            await loadCurrentFolder()
            if listing.problem == nil { statusMessage = String(localized: "Created folder \(trimmed)") }
            return nil
        } catch {
            reportError(error.localizedDescription)
            return error.localizedDescription
        }
    }

    /// Surface a failure in both the center error pane (when the list is
    /// empty) and the always-visible status bar.
    private func reportError(_ message: String) {
        listing.fail(Problem(.other, message))
        statusMessage = message
    }

    #if os(macOS)
    func uploadWithPicker() async {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.title = "Upload File"

        let response = await UIPresentations.shared.runModal(panel, "Upload File")
        guard response == .OK, let fileURL = panel.url else { return }

        await performUpload(fileURL: fileURL)
    }

    func downloadSelected() async {
        guard let node = selectedNode, !node.isContainer else { return }
        let path = homePath(of: node)
        let filename = node.name

        // Destination first — Mac convention. Progress/cancel only start
        // after the user commits a path (canceling the panel is a no-op).
        let panel = NSSavePanel()
        panel.nameFieldStringValue = filename
        panel.canCreateDirectories = true
        panel.title = "Save File"
        guard await UIPresentations.shared.runModal(panel, "Save File") == .OK, let saveURL = panel.url else { return }

        let outcome = await performDownload(
            remotePath: path,
            fileName: filename,
            expectedTotal: node.sizeBytes ?? 0
        )
        guard case .success(let tempURL, _) = outcome else { return }

        let didStart = saveURL.startAccessingSecurityScopedResource()
        defer { if didStart { saveURL.stopAccessingSecurityScopedResource() } }
        do {
            try Self.save(tempURL, to: saveURL)
            statusMessage = String(localized: "Saved \(filename)")
        } catch {
            reportError(error.localizedDescription)
        }
    }

    /// Puts a download where the person chose. A file already there is let go
    /// only once the new one takes its place; the download's folder goes too.
    static func save(_ tempURL: URL, to saveURL: URL) throws {
        defer { VOSpaceBrowserService.discard(tempURL) }
        try FileHelper.moveReplacing(from: tempURL, to: saveURL)
    }

    /// Downloads `node` to a temporary file and opens it in `viewer`, else in
    /// the viewer its content is for (plan 55 1.5): a spectrum in Spec
    /// Viewer, an image in the FITS Viewer; a cube asks.
    func open(_ node: VOSpaceNode, in viewer: AppState.FileViewer? = nil) async {
        let path = homePath(of: node)
        let outcome = await performDownload(
            remotePath: path,
            fileName: node.name,
            expectedTotal: node.sizeBytes ?? 0
        )
        guard case .success(let tempURL, _) = outcome else { return }
        statusMessage = ""
        FileOrigins.shared.noteFromStorage(tempURL, path: path)
        onOpenFile?(tempURL, viewer)
    }

    /// Upload a file dropped from Finder.
    func uploadDroppedFile(_ fileURL: URL) async {
        let scoped = fileURL.startAccessingSecurityScopedResource()
        defer { if scoped { fileURL.stopAccessingSecurityScopedResource() } }
        if (try? fileURL.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
            reportError(String(localized: "\(fileURL.lastPathComponent) is a folder: drop the files in it instead"))
            return
        }
        await performUpload(fileURL: fileURL)
    }

    /// Cancel the in-flight upload or download. Safe no-op when idle.
    func cancelTransfer() {
        transferWork?.cancel()
    }

    private enum DownloadOutcome {
        case success(tempURL: URL, filename: String)
        case cancelled
        case failed
    }

    private func performUpload(fileURL: URL) async {
        let fileName = fileURL.lastPathComponent
        let remotePath = currentPath.isEmpty ? fileName : "\(currentPath)/\(fileName)"
        // Open-panel / drag-drop URLs need the security scope before
        // `resourceValues` will return a size.
        let fileSize = VOSpaceBrowserService.fileByteCount(at: fileURL)

        await runTransfer(
            StorageTransfer(
                kind: .upload,
                fileName: fileName,
                fraction: fileSize > 0 ? 0 : nil,
                bytesTransferred: 0,
                bytesTotal: fileSize
            )
        ) { [service, username] onProgress in
            try await service.uploadFile(
                username: username,
                remotePath: remotePath,
                fileURL: fileURL,
                onProgress: onProgress
            )
            return ()
        } onSuccess: { _ in
            await self.loadCurrentFolder()
        }
    }

    private func performDownload(
        remotePath: String,
        fileName: String,
        expectedTotal: Int64
    ) async -> DownloadOutcome {
        var result: DownloadOutcome = .failed
        await runTransfer(
            StorageTransfer(
                kind: .download,
                fileName: fileName,
                fraction: expectedTotal > 0 ? 0 : nil,
                bytesTransferred: 0,
                bytesTotal: expectedTotal
            )
        ) { [service, username] onProgress in
            try await service.downloadFile(
                username: username,
                path: remotePath,
                expectedTotal: expectedTotal,
                onProgress: onProgress
            )
        } discard: { pair in
            VOSpaceBrowserService.discard(pair.tempURL)
        } onSuccess: { pair in
            result = .success(tempURL: pair.tempURL, filename: pair.filename)
        } onCancelled: {
            result = .cancelled
        } onFailed: {
            result = .failed
        }
        return result
    }

    /// Single pipeline for upload and download: one active transfer, one
    /// cancel handle, one throttled progress updater, one status-bar contract.
    /// `discard` drops the result of work cancelled as it finished; without
    /// it, what finished stands (an upload is in storage by then).
    func runTransfer<Result>(
        _ seed: StorageTransfer,
        work: @escaping @Sendable (
            _ onProgress: @escaping NetworkClient.TransferProgressHandler
        ) async throws -> Result,
        discard: (@MainActor (Result) -> Void)? = nil,
        onSuccess: @escaping @MainActor (Result) async -> Void,
        onCancelled: (@MainActor () -> Void)? = nil,
        onFailed: (@MainActor () -> Void)? = nil
    ) async {
        transferWork?.cancel()
        transferRound += 1
        let round = transferRound

        listing.dismiss()
        activeTransfer = seed
        statusMessage = seed.bytesTotal > 0
            ? seed.progressiveStatus(bytesTransferred: 0, bytesTotal: seed.bytesTotal)
            : seed.indeterminateStatus()

        let throttle = TransferProgressThrottle()
        let task = tasks.begin(.storage, seed.kind == .upload
            ? String(localized: "Upload \(seed.fileName)") : String(localized: "Download \(seed.fileName)"))
        let workTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if round == self.transferRound {
                    self.activeTransfer = nil
                    self.transferWork = nil
                }
            }
            do {
                let result = try await work { [weak self] transferred, total in
                    guard throttle.shouldPublish(transferred: transferred, total: total) else { return }
                    // Progress arrives off-main (URLSession / KVO). Hop once;
                    // don't touch `self` on the callback queue.
                    Task { @MainActor [weak self] in
                        guard let self, round == self.transferRound else { return }
                        self.applyTransferProgress(transferred: transferred, total: total)
                    }
                }
                if Task.isCancelled, let discard {
                    discard(result)
                    throw CancellationError()
                }
                if round == self.transferRound, var transfer = self.activeTransfer {
                    transfer.fraction = 1
                    transfer.bytesTransferred = max(transfer.bytesTotal, transfer.bytesTransferred)
                    self.activeTransfer = transfer
                    self.statusMessage = transfer.completedStatus()
                }
                task.succeed()
                await onSuccess(result)
            } catch is CancellationError {
                if round == self.transferRound {
                    self.statusMessage = seed.cancelledStatus
                    self.listing.dismiss()
                }
                task.abandon()
                onCancelled?()
            } catch {
                if round == self.transferRound { self.reportError(error.localizedDescription) }
                task.fail(error.localizedDescription)
                onFailed?()
            }
        }
        transferWork = workTask
        await workTask.value
    }

    private func applyTransferProgress(transferred: Int64, total: Int64) {
        guard var transfer = activeTransfer else { return }
        // Prefer the latest server/listing total, but never drop a known
        // seed (listing `#length`) when a callback omits Content-Length.
        let effectiveTotal = max(total, transfer.bytesTotal)
        guard effectiveTotal > 0 || transferred > 0 else { return }
        transfer.bytesTransferred = transferred
        if effectiveTotal > 0 {
            transfer.bytesTotal = effectiveTotal
            transfer.fraction = min(1, Double(transferred) / Double(effectiveTotal))
        } else {
            // Unknown size — keep the spinner; don't pin the bar at 100%.
            transfer.fraction = nil
        }
        activeTransfer = transfer
        statusMessage = transfer.progressiveStatus(
            bytesTransferred: transferred,
            bytesTotal: transfer.bytesTotal
        )
    }
    #endif

    func toggleSort(_ key: SortKey) {
        if sortKey == key {
            sortOrder = sortOrder == .ascending ? .descending : .ascending
        } else {
            sortKey = key
            sortOrder = .ascending
        }
    }

    /// Full VOSpace URI for clipboard.
    func vospaceURI(for node: VOSpaceNode) -> String {
        VOSpaceBrowserService.nodeURI(for: "\(username)/\(homePath(of: node))")
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation

/// Manages the local file browser sidebar.
@Observable
@MainActor
final class FileBrowserModel {
    var rootURL: URL
    var currentURL: URL
    var nodes: [LocalFileNode] = []
    var filterText = ""
    var showOnlySupportedTypes = true
    /// The folder's listing (plan 38): listed (when), or why the folder
    /// itself could not be read — the sidebar says so instead of looking empty.
    private(set) var listing: Phase<Date> = .idle
    /// Count of entries in the last load whose metadata read failed and were
    /// omitted from `nodes`, so a partial read is flagged rather than silently
    /// dropping files.
    private(set) var loadSkippedCount = 0

    /// True when the current folder is outside the sandbox's reach and the
    /// user hasn't granted access — drives the "Grant Access…" prompt
    /// instead of a bare permission error (2026-07-21 Mac QA, F14).
    private(set) var needsGrant = false

    /// User-granted folder access, injected from `AppState`. `nil` in
    /// previews/tests falls back to Downloads-only reach.
    var access: LocalFolderAccessStore?

    /// The folder panel is up.
    private(set) var isGranting = false
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var listedFolder: URL?

    var filteredNodes: [LocalFileNode] {
        var filtered = nodes
        if showOnlySupportedTypes {
            filtered = filtered.filter { $0.isDirectory || $0.isFITS || LocalFileNode.supportedExtensions.contains($0.fileExtension) }  // a .fits.gz too (QA 76 V2)
        }
        if !filterText.isEmpty {
            let query = filterText.lowercased()
            filtered = filtered.filter { $0.name.lowercased().contains(query) }
        }
        return filtered
    }

    init() {
        // Start in Downloads — the one user folder the sandbox grants by
        // default, so the browser opens to something readable instead of
        // ~/Documents (which is denied until the user grants it). The
        // person's own, as `list_local_folder` lists it: in the sandbox,
        // FileManager's is the container's link to it (plan 30 F).
        let start = LocalFolderAccessStore.userFacingDownloadsRoot
        self.rootURL = start
        self.currentURL = start
    }

    /// Grant access to the current folder (or a folder the user picks)
    /// via the sandbox powerbox, then reload. No-op without an access
    /// store.
    func grantAccessToCurrentFolder() async {
        guard let access, !isGranting else { return }
        isGranting = true
        defer { isGranting = false }
        do {
            currentURL = try await access.grantAccess(startingAt: currentURL)
            loadDirectory()
        } catch is CancellationError {
            // The person closed the panel.
        } catch {
            listing.finish(listing.begin(), with: .failure(error))
        }
    }

    /// Lists `currentURL`, off the main thread: a large or networked folder
    /// takes its time. The task ends when the listing is shown.
    @discardableResult
    func loadDirectory() -> Task<Void, Never> {
        loading?.cancel()
        let attempt = listing.begin()
        let folder = currentURL
        loadSkippedCount = 0
        needsGrant = false
        // Another folder's entries are not this one's.
        if listedFolder != folder {
            nodes = []
            listedFolder = folder
        }
        // Cheap pre-check: if the folder is outside the sandbox's reach and
        // hasn't been granted, surface the grant prompt rather than letting
        // the enumeration fail with a raw permission error.
        if let access, !access.hasAccess(to: folder) {
            nodes = []
            needsGrant = true
            listing.finish(attempt, with: .success(Date()))
            return Task {}
        }
        let task = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { Result { try Self.entries(of: folder) } }.value
            // A newer load has the screen.
            guard let self, !Task.isCancelled else { return }
            switch result {
            case .success(let found):
                self.nodes = found.nodes
                self.loadSkippedCount = found.skipped
                self.listing.finish(attempt, with: .success(Date()))
            case .failure(let error):
                self.nodes = []
                self.listing.finish(attempt, with: .failure(error))
            }
        }
        loading = task
        return task
    }

    private nonisolated static func entries(of folder: URL) throws -> (nodes: [LocalFileNode], skipped: Int) {
        // The folder a link points to: listing the link itself fails, as
        // "The file "Downloads" couldn't be opened" (plan 30 F).
        let contents = try FileManager.default.contentsOfDirectory(
            at: folder.resolvingSymlinksInPath(),
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )

        var skipped = 0
        let nodes = contents.compactMap { url -> LocalFileNode? in
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey]) else {
                skipped += 1   // count, don't silently vanish
                return nil
            }
            return LocalFileNode(
                id: url.path,
                name: url.lastPathComponent,
                url: url,
                isDirectory: values.isDirectory ?? false,
                fileSize: values.fileSize.map(Int64.init)
            )
        }
        .sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        return (nodes, skipped)
    }

    func navigateInto(_ node: LocalFileNode) {
        guard node.isDirectory else { return }
        currentURL = node.url
        loadDirectory()
    }

    func goUp() {
        guard canGoUp else { return }
        let parent = currentURL.deletingLastPathComponent()
        // Out of reach above a granted folder: back to where the browser
        // starts, not up towards "/".
        currentURL = access?.hasAccess(to: parent) == false ? rootURL : parent
        loadDirectory()
    }

    var canGoUp: Bool {
        let here = currentURL.resolvingSymlinksInPath().standardizedFileURL.path
        return here != "/" && here != rootURL.resolvingSymlinksInPath().standardizedFileURL.path
    }

    var breadcrumbName: String {
        currentURL.lastPathComponent
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import AppKit
import os.log
import VerbinalKit

/// Opening a record's files on this Mac, in Verbinal or in their own apps,
/// and showing them in the Finder.
extension ResearchModel {
    /// Opens one of a record's files (plan 34 F) as `openFile` opens its
    /// main one: a FITS file in Verbinal, anything else in its app.
    func open(_ file: KeptFile, in viewer: AppState.FileViewer? = nil) {
        guard file.local.exists else { return }
        guard let url = file.local.grantedURL ?? file.local.url else { return }
        if FileHelper.isFITS(name: url.lastPathComponent) {
            onOpenFile?(url, viewer)
        } else {
            let didStart = url.startAccessingSecurityScopedResource()
            NSWorkspace.shared.open(url)
            if didStart { url.stopAccessingSecurityScopedResource() }
        }
    }

    /// Shows one of a record's files in the Finder.
    func reveal(_ file: KeptFile) {
        guard let url = file.local.grantedURL ?? file.local.url else { return }
        NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: url.deletingLastPathComponent().path)
    }

    /// Shows all of the record's files on this Mac in the Finder, selected
    /// together: its rows no longer have their own (plan 46).
    func revealInFinder(_ observation: DownloadedObservation) {
        let urls = revealURLs(observation)
        guard !urls.isEmpty else { return }
        // NSWorkspace runs in Finder's process and has its own grant — no
        // start/stopAccessingSecurityScopedResource needed here.
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    /// The record's files on this Mac, the main one first.
    func revealURLs(_ observation: DownloadedObservation) -> [URL] {
        observation.openableFiles.compactMap { file in
            file.isMain ? resolvedURL(for: observation) ?? observation.localURL
                : file.local.grantedURL ?? file.local.url
        }
    }

    /// Opens one of the record's files — its main one as `openFile` does,
    /// with the re-grant its old records may need; another as `open(_:in:)`
    /// does (plan 57).
    func open(_ file: KeptFile, of observation: DownloadedObservation, in viewer: AppState.FileViewer? = nil) {
        if file.isMain { openFile(observation, in: viewer) } else { open(file, in: viewer) }
    }

    func openFile(_ observation: DownloadedObservation, in viewer: AppState.FileViewer? = nil) {
        // Prefer the security-scoped bookmark — the only path that works for
        // files outside ~/Downloads after app restart. Fall back to a
        // path-only URL for legacy rows; if that fails the permission probe,
        // route through the re-grant flow.
        guard observation.hasMainFile else { return }
        let resolved = resolvedURL(for: observation)
        let candidate = resolved ?? URL(fileURLWithPath: observation.localPath)

        guard FileManager.default.fileExists(atPath: candidate.path) else { return }

        let isFITS = FileHelper.isFITS(name: candidate.lastPathComponent)

        // Path-only URL + sandbox refuses the read → ask the user to
        // re-grant access via NSOpenPanel pre-targeted to the file.
        if resolved == nil && !FileManager.default.isReadableFile(atPath: candidate.path) {
            requestAccessRegrant(for: observation, in: viewer)
            return
        }

        if isFITS {
            // FITSViewerModel.open / .selectHDU each call
            // `start/stopAccessingSecurityScopedResource()` around their own
            // `Data(contentsOf:)` reads — they manage their own scope window.
            onOpenFile?(candidate, viewer)
        } else {
            // For external apps via NSWorkspace, hold scope around the
            // launch call so the kernel grant is active when AppKit hands
            // the URL to the other process.
            let didStart = candidate.startAccessingSecurityScopedResource()
            NSWorkspace.shared.open(candidate)
            if didStart { candidate.stopAccessingSecurityScopedResource() }
        }
    }

    /// Resolve `observation.bookmarkData` to a fresh security-scoped URL.
    /// Returns `nil` when:
    ///  • the observation has no bookmark (legacy save), or
    ///  • the bookmark was created on a different volume / removed file, or
    ///  • the system refuses to start the security scope.
    /// Stale bookmarks are silently re-created so the next save persists
    /// the refreshed token.
    ///
    /// **Important — scope handoff contract:**
    /// This function returns the resolved URL *without* an active scope.
    /// Callers must call `startAccessingSecurityScopedResource()` (paired
    /// with stop) around any actual file read. The internal scope pair here
    /// is a *liveness probe* only: it confirms the bookmark resolves and
    /// the kernel will accept a future start; it doesn't keep the URL
    /// readable across the function boundary. Holding scope until the
    /// async caller finishes would require a closure or a `ScopedAccess`
    /// reference type — instead we let the FITS viewer / NSWorkspace
    /// callers manage scope explicitly (see ``openFile``).
    func resolvedURL(for observation: DownloadedObservation) -> URL? {
        guard let (url, stale) = observation.bookmarkedFile() else { return nil }

        // Liveness probe: if start fails, the bookmark is unusable (volume
        // missing, file removed, sandbox revoked the grant). Treat as no
        // bookmark and let the legacy / re-grant fallback take over.
        guard url.startAccessingSecurityScopedResource() else { return nil }
        defer { url.stopAccessingSecurityScopedResource() }

        if stale {
            // Re-mint the bookmark off the resolved URL so persistence stays
            // valid; no UI prompt — the user already granted access once.
            if let fresh = try? url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            ) {
                var updated = observation
                updated.bookmarkData = fresh
                observationStore.save(updated)
            }
        }
        return url
    }

    /// User-facing re-grant prompt for legacy observations whose bookmark
    /// is missing. Pre-targets `NSOpenPanel` at the saved file so the user
    /// sees the file pre-selected — they just confirm.
    private func requestAccessRegrant(for observation: DownloadedObservation, in viewer: AppState.FileViewer?) {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Re-grant Access")
        let filename = observation.filename
        panel.message = String(
            localized: "Verbinal needs your permission to re-open \(filename). Click Open to confirm."
        )
        panel.prompt = String(localized: "Open")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        let url = URL(fileURLWithPath: observation.localPath)
        panel.directoryURL = url.deletingLastPathComponent()
        panel.nameFieldStringValue = url.lastPathComponent

        guard UIPresentations.shared.runModal(panel, "Re-grant Access") == .OK, let pickedURL = panel.url else { return }

        // Persist the freshly-granted bookmark so the next open works
        // without prompting.
        var updated = observation
        updated.localPath = pickedURL.path
        do {
            updated.bookmarkData = try pickedURL.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
        } catch {
            // It opens now; a later launch asks again.
            updated.bookmarkData = nil
            Self.logger.warning("No bookmark for the re-granted file: \(error.localizedDescription, privacy: .public)")
        }
        observationStore.save(updated)

        if FileHelper.isFITS(name: pickedURL.lastPathComponent) {
            onOpenFile?(pickedURL, viewer)
        } else {
            NSWorkspace.shared.open(pickedURL)
        }
    }
}
#endif

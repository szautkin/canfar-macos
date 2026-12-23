// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os.log
#if os(macOS)
import AppKit
#endif

/// The person's choice of download folder (plan 34 F): Settings ▸ General ▸
/// Downloads, and the line under an observation's files. Kept with an
/// app-scope bookmark, as granted folders are, and opened for the app's
/// run; `DownloadsFolder` reads it. The person's: an assistant cannot
/// change it.
@Observable
@MainActor
final class DownloadFolderSetting {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "DownloadFolder")
    private static let key = "verbinal.downloads.folderBookmark"

    /// Where downloads go now.
    private(set) var folder: URL = DownloadsFolder.system
    /// True while it is `~/Downloads`.
    private(set) var isDownloads = true
    /// The chosen folder's name when it cannot be opened now — a drive not
    /// mounted, a folder moved — and downloads go to `~/Downloads` instead.
    private(set) var unavailable: String?
    /// The folder just chosen that could not be kept: downloads go where they did.
    private(set) var notKept: String?

    private let defaults: UserDefaults
    /// Where the choice is told: `DownloadsFolder`, except in an instance kept apart from it.
    private let publish: (URL?) -> Void
    /// The chosen folder whose access is held, to give back on a change.
    @ObservationIgnored private var opened: URL?

    init(defaults: UserDefaults = .standard,
         publish: @escaping (URL?) -> Void = { url in DownloadsFolder.chosen.withLock { $0 = url } }) {
        self.defaults = defaults
        self.publish = publish
        resolve()
    }

    deinit {
        opened?.stopAccessingSecurityScopedResource()
    }

    /// The folder as the person reads it: `~/Downloads`, `~/Data/CFHT`.
    var displayPath: String {
        #if os(macOS)
        let home = LocalFolderAccessStore.realUserHome().path
        #else
        let home = NSHomeDirectory()
        #endif
        let path = folder.path
        return path == home || path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    #if os(macOS)
    /// Downloads go to `url` from now on.
    func choose(_ url: URL) {
        // By path: two URLs of one folder can differ by a trailing slash.
        if url.standardizedFileURL.resolvingSymlinksInPath().path == DownloadsFolder.system.path {
            useDownloads()
            return
        }
        do {
            let bookmark = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            defaults.set(bookmark, forKey: Self.key)
        } catch {
            Self.logger.error("download folder not kept: \(error.localizedDescription, privacy: .public)")
            notKept = url.lastPathComponent
            return
        }
        resolve()
    }
    #endif

    /// Back to `~/Downloads`.
    func useDownloads() {
        defaults.removeObject(forKey: Self.key)
        resolve()
    }

    #if os(macOS)
    /// Asks the person for a folder, starting at the current one.
    func chooseWithPanel() {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose the Download Folder")
        panel.prompt = String(localized: "Choose")
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder
        guard UIPresentations.shared.runModal(panel, "Choose the Download Folder") == .OK, let url = panel.url else { return }
        choose(url)
    }

    func showInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }
    #endif

    /// Opens the kept choice — or none — and tells `DownloadsFolder`.
    private func resolve() {
        opened?.stopAccessingSecurityScopedResource()
        opened = nil
        unavailable = nil
        notKept = nil
        var chosen: URL?
        #if os(macOS)
        if let data = defaults.data(forKey: Self.key) {
            var stale = false
            var resolved: URL?
            do {
                resolved = try URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale)
            } catch {
                Self.logger.error("download folder bookmark not resolved: \(error.localizedDescription, privacy: .public)")
            }
            if let url = resolved, url.startAccessingSecurityScopedResource() {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    opened = url
                    chosen = url
                    if stale {
                        do {
                            defaults.set(try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil),
                                         forKey: Self.key)
                        } catch {
                            Self.logger.error("download folder bookmark not renewed: \(error.localizedDescription, privacy: .public)")
                        }
                    }
                } else {
                    url.stopAccessingSecurityScopedResource()
                    unavailable = url.lastPathComponent
                }
            } else {
                unavailable = String(localized: "the chosen folder")
            }
        }
        #endif
        publish(chosen)
        folder = chosen ?? DownloadsFolder.system
        isDownloads = chosen == nil
    }
}

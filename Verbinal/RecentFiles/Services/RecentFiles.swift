// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os.log
import VerbinalKit

/// A recently opened file — a security-scoped bookmark, so a sandboxed app
/// can open it again after a relaunch.
struct RecentFile: Codable, Identifiable, Equatable, Sendable {
    let name: String
    let path: String
    let bookmark: Data
    var id: String { path }
}

/// The files a viewer opened lately, newest first — one kind per viewer,
/// one store and one list for all of them.
@Observable
@MainActor
final class RecentFiles {
    static let fits = shared("fitsViewer.recents")
    /// The key the cube viewer's recents were always kept under.
    static let cubes = shared("cubeViewer.recents")
    static let spectra = shared("specViewer.recents")

    /// The app's own list; in a test host a list apart: a test that opens a
    /// file pushed the oldest of the person's recents out of a full one.
    private static func shared(_ key: String) -> RecentFiles {
        RecentFiles(key: AppSupport.isTestHost ? "test.\(key)" : key)
    }

    static let limit = 8
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "RecentFiles")

    private(set) var items: [RecentFile]
    private let key: String
    private let defaults: UserDefaults

    init(key: String, defaults: UserDefaults = .standard) {
        self.key = key
        self.defaults = defaults
        do {
            items = try defaults.data(forKey: key).map { try JSONDecoder().decode([RecentFile].self, from: $0) } ?? []
        } catch {
            Self.logger.error("Recent files not read: \(error.localizedDescription, privacy: .public)")
            items = []
        }
    }

    /// Remembers `url` at the top; a file whose bookmark cannot be made is
    /// not, nor one in the temporary folder — a figure's own file, gone
    /// soon (plan 30 N6).
    func add(_ url: URL) {
        guard !Self.isTemporary(url) else { return }
        let bookmark: Data
        do {
            bookmark = try url.bookmarkData(options: Self.bookmarkOptions, includingResourceValuesForKeys: nil, relativeTo: nil)
        } catch {
            Self.logger.notice("Not remembered, no bookmark: \(error.localizedDescription, privacy: .public)")
            return
        }
        // The same file by either of its paths (a link, the container's Downloads) is one entry.
        let path = Self.normalized(url.path)
        items.removeAll { Self.normalized($0.path) == path }
        items.insert(RecentFile(name: url.lastPathComponent, path: url.path, bookmark: bookmark), at: 0)
        items = Array(items.prefix(Self.limit))
        save()
    }

    /// The file again, or nil — and it is forgotten — when it is gone.
    func resolve(_ recent: RecentFile) -> URL? {
        guard let found = Self.find(recent, options: Self.resolveOptions) else {
            if !Self.isOnAnUnmountedVolume(recent.path) { remove(recent) }
            return nil
        }
        if found.current != recent, let index = items.firstIndex(of: recent) {
            items[index] = found.current
            save()
        }
        return found.url
    }

    /// The files still there, newest first; those gone are forgotten (plan 30 N6).
    /// One on a drive or share not mounted now is left out, not forgotten.
    func present() -> [RecentFile] {
        var there: [RecentFile] = []
        let kept = items.compactMap { recent -> RecentFile? in
            // Looking only: no drive is mounted and nothing asks the person.
            if let found = Self.find(recent, options: Self.probeOptions) {
                there.append(found.current)
                return found.current
            }
            return Self.isOnAnUnmountedVolume(recent.path) ? recent : nil
        }
        if kept != items {
            items = kept
            save()
        }
        return there
    }

    /// The file a recent one's bookmark points at, when it is there — looked
    /// at within its scope, as a sandboxed app must — and the entry as it now
    /// is: a moved or renamed file by its new path, a stale bookmark renewed.
    private static func find(_ recent: RecentFile,
                             options: URL.BookmarkResolutionOptions) -> (url: URL, current: RecentFile)? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: recent.bookmark, options: options,
                                 relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard stale || normalized(url.path) != normalized(recent.path) else { return (url, recent) }
        do {
            let bookmark = try url.bookmarkData(options: bookmarkOptions, includingResourceValuesForKeys: nil, relativeTo: nil)
            return (url, RecentFile(name: url.lastPathComponent, path: url.path, bookmark: bookmark))
        } catch {
            logger.notice("Bookmark not renewed: \(error.localizedDescription, privacy: .public)")
            return (url, recent)
        }
    }

    private static func normalized(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    private static func isOnAnUnmountedVolume(_ path: String) -> Bool {
        let parts = URL(fileURLWithPath: path).pathComponents
        guard parts.count > 2, parts[1] == "Volumes" else { return false }
        return !FileManager.default.fileExists(atPath: "/Volumes/\(parts[2])")
    }

    static func isTemporary(_ url: URL) -> Bool {
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL.path
        return url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(temporary + "/")
    }

    func remove(_ recent: RecentFile) {
        items.removeAll { $0.id == recent.id }
        save()
    }

    private func save() {
        do {
            defaults.set(try JSONEncoder().encode(items), forKey: key)
        } catch {
            Self.logger.error("Recent files not saved: \(error.localizedDescription, privacy: .public)")
        }
    }

    #if os(macOS)
    private static let bookmarkOptions: URL.BookmarkCreationOptions = [.withSecurityScope]
    private static let resolveOptions: URL.BookmarkResolutionOptions = [.withSecurityScope]
    private static let probeOptions: URL.BookmarkResolutionOptions = [.withSecurityScope, .withoutUI, .withoutMounting]
    #else
    private static let bookmarkOptions: URL.BookmarkCreationOptions = []
    private static let resolveOptions: URL.BookmarkResolutionOptions = []
    private static let probeOptions: URL.BookmarkResolutionOptions = [.withoutUI, .withoutMounting]
    #endif
}

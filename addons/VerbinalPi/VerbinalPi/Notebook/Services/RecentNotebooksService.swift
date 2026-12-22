// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os.log
import VerbinalKit

struct RecentNotebookEntry: Codable, Identifiable, Equatable {
    let id: UUID
    let path: String
    let name: String
    let openedAt: Date
    /// What lets the sandbox open the file again after a relaunch.
    var bookmark: Data?

    init(url: URL) {
        let url = url.standardizedFileURL
        self.id = UUID()
        self.path = url.path
        self.name = url.lastPathComponent
        self.openedAt = Date()
        self.bookmark = try? url.bookmarkData(options: .withSecurityScope)
    }

    /// The file, with its access scope when a bookmark can be resolved.
    func resolvedURL() -> URL {
        if let bookmark {
            var stale = false
            // A stale bookmark still resolves; opening records a fresh one.
            if let url = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope,
                                  relativeTo: nil, bookmarkDataIsStale: &stale) {
                return url
            }
        }
        return URL(fileURLWithPath: path)
    }
}

@Observable
@MainActor
final class RecentNotebooksService {
    private static let logger = Logger(subsystem: "com.codebg.VerbinalPi", category: "RecentNotebooks")
    private let maxEntries = 15
    private let persistence: DiskPersistence<[RecentNotebookEntry]>
    private(set) var entries: [RecentNotebookEntry] = []

    init(fileName: String = "recent-notebooks.json") {
        self.persistence = DiskPersistence(
            subdirectory: "Verbinal/Notebook",
            fileName: fileName,
            logger: Self.logger
        )
        self.entries = persistence.read() ?? []
    }

    func add(url: URL) {
        let entry = RecentNotebookEntry(url: url)
        entries.removeAll { $0.path == entry.path }
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries = Array(entries.prefix(maxEntries))
        }
        persistence.write(entries)
    }

    func remove(_ entry: RecentNotebookEntry) {
        entries.removeAll { $0.id == entry.id }
        persistence.write(entries)
    }

    func clear() {
        entries.removeAll()
        persistence.write(entries)
    }
}

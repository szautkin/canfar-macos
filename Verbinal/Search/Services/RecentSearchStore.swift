// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os.log
import VerbinalKit

// `@MainActor` to match SavedQueryStore: the @Sendable MCP applier structs
// hold this store, and the @Observable state must mutate on the main actor.
@Observable
@MainActor
final class RecentSearchStore {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "RecentSearches")
    /// The last 100, the same on every device that keeps the person's work
    /// in VOSpace (plan 36 decision 5).
    private let maxEntries = 100
    private let persistence: DiskPersistence<[RecentSearch]>
    private(set) var searches: [RecentSearch] = []

    /// Where the person's changes to the list are recorded (plan 23 C). A
    /// search joining it is the app's bookkeeping, not a change.
    private let changes: ChangeLog

    init(fileName: String = "recent_searches.json", changes: ChangeLog = .shared) {
        self.changes = changes
        self.persistence = DiskPersistence(
            subdirectory: "Verbinal",
            fileName: fileName,
            logger: Self.logger
        )
        self.searches = persistence.read() ?? []
    }

    func save(_ search: RecentSearch) {
        searches.removeAll { $0.id == search.id || Self.isSameSearch($0, search) }
        var updated = search
        updated.savedAt = Date()
        searches.insert(updated, at: 0)
        if searches.count > maxEntries {
            searches = Array(searches.prefix(maxEntries))
        }
        persistence.write(searches)
    }

    /// An editor query's form is empty, so its text tells two apart.
    private static func isSameSearch(_ a: RecentSearch, _ b: RecentSearch) -> Bool {
        a.formSnapshot == b.formSnapshot && a.adql == b.adql
    }

    func remove(_ search: RecentSearch) {
        guard searches.contains(where: { $0.id == search.id }) else { return }
        searches.removeAll { $0.id == search.id }
        persistence.write(searches)
        changes.done("remove_recent_search", "the recent search \"\(search.name)\"")
    }

    func rename(_ search: RecentSearch, to newName: String) {
        if let idx = searches.firstIndex(where: { $0.id == search.id }) {
            let oldName = searches[idx].name
            searches[idx].name = newName
            searches[idx].changedAt = Date()
            persistence.write(searches)
            changes.done("rename_recent_search", "the recent search \"\(oldName)\" to \"\(newName)\"")
        }
    }

    // MARK: - From another device (plan 36 3.5)

    /// Keeps `search` as another device has it, in its place among the
    /// newest. The same search run on two devices is one: the newer stays.
    func keep(_ search: RecentSearch) {
        let count = searches.count
        searches.removeAll { $0.id == search.id }
        if let same = searches.firstIndex(where: { Self.isSameSearch($0, search) }) {
            guard searches[same].savedAt < search.savedAt else {
                if searches.count != count { persistence.write(searches) }
                return
            }
            searches.remove(at: same)
        }
        searches.append(search)
        searches.sort { $0.savedAt > $1.savedAt }
        searches = Array(searches.prefix(maxEntries))
        persistence.write(searches)
    }

    func remove(id: UUID) {
        searches.removeAll { $0.id == id }
        persistence.write(searches)
    }

    func clear() {
        let count = searches.count
        guard count > 0 else { return }
        searches.removeAll()
        persistence.write(searches)
        changes.done("clear_recent_searches", "the recent searches (\(count))")
    }
}

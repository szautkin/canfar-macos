// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O2 (GateOracleTests, NewFilesOracleTests): read docs/oracles.md before changing it.

import Foundation
import Observation
import os.log
import VerbinalKit

// `@MainActor` so the @Sendable MCP applier structs holding this
// store no longer trip strict-concurrency warnings, and the SwiftUI
// bindings reading `queries` get the actor isolation they expect.
@Observable
@MainActor
final class SavedQueryStore {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "SavedQueries")
    private let persistence: DiskPersistence<[SavedQuery]>
    private(set) var queries: [SavedQuery] = []

    /// v2: one row per query, text as typed. Files written before it can
    /// hold several rows for one query (every update added a row) and
    /// `&amp;` where the person typed `&`.
    private static let schemaVersion = 2

    /// Where each change to the saved queries is recorded (plan 23 C).
    private let changes: ChangeLog

    init(fileName: String = "saved_queries.json", changes: ChangeLog = .shared) {
        self.changes = changes
        self.persistence = DiskPersistence(
            subdirectory: "Verbinal",
            fileName: fileName,
            logger: Self.logger,
            schemaVersion: Self.schemaVersion
        )
        self.queries = persistence.read(migrating: Self.migrate) ?? []
    }

    /// Saves a new query, or replaces the one with its id; either way it is
    /// the newest. Each is kept until the person deletes it: kept to twenty,
    /// the next save — an assistant's too, which applies at once — dropped
    /// the oldest (plan 95 O2 G2, P8).
    func save(_ query: SavedQuery) {
        var updated = query
        updated.savedAt = Date()
        updated.changedAt = updated.savedAt
        let isNew = !queries.contains { $0.id == query.id }
        changes.done(isNew ? "save_query" : "update_saved_query", "the query \"\(query.name)\"")
        queries.removeAll { $0.id == query.id }
        queries.insert(updated, at: 0)
        persistence.write(queries)
    }

    func remove(_ query: SavedQuery) {
        guard queries.contains(where: { $0.id == query.id }) else { return }
        queries.removeAll { $0.id == query.id }
        persistence.write(queries)
        changes.done("delete_saved_query", "the saved query \"\(query.name)\"")
    }

    func rename(_ query: SavedQuery, to newName: String) {
        if let idx = queries.firstIndex(where: { $0.id == query.id }) {
            queries[idx].name = newName
            queries[idx].changedAt = Date()
            persistence.write(queries)
            changes.done("rename_saved_query", "the saved query \"\(query.name)\" to \"\(newName)\"")
        }
    }

    func clear() {
        let count = queries.count
        queries.removeAll()
        persistence.write(queries)
        changes.done("clear_saved_queries", "every saved query (\(count))")
    }

    // MARK: - From another device (plan 36 3.5)

    /// Keeps `query` as another device has it, its dates too, in its place
    /// among the newest.
    func keep(_ query: SavedQuery) {
        let isNew = !queries.contains { $0.id == query.id }
        queries.removeAll { $0.id == query.id }
        queries.append(query)
        queries.sort { $0.savedAt > $1.savedAt }
        persistence.write(queries)
        changes.done(isNew ? "save_query" : "update_saved_query", "the query \"\(query.name)\"")
    }

    func remove(id: UUID) {
        if let query = queries.first(where: { $0.id == id }) { remove(query) }
    }

    /// Brings a v1 file to v2: the newest row of each query, its `&amp;`
    /// unescaped once.
    private nonisolated static func migrate(_ rows: [SavedQuery], from version: Int) -> [SavedQuery] {
        // A later version's rows are not unescaped a second time.
        guard version < 2 else { return rows }
        var seen = Set<UUID>()
        let newest = rows.sorted { $0.savedAt > $1.savedAt }.filter { seen.insert($0.id).inserted }
        return newest.map { row in
            var row = row
            row.name = unescaped(row.name)
            row.description = unescaped(row.description)
            row.tags = row.tags.map(unescaped)
            row.agentAttribution = row.agentAttribution.map {
                AgentAttribution(proposalID: $0.proposalID, originFingerprint: $0.originFingerprint,
                                 originLabel: $0.originLabel, appliedAt: $0.appliedAt, summary: unescaped($0.summary))
            }
            return row
        }
    }

    private nonisolated static func unescaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
    }
}

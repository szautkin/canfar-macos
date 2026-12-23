// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Delete Project… (plan 67 phase 2b, D2): the project's own things — its
/// file and its runs, wherever it is kept — and never the files it refers
/// to. Never offline: storage is asked, and nothing waits to be deleted.
extension SpecProjectStore {
    /// What deleting a project removes, said before it is.
    struct Deletion: Equatable, Sendable, Identifiable {
        let entry: Entry
        let title: String
        /// The runs it keeps, with their results: they go with it.
        let runs: Int
        /// The files it refers to: they stay, with their marks.
        let references: Int
        /// Where it goes from: its own place, and this Mac's copy of a project in storage.
        let places: [Entry]
        var id: String { entry.id }
    }

    /// What deleting `entry` would remove. Storage is asked: a project kept
    /// there is never deleted, nor said to be deletable, without it.
    func deletion(of entry: Entry) async throws -> Deletion {
        guard let data = try await place(entry.place).read(entry.name) else {
            throw Problem(.notFound, String(localized: "No project “\(entry.name)” there"), retry: false)
        }
        // The open one as the viewer has it; any other as its file says.
        let project: SpecProject
        if let open, open.entry == entry { project = open.project } else { project = try SpecProjectFile(data: data).project }
        var places = [entry]
        if entry.place == .storage {
            let kept = Self.keptName(entry.name)
            for copy in entries where copy.place == .mac && Self.keptName(copy.name).caseInsensitiveCompare(kept) == .orderedSame {
                if await isCopy(copy.name, of: project) { places.append(copy) }
            }
        }
        return Deletion(entry: entry, title: project.title, runs: project.runs.count, references: project.sources.count, places: places)
    }

    /// Deletes `entry` — from storage first, then this Mac's copy — once it
    /// is closed. Each removal is a change, recorded as one.
    /// `planned`: what `deletion(of:)` has just answered for it.
    func delete(_ entry: Entry, planned: Deletion? = nil) async throws {
        guard open?.entry != entry else {
            throw Problem(.refused, String(localized: "Close the project before it is deleted"), retry: false)
        }
        let deletion: Deletion
        if let planned, planned.entry == entry { deletion = planned } else { deletion = try await self.deletion(of: entry) }
        // A save on its way lands first: after the removal it would make the folder again.
        await settleSaves()
        do {
            for gone in deletion.places {
                let place = try place(gone.place)
                let what = gone.place == .storage
                    ? "the project “\(deletion.title)” and its runs, in your CANFAR storage at \(StorageProjectPlace.folder)/\(gone.name)"
                    : "the project “\(deletion.title)” and its runs, on this Mac"
                try await changes.run("delete_project", what) { try await place.remove(gone.name) }
                forget(gone)
            }
        } catch {
            // What did go is not listed still.
            await refresh()
            throw error
        }
        await refresh()
    }
}

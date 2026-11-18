// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import Foundation
import VerbinalKit

/// Delete… on a file of the project (plan 67 D2): its own action, never
/// Remove from Project's. Asked first, naming the other projects that refer
/// to it; then deleted by its owner, by the owner's rules — Research,
/// Storage, or, for a file only this Mac has, the Trash.
extension SpecProjectSession {
    /// Who deletes a file: the screen that keeps it.
    enum FileOwner: Equatable, Sendable {
        /// A Research record's file, by the record's key.
        case research(recordKey: String)
        /// One from the person's storage, by its path from home.
        case storage(path: String)
        /// This Mac's alone.
        case mac(URL)
    }

    /// What a file's Delete… says before anything is done.
    struct FileDeletion: Identifiable, Equatable {
        let sourceID: UUID
        let name: String
        let owner: FileOwner
        /// The other projects that refer to it, by title: they keep its entry.
        let otherProjects: [String]
        var id: UUID { sourceID }
    }

    /// The source `id`'s file and its identity.
    private func file(of id: UUID) -> (url: URL, identity: String)? {
        if let source = workspace.sources.first(where: { $0.id == id }) { return (source.url, source.identity) }
        if let image = workspace.images.first(where: { $0.id == id }) { return (image.url, image.identity) }
        if let table = workspace.photometry.first(where: { $0.id == id }) { return (table.url, table.identity) }
        return nil
    }

    /// Who deletes the source `id`'s file, by its identity (`FileOrigins`).
    func owner(of id: UUID) -> FileOwner? {
        guard let (url, identity) = file(of: id) else { return nil }
        if identity.hasPrefix("caom:"), let slash = identity.lastIndex(of: "/") {
            return .research(recordKey: String(identity[identity.index(identity.startIndex, offsetBy: 5)..<slash]))
        }
        if identity.hasPrefix("vos:") { return .storage(path: String(identity.dropFirst(4))) }
        return .mac(url)
    }

    /// Asks the person before the source `id`'s file is deleted: who
    /// deletes it, and which other projects refer to it.
    func askToDeleteFile(_ id: UUID) async {
        guard let owner = owner(of: id), let (url, identity) = file(of: id) else { return }
        let open = projects.open?.entry
        let others = await projects.entries(holding: [identity]).filter { $0 != open }.map { projects.title(of: $0) }
        fileDeletionAsked = FileDeletion(sourceID: id, name: url.lastPathComponent, owner: owner, otherProjects: others)
    }

    /// A file only this Mac has, sent to the Trash on the person's word —
    /// and out of this project. Research's and Storage's are theirs to delete.
    func trash(_ deletion: FileDeletion) async throws {
        guard case .mac(let url) = deletion.owner else { return }
        try await trashFile(url)
        if projects.open != nil { removeFromProject(deletion.sourceID) } else { workspace.close(deletion.sourceID) }
    }

    /// The Finder's Trash: put back from there, as any file.
    static func moveToTrash(_ url: URL) async throws {
        try await NSWorkspace.shared.recycle([url])
    }
}

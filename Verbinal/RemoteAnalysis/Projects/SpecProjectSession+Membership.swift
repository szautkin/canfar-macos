// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// The project's own list (plan 67 4b, D2): what goes in only when the
/// person or an assistant's call says so; a source taken out of the project
/// — the reference, never its file — and put back as it was; a member this
/// Mac could not find, found again.
extension SpecProjectSession {
    /// What Remove from Project took: the project's entry and where its
    /// file is, for Undo.
    struct Removed: Equatable, Sendable {
        let entry: SpecProject.Source
        let url: URL
        /// Its id in Remote Analysis, the tools' `id`: put back, it has it again.
        var shownID: UUID? = nil
        /// The project it was taken out of, by its id: put back into no other.
        let projectID: String
    }

    /// A file another screen would add to the open project, waiting for
    /// the person's word (4b decision 3).
    struct PendingAdd: Identifiable {
        let id = UUID()
        /// The file's name, as the question says it.
        let name: String
        let add: @MainActor () async -> Void
    }

    /// What an assistant changed in the open project's list, said in the
    /// bar until the person has seen it — with the way back.
    struct AssistantNote: Equatable {
        enum What: Equatable {
            /// Added: Remove from Project takes it out.
            case added(UUID)
            /// Taken out: Put It Back.
            case removed(Removed)
        }
        let what: What
        /// The file's name, as the bar says it.
        let name: String
    }

    /// Whether the main layout shows: something open, or a project — even
    /// an empty one, to add to (plan 67 4b). The start screen is for no
    /// project and nothing open.
    var showsLayout: Bool { !workspace.isEmpty || projects.open != nil }

    /// Asks the person before `add` puts `name` into the open project.
    func askToAdd(_ name: String, add: @escaping @MainActor () async -> Void) {
        pendingAdd = PendingAdd(name: name, add: add)
    }

    /// The person said Add to the question asked now.
    func confirmAdd() async {
        guard let pending = pendingAdd else { return }
        await confirm(pending)
    }

    /// The person said Add to `pending`, the question they saw — answered
    /// even when its dialog, closing, let it go first.
    func confirm(_ pending: PendingAdd) async {
        if pendingAdd?.id == pending.id { pendingAdd = nil }
        await pending.add()
    }

    /// The person said Cancel: nothing goes in.
    func cancelAdd() { pendingAdd = nil }

    /// Takes `id` out of the open project: no longer shown, its file where
    /// it is. Nil with no project open, or no such source.
    @discardableResult
    func removeFromProject(_ id: UUID) -> Removed? {
        guard let open = projects.open else { return nil }
        let url = workspace.openFiles.first { $0.id == id }?.url
        guard let url, let entry = projectSnapshot(of: open.project).sources.first(where: { $0.id == projectSourceIDs[id] })
        else { return nil }
        workspace.close(id)
        projectSourceIDs[id] = nil
        if assistantNote?.what == .added(id) { assistantNote = nil }
        projectMayHaveChanged()
        return Removed(entry: entry, url: url, shownID: id, projectID: open.project.id)
    }

    /// Takes a member this Mac could not find out of the open project.
    func removeMissing(_ entry: SpecProject.Source) {
        projectMissing.removeAll { $0.id == entry.id }
        projectMayHaveChanged()
    }

    /// Puts a member this Mac could not find back in the list of the project
    /// `projectID`, as it was: Undo of `removeMissing`.
    func restoreMissing(_ entry: SpecProject.Source, of projectID: String) {
        guard projects.open?.project.id == projectID, !projectMissing.contains(where: { $0.id == entry.id }) else { return }
        projectMissing.append(entry)
        projectMayHaveChanged()
    }

    /// Puts back what Remove from Project took: the same entry — its id, the
    /// spectrum chosen, what was said of it and by whom — shown again.
    func restore(_ removed: Removed) async {
        guard projects.open?.project.id == removed.projectID else { return }
        guard let opened = await openForProject(removed.url, id: removed.shownID ?? UUID()) else { return }
        show(removed.entry, as: opened)
        workspace.selectedID = opened.id
        projectMayHaveChanged()
    }

    /// Opens `url` for the member `missing` this Mac could not find: the
    /// same entry, shown as it was kept. False when `url` holds nothing
    /// Spec Viewer reads; it stays missing.
    @discardableResult
    func locate(_ missing: SpecProject.Source, at url: URL) async -> Bool {
        guard projects.open != nil, projectMissing.contains(where: { $0.id == missing.id }),
              let opened = await openForProject(url) else { return false }
        show(missing, as: opened)
        projectMissing.removeAll { $0.id == missing.id }
        workspace.selectedID = opened.id
        projectMayHaveChanged()
        return true
    }

    /// `url` opened for the project open now; nil, and nothing left open, when
    /// another project took its place while the file was read.
    private func openForProject(_ url: URL, id: UUID = UUID()) async -> SpecItem? {
        let project = projects.open?.project.id, generation = openGeneration
        let wasOpen = workspace.isOpen(url)
        let opened = await workspace.openItem(url, id: id)
        guard generation == openGeneration, projects.open?.project.id == project else {
            if !wasOpen, opened?.id == id { workspace.close(id) }
            return nil
        }
        return opened
    }

    /// `opened` is the project's `entry`: its id, the spectrum chosen and
    /// what was said of it, by whom — a fact kept before its author was is
    /// the person's (plan 59 M4; 2026-11-12).
    func show(_ entry: SpecProject.Source, as opened: SpecItem) {
        projectSourceIDs[opened.id] = entry.id
        if case .spectrum(let spectrum) = opened, spectrum.choices.contains(where: { $0.id == entry.choice }) {
            workspace.choose(entry.choice, of: spectrum.id)
        }
        if let facts = entry.facts {
            workspace.setFacts(facts, of: opened.id, authors: SourceFacts.authors(entry.authors, from: facts, to: facts, by: .person))
        }
    }
}

extension SpecViewerModel {
    /// Every file open, of any kind, in the list's order: its spectra, then its images and photometry.
    var openFiles: [(id: SpecSource.ID, url: URL, identity: String)] {
        sources.map { (id: $0.id, url: $0.url, identity: $0.identity) }
            + images.map { (id: $0.id, url: $0.url, identity: $0.identity) }
            + photometry.map { (id: $0.id, url: $0.url, identity: $0.identity) }
    }
}

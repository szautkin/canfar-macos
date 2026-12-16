// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import Foundation
import Observation
import VerbinalKit

/// A project at work (plan 67, plan 69): the projects and the one open, and
/// the workspace it opens into and saves from. The project watches the
/// workspace through its one `changed` hook; the workspace knows no project.
@Observable
@MainActor
final class SpecProjectSession {
    /// The projects, and the one open (plan 55 tier 1.3).
    let projects: SpecProjectStore
    /// The spectra the open project's sources are opened into, and saved from.
    let workspace: SpecViewerModel
    /// The tile whose side pane shows the project: an empty project shows itself there.
    @ObservationIgnored weak var tile: RemoteAnalysisModel?
    /// Sources of the open project this Mac could not open: kept in it.
    var projectMissing: [SpecProject.Source] = []
    /// Sources of the project opening whose files are not read yet: listed
    /// at once, each where it will be, until it is read (the person,
    /// 2026-11-28: the list filled in slowly, one by one).
    var projectOpening: [SpecProject.Source] = []
    /// A file another screen would add to the open project: the person is
    /// asked first (plan 67 4b decision 3).
    var pendingAdd: PendingAdd?
    /// What Delete Project… would remove, while the person is asked (plan 67 D2).
    var deletionAsked: SpecProjectStore.Deletion?
    /// A file's Delete…, while the person is asked: who deletes it, and the other projects that refer to it.
    var fileDeletionAsked: FileDeletion?
    /// Sends a file to the Trash: the Finder's, or a test's own.
    @ObservationIgnored var trashFile: @MainActor (URL) async throws -> Void = { try await SpecProjectSession.moveToTrash($0) }
    /// The last source an assistant added to the open project or took out
    /// of it: the bar says so, with the way back.
    var assistantNote: AssistantNote?
    /// Each source's id in the open project.
    @ObservationIgnored var projectSourceIDs: [SpecSource.ID: String] = [:]
    /// The save waiting for the edits to settle; a project being opened is not saved.
    @ObservationIgnored var projectSave: Task<Void, Never>?
    /// That save's write, once it has begun: never cut off, and waited for by
    /// whatever saves next (plan 95 O3, P4).
    @ObservationIgnored var projectWrite: Task<Void, Never>?
    /// Notes typed in the Project tab, saved as the person stops typing, and
    /// the project they were typed in.
    @ObservationIgnored var notesSave: Task<Void, Never>?
    @ObservationIgnored var typedNotes: (notes: String, entry: SpecProjectStore.Entry)?
    @ObservationIgnored var loadingProject = false
    /// How long edits settle before the open project is saved: a test's own,
    /// shorter, so its histories need not wait (plan 95 O3).
    @ObservationIgnored var saveDelay: Duration = SpecProjectSession.projectSaveDelay
    /// Called when the open project changes (opened, created or closed),
    /// so the Analysis Inspector drops the previous project's result and form.
    @ObservationIgnored var onProjectChanged: (@MainActor () -> Void)?

    init(projects: SpecProjectStore, workspace: SpecViewerModel) {
        self.projects = projects
        self.workspace = workspace
        workspace.changed = { [weak self] in self?.projectMayHaveChanged() }
    }
}

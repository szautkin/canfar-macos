// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Remote Analysis, the tile (plan 69): its own workspace — the spectra a
/// project opens — the project at work over it, and what its screen shows.
/// Spec Viewer's workspace is another: a file looked at there is in no
/// project until the person adds it.
@Observable
@MainActor
final class RemoteAnalysisModel {
    /// The open project, and the workspace it opens into.
    let session: SpecProjectSession
    /// The spectra open here: the project's.
    var workspace: SpecViewerModel { session.workspace }
    /// What the side pane shows: the source and its marks, the analyses (plan
    /// 55 2.6), or the project open — its title, notes and place (plan 67 4b).
    enum DetailPane: String, CaseIterable, Sendable { case spectrum, analyses, project }
    var detailPane = DetailPane.spectrum
    /// New Project… is showing — the person's menu, or an assistant's `open_ui`.
    var newProjectPresented = false
    /// Get Ready for Analyses is showing — from the CANFAR chip or Settings (plan 55 2.4).
    var getReadyPresented = false

    /// How its tools' refusals name it (plan 69).
    static let names = SpecViewerModel.Names(screen: "Remote Analysis", viewTool: "get_analysis_view",
                                             markTool: "annotate_analysis_spectrum")

    /// `workspace` nil: one of its own; `projects` nil: the person's own, kept where they say.
    init(workspace: SpecViewerModel? = nil, projects: SpecProjectStore? = nil) {
        session = SpecProjectSession(projects: projects ?? SpecProjectStore(), workspace: workspace ?? SpecViewerModel(names: Self.names))
        session.tile = self
    }
}

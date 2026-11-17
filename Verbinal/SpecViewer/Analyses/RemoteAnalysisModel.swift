// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Remote Analysis's own state (plan 69): what leaves Spec Viewer's model
/// for the tile the analyses and the projects belong to. Shown inside Spec
/// Viewer's screen until the tile is made (phase 5).
@Observable
@MainActor
final class RemoteAnalysisModel {
    /// The open project, and the workspace it opens into: Spec Viewer's
    /// until the tile has its own (phase 5).
    let session: SpecProjectSession
    /// What the side pane shows: the source and its marks, the analyses (plan
    /// 55 2.6), or the project open — its title, notes and place (plan 67 4b).
    enum DetailPane: String, CaseIterable, Sendable { case spectrum, analyses, project }
    var detailPane = DetailPane.spectrum
    /// New Project… is showing — the person's menu, or an assistant's `open_ui`.
    var newProjectPresented = false
    /// Get Ready for Analyses is showing — from the CANFAR chip or Settings (plan 55 2.4).
    var getReadyPresented = false

    /// `projects` nil: the person's own, kept where they say.
    init(workspace: SpecViewerModel, projects: SpecProjectStore? = nil) {
        session = SpecProjectSession(projects: projects ?? SpecProjectStore(), workspace: workspace)
        session.tile = self
    }
}

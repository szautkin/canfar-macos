// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A screen that shows a workspace, as its tools steer it (plan 69 D3):
/// Spec Viewer, or Remote Analysis — whose side pane and Analyses part its
/// tools steer too. Each view tool is a twin over the one implementation
/// that takes a screen.
@MainActor
struct WorkspaceScreen {
    let workspace: SpecViewerModel
    let mode: AppMode
    /// Remote Analysis: the panes its tools steer; nil for Spec Viewer.
    let tile: RemoteAnalysisModel?

    /// Its name, as answers say it: "Spec Viewer", "Remote Analysis".
    var name: String { mode.title }
}

extension AppState {
    /// Spec Viewer, as its tools steer it.
    var specScreen: WorkspaceScreen { WorkspaceScreen(workspace: specViewer, mode: .specViewer, tile: nil) }
    /// Remote Analysis, as its tools steer it: its workspace and its panes.
    var analysisScreen: WorkspaceScreen {
        WorkspaceScreen(workspace: remoteAnalysis.workspace, mode: .remoteAnalysis, tile: remoteAnalysis)
    }
}

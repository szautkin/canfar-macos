// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A screen that shows a workspace, as its tools steer it (plan 69 D3):
/// Spec Viewer, or Remote Analysis. Each view tool is a twin over the one
/// implementation that takes a screen; what a screen has beyond the
/// workspace — Remote Analysis's side pane — its own twins steer and say.
@MainActor
struct WorkspaceScreen {
    let workspace: SpecViewerModel
    let mode: AppMode

    /// Its name, as answers say it: "Spec Viewer", "Remote Analysis".
    var name: String { mode.title }
}

/// What a screen steers beyond its workspace (plan 69 D3), its own twin's to
/// check before anything changes: applied with the rest, put back with it.
@MainActor
struct ScreenChange {
    var apply: [@MainActor () -> Void] = []
    var putBack: @MainActor () -> Void = {}
}

extension AppState {
    /// Spec Viewer, as its tools steer it.
    var specScreen: WorkspaceScreen { WorkspaceScreen(workspace: specViewer, mode: .specViewer) }
}

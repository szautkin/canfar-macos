// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

extension AppState {
    /// The screens that show a spectrum workspace, as their tools steer them
    /// (plan 69): Spec Viewer and Remote Analysis, the one on show first —
    /// for what works on "the spectrum on screen", as the shared mark tools.
    var workspaceScreens: [WorkspaceScreen] {
        let all = [specScreen, analysisScreen]
        return all.filter { $0.mode == currentMode } + all.filter { $0.mode != currentMode }
    }
}

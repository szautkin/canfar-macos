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
    /// Get Ready for Analyses is showing — from the CANFAR chip or Settings (plan 55 2.4).
    var getReadyPresented = false
}

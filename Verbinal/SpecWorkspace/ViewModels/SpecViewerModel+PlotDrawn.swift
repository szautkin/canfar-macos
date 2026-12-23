// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Whether the plot chosen is drawn: what an assistant's change waits for
/// before it is answered, so a picture taken straight after shows it.
extension SpecViewerModel {
    /// Whether the plot on show is the one chosen, or there is none to make.
    /// Another source or unit is made afresh, preparing; another smoothing
    /// keeps the plot on show until the smoothed one is drawn.
    var plotIsCurrent: Bool {
        switch plotState {
        case .preparing: false
        case .none, .unavailable: true
        case .ready(let plot): plot.smoothing == display.smoothing
        }
    }

    /// Waits, at most `limit`, for the plot chosen to be drawn.
    func plotDrawn(within limit: Duration = .seconds(3)) async {
        let end = ContinuousClock.now + limit
        while !plotIsCurrent, !Task.isCancelled, ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(20)) }
    }
}

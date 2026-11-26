// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

#if os(macOS)
/// The main window's least size: half a laptop's screen, for every screen
/// (the person, QA 83; plan 85 D5) — half a 13-inch MacBook Air's 1470
/// points, less the gaps of macOS's tiling. Home went to 460 and the rest
/// stopped at 900, widening the window on leaving Home; one least width
/// now, and every screen laid out at it (`HalfScreenLayoutTests`). Home
/// shows three tiles a line there.
enum MainWindowSize {
    static let minWidth: CGFloat = 720
    static let minHeight: CGFloat = 600

    /// The least width on `mode`: the same on every screen.
    static func minWidth(_ mode: AppMode) -> CGFloat { minWidth }
}

extension View {
    /// The main window's least size, the same on every screen.
    func mainWindowMinimum(_ appState: AppState) -> some View {
        frame(minWidth: MainWindowSize.minWidth(appState.currentMode), minHeight: MainWindowSize.minHeight)
    }
}
#endif

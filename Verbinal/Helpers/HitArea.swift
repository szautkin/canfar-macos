// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

extension View {
    /// At least `side` × `side` points to hit, whatever is drawn (plan 59
    /// 3.4, U12): the plot's "?" was 11 × 11, the marks' ‹ › 6 × 10, the
    /// header's Go back 6 × 11. Put on a borderless button's label: such a
    /// button is only as large as what it draws.
    func hitArea(_ side: CGFloat = 20) -> some View {
        frame(minWidth: side, minHeight: side).contentShape(Rectangle())
    }

    /// A menu shown as an icon, at least 20 points to hit: bordered, at the
    /// regular size. Borderless, a pull-down is 21 × 15 whatever its label,
    /// size or frame — five ways measured (plan 59 3.4, 2026-11-12) — and
    /// small, a bordered one is under 20 too.
    func iconMenu() -> some View {
        menuStyle(.button)
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .menuIndicator(.hidden)
            .fixedSize()
    }
}

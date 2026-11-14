// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// A menu's item that is chosen or not, ticked ✓ as the system ticks one —
/// for the person, VoiceOver and an assistant reading the menu alike. A
/// checkmark drawn as the item's image is not shown in a Mac menu: Spec
/// Viewer's unit, Smooth and Lines menus ticked nothing (seen 2026-11-14,
/// macOS 27). Choosing it again does what choosing it does.
struct MenuChoice: View {
    let title: String
    let on: Bool
    let action: () -> Void

    init(_ title: String, on: Bool, action: @escaping () -> Void) {
        self.title = title
        self.on = on
        self.action = action
    }

    var body: some View {
        Toggle(isOn: Binding(get: { on }, set: { _ in action() })) { Text(title) }
    }
}

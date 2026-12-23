// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// The star beside a launch form's choice: saves it as the Portal default, or clears it.
/// Its name and value are spoken, as an icon alone says nothing to VoiceOver.
struct DefaultStarButton: View {
    let isOn: Bool
    let tipOn: LocalizedStringKey
    let tipOff: LocalizedStringKey
    var name: LocalizedStringKey = "Save as default"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "star.fill" : "star")
                .foregroundStyle(isOn ? Color.yellow : Color.secondary)
                .font(.caption)
        }
        .buttonStyle(.borderless)
        .help(isOn ? tipOn : tipOff)
        .accessibilityLabel(Text(name))
        .accessibilityValue(isOn ? Text("On") : Text("Off"))
    }
}

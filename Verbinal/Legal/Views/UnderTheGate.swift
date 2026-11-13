// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// Under the Terms gate the app is out of reach, not only out of sight: the
/// opaque backdrop stopped the pointer, but VoiceOver and keyboard focus still
/// reached every control beneath (seen in LegalAgreementGateTests; iOS's gate
/// traps them with `.isModal`). Applied only while the gate is up — even
/// `accessibilityHidden(false)` changes how SwiftUI exposes what is inside (an
/// unnamed button surfaced on Search) — so the screens beneath are made anew
/// once, when the person accepts.
struct UnderTheGate: ViewModifier {
    let gated: Bool

    func body(content: Content) -> some View {
        if gated {
            content.accessibilityHidden(true).disabled(true)
        } else {
            content
        }
    }
}

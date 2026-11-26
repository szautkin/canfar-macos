// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

extension AppState {
    /// Go ▸ Image Discovery… and What Verbinal Can Do: the sheet hangs on
    /// Portal, so Portal first; signed out, once signed in. Setting the flag
    /// alone showed nothing anywhere else, and the sheet came up on the next
    /// visit to Portal (QA 83, 83-H-5).
    func openImageDiscovery() {
        guard isAuthenticated else {
            navigateOrPromptLogin(.portal)
            discoveryAfterLogin = true
            return
        }
        navigateTo(.portal)
        showImageDiscoverySheet = true
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What the tools of several areas ask before they act on the person's screen.
extension AppState {
    /// An agent's screen that needs the person signed in to CANFAR.
    func requireSignInFor(_ screen: String) throws {
        guard isAuthenticated, !username.isEmpty else {
            throw ToolFailureReason.notOpen("\(screen) needs the person signed in to CANFAR")
        }
    }

    /// A live change an agent made, on the activity feed.
    func noteLive(_ kind: String, _ summary: String) {
        agentsService.activityStore.append(.live(kind: kind, summary: summary, origin: .external(clientID: kind)))
    }
}

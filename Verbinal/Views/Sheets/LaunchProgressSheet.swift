// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct LaunchProgressSheet: View {
    @Bindable var model: SessionLaunchModel
    var onDone: () -> Void

    private var step: ActionProgressSheet.Step {
        if model.isLaunching { return .working(model.launchStatus) }
        if model.launchSuccess { return .succeeded(String(localized: "Session Launched"), model.launchStatus) }
        if let problem = model.launchPhase.problem { return .failed(String(localized: "Launch Failed"), problem.message) }
        return .waiting
    }

    var body: some View {
        ActionProgressSheet(step: step, onDone: onDone)
        // A launch that went through closes by itself, so the session's
        // card shows without a click (handout 31).
        .task(id: model.launchSuccess) {
            guard model.launchSuccess else { return }
            // Cancelled when the sheet was already closed: not to be closed twice.
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            if model.launchSuccess { onDone() }
        }
    }
}

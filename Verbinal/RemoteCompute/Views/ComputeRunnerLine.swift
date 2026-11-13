// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// The image the compute session runs and whether Verbinal's runner
/// answers on it, in one line (plan 62): where the image is chosen and
/// where analyses are got ready. A session with no runner is said in orange.
struct ComputeRunnerLine: View {
    let runner: ComputeRunner
    let said: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(said)
                .foregroundStyle(runner == .silent ? Color.primary : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
        .pointableArea("compute.runner", label: said)
    }

    private var symbol: String {
        switch runner {
        case .answering: "checkmark.circle.fill"
        case .silent: "exclamationmark.triangle.fill"
        case .starting, .unknown: "hourglass"
        }
    }

    private var tint: Color {
        switch runner {
        case .answering: .green
        case .silent: .orange
        case .starting, .unknown: .secondary
        }
    }
}

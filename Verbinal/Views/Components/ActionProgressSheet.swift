// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// The small window for one action: under way, done, or why not.
struct ActionProgressSheet: View {
    enum Step: Equatable {
        /// Under way, with what is happening. No Done button.
        case working(String)
        /// Nothing to report yet; Done still gets the person out.
        case waiting
        case succeeded(String, String)
        case failed(String, String)
    }

    let step: Step
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            switch step {
            case .working(let status):
                ProgressView()
                    .controlSize(.large)
                Text(status)
                    .font(.body)
            case .waiting:
                ProgressView()
                    .controlSize(.large)
            case .succeeded(let title, let message):
                outcome("checkmark.circle.fill", .green, title, message)
            case .failed(let title, let message):
                outcome("xmark.circle.fill", .red, title, message)
            }

            if !isWorking {
                Button("Done") { onDone() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(32)
        .sheetFrame(width: 380)
        // Escape always dismisses, so that a hung request cannot trap the
        // person in a buttonless sheet; the action itself carries on.
        .onEscape { onDone() }
    }

    private var isWorking: Bool {
        if case .working = step { true } else { false }
    }

    @ViewBuilder
    private func outcome(_ symbol: String, _ color: Color, _ title: String, _ message: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 48))
            .foregroundStyle(color)
        Text(title)
            .font(.headline)
        Text(message)
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .lineLimit(6)
    }
}

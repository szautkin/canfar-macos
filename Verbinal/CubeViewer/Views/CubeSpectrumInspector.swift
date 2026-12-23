// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// The probed pixel's spectrum: under the view when the Spectrum button or
/// `show_cube_spectrum` shows it, else over the slice that was clicked.
struct CubeSpectrumInspector: View {
    @Environment(AppState.self) private var appState
    let model: CubeViewerModel
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                if let point = model.probePoint {
                    Text("Spectrum @ (\(point.x), \(point.y))").font(.caption.bold())
                } else {
                    Text("Spectrum probe").font(.caption.bold())
                }
                Spacer()
                Button("Send to Spec Viewer") {
                    Task { if let why = await appState.sendCubeSpectrumToSpecViewer() { model.toast = why } }
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .disabled(model.probeSpectrum == nil)
                .help(Text("Measure this spectrum in Spec Viewer"))
                .pointable("cube.sendSpectrum")
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Close spectrum")
                .accessibilityLabel("Close spectrum")
            }
            if let spectrum = model.probeSpectrum, spectrum.contains(where: { $0.isFinite }) {
                CubeSpectrumView(spectrum: spectrum, channel: model.channel) { model.setChannel($0) }
                    .frame(height: 90)
            } else if let reason = model.probeUnavailableReason {
                Text(reason).font(.caption).foregroundStyle(.secondary).frame(height: 90)
            } else if model.probeSpectrum != nil {
                Text("NO SIGNAL").font(.caption.monospaced()).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity).frame(height: 90)
            } else {
                Text("Click a spatial pixel in Slice mode to inspect its spectrum.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

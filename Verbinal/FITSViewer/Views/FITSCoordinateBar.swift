// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct FITSCoordinateBar: View {
    var model: FITSViewerModel
    @State private var zoomText: String = ""
    @FocusState private var zoomFieldFocused: Bool

    /// As the crosshair is drawn: a linked one is told apart.
    private var crosshairColor: Color { model.isLinkedCrosshair ? .cyan : .red }

    private func showZoom() {
        zoomText = String(format: "%.0f%%", model.viewport.zoom * 100)
    }

    var body: some View {
        HStack(spacing: 16) {
            if model.wcs != nil {
                HStack(spacing: 4) {
                    Text("RA:")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    Text(model.cursorRA.isEmpty ? "-" : model.cursorRA)
                        .font(.system(.caption2, design: .monospaced))
                }

                HStack(spacing: 4) {
                    Text("Dec:")
                        .font(.caption2.bold())
                        .foregroundStyle(.secondary)
                    Text(model.cursorDec.isEmpty ? "-" : model.cursorDec)
                        .font(.system(.caption2, design: .monospaced))
                }
            }

            HStack(spacing: 4) {
                Text("Value:")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                Text(model.cursorPixelValue.isEmpty ? "-" : model.cursorPixelValue)
                    .font(.system(.caption2, design: .monospaced))
            }

            // Crosshair info (if placed)
            if !model.crosshairRA.isEmpty {
                Divider().frame(height: 12)
                HStack(spacing: 4) {
                    Image(systemName: "scope")
                        .font(.caption2)
                        .foregroundStyle(crosshairColor)
                    Text("\(model.crosshairRA) \(model.crosshairDec)")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(crosshairColor.opacity(0.8))
                    if !model.crosshairValue.isEmpty {
                        Text("= \(model.crosshairValue)")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer()

            TextField("Zoom", text: $zoomText)
                .font(.system(.caption2, design: .monospaced))
                .frame(width: 50)
                .textFieldStyle(.roundedBorder)
                .focused($zoomFieldFocused)
                .onAppear { showZoom() }
                // Left without Enter: what was typed is not the zoom.
                .onChange(of: zoomFieldFocused) { _, focused in
                    if !focused { showZoom() }
                }
                .onChange(of: model.viewport.zoom) { _, _ in
                    if !zoomFieldFocused { showZoom() }
                }
                .onSubmit {
                    let cleaned = zoomText.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)
                    if let pct = Double(cleaned), pct > 0, pct.isFinite {
                        model.setZoom(pct / 100.0)
                    }
                    showZoom()
                    zoomFieldFocused = false
                }
                .help("Type zoom percentage and press Enter")

            if let hdu = model.selectedHDU {
                Text("\(String(hdu.header.naxis1)) \u{00d7} \(String(hdu.header.naxis2))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                if let wcs = model.wcs {
                    Text(String(format: "%.2f\"/px", wcs.pixelScaleArcsec))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }
}

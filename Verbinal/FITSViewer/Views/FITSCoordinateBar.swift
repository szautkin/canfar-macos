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

    /// On one line, or on two or three when the image is narrow: every word whole, never squeezed. In a
    /// 720-point window the crosshair's place ran down the bar one character a line (the person, 2026-12-27).
    ///
    /// Each readout keeps the width of the longest it says, so that the lines follow the window's width
    /// alone: the bar, and the image over it, stay where they are as the pointer moves and a crosshair is placed.
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                cursor
                Divider().frame(height: 12).opacity(model.crosshairRA.isEmpty ? 0 : 1)
                crosshair
                Spacer(minLength: 0)
                zoom
                size
            }
            VStack(spacing: 4) {
                HStack(spacing: 12) { cursor; Spacer(minLength: 0); zoom }
                HStack(spacing: 12) { crosshair; Spacer(minLength: 0); size }
            }
            VStack(alignment: .leading, spacing: 4) {
                cursor
                crosshair
                HStack(spacing: 12) { zoom; size; Spacer(minLength: 0) }
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }

    /// What is under the pointer.
    private var cursor: some View {
        HStack(spacing: 12) {
            if model.wcs != nil {
                readout("RA:", model.cursorRA, longest: "00h00m00.00s")
                readout("Dec:", model.cursorDec, longest: "+00°00'00.0\"")
            }
            readout("Value:", model.cursorPixelValue, longest: "-0.000e-00")
        }
    }

    private func readout(_ label: LocalizedStringKey, _ value: String, longest: String) -> some View {
        HStack(spacing: 4) {
            Text(label).font(.caption2.bold()).foregroundStyle(.secondary)
            Text(value.isEmpty ? "-" : value).roomFor(longest)
        }
        .font(.system(.caption2, design: .monospaced))
    }

    /// Where the crosshair is; its room, when none is placed.
    private var crosshair: some View {
        HStack(spacing: 4) {
            Image(systemName: "scope").foregroundStyle(crosshairColor)
            Text("\(model.crosshairRA) \(model.crosshairDec)").roomFor("00h00m00.00s +00°00'00.0\"")
                .foregroundStyle(crosshairColor.opacity(0.8))
            Text("= \(model.crosshairValue)").roomFor("= -0.000e-00")
                .foregroundStyle(.secondary)
                .opacity(model.crosshairValue.isEmpty ? 0 : 1)
        }
        .font(.system(.caption2, design: .monospaced))
        .opacity(model.crosshairRA.isEmpty ? 0 : 1)
        .accessibilityHidden(model.crosshairRA.isEmpty)
    }

    private var zoom: some View {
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
    }

    /// The image's pixels, and what one spans on the sky.
    @ViewBuilder private var size: some View {
        if let hdu = model.selectedHDU {
            HStack(spacing: 12) {
                Text("\(String(hdu.header.naxis1)) \u{00d7} \(String(hdu.header.naxis2))")
                if let wcs = model.wcs {
                    Text(String(format: "%.2f\"/px", wcs.pixelScaleArcsec))
                }
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
    }
}

private extension Text {
    /// As wide as `longest` in its font, whatever it says now.
    func roomFor(_ longest: String) -> some View {
        ZStack(alignment: .leading) {
            Text(verbatim: longest).hidden()
            self
        }
    }
}

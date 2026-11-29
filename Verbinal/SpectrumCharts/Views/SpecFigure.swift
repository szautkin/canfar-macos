// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import AppKit
#endif
import SwiftUI
import VerbinalKit

/// A spectrum as a publication figure (plan 55 tier 1.4): the plot as the
/// viewer draws it, over the stretch chosen, with its marks, on the plate
/// every viewer's figure has (`FigurePlate`) — whose legend says what of
/// the spectrum it is — in the figure style every viewer has, with Spec
/// Viewer's own choices of it (`FigureStyle.Keys.spec`).
struct SpecFigure: View {
    let data: SpecPlotData
    let display: SpecDisplay
    let marks: [Mark]
    /// The listed lines drawn over it (plan 55 tier 1.2).
    var listedLines: [SpecLineOverlay.Placed] = []
    /// Drawn over it, as the screen draws it: a result on show (plan 59 2.7).
    var overlay: SpecPlotOverlay?
    let title: String
    let lines: [String]
    let file: String
    let made: String
    let legend: [(String, String)]
    /// Where the spectrum came from, in one line (plan 56).
    let source: String?
    let style: FigureStyle

    /// The plot's size on the plate, in points; PNG 2× and 4× scale it.
    static let plotSize = CGSize(width: 720, height: 430)

    var body: some View {
        FigurePlate(title: title, lines: lines, file: file, made: made, legend: legend, source: source, ink: style.ink,
                    annotate: style.annotate, width: Self.plotSize.width) { plot }
            .environment(\.colorScheme, style.theme == .dark ? .dark : .light)
    }

    /// Drawn at the plate's size over the text scale, then scaled up: the
    /// axis labels grow with the text, and the plot keeps its place.
    @ViewBuilder
    private var plot: some View {
        let scale = max(0.5, style.scale)
        let size = CGSize(width: Self.plotSize.width / scale, height: Self.plotSize.height / scale)
        if let frame = SpecPlotFrame(data: data, display: display, size: size) {
            SpectrumPlotLayer(frame: frame, token: data.token, display: display, marks: marks, ownFluxUnit: data.ownFluxUnit,
                              lines: listedLines, overlay: overlay, look: .figure(style))
                .frame(width: size.width, height: size.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: Self.plotSize.width, height: Self.plotSize.height, alignment: .topLeading)
        }
    }
}

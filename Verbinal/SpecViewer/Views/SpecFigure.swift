// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import VerbinalKit

/// A spectrum as a publication figure (plan 55 tier 1.4): the plot as the
/// viewer draws it, over the stretch chosen, with its marks, on a plate
/// with a header and a legend — in the FITS viewer's figure style, with
/// Spec Viewer's own choices of it (`SpecExportView.keys`).
struct SpecFigure: View {
    let data: SpecPlotData
    let display: SpecDisplay
    let marks: [Mark]
    let title: String
    let subtitle: String
    let legend: String
    let style: FITSExportStyle

    /// The plot's size on the plate, in points; PNG 2× and 4× scale it.
    static let plotSize = CGSize(width: 720, height: 430)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if style.annotate {
                header.padding(.horizontal, 16).padding(.vertical, 12)
                Rectangle().fill(style.theme.line).frame(height: 1)
            }
            plot
            if style.annotate {
                Rectangle().fill(style.theme.line).frame(height: 1)
                Text(legend)
                    .font(style.font.font(size: 11 * style.scale))
                    .foregroundStyle(style.textColor.secondary(style.theme))
                    .padding(.horizontal, 16).padding(.vertical, 8)
            }
        }
        .frame(width: Self.plotSize.width)
        .background(style.transparent ? Color.clear : style.theme.background)
        .environment(\.colorScheme, style.theme == .dark ? .dark : .light)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(style.font.font(size: 17 * style.scale, weight: .semibold))
                .foregroundStyle(style.textColor.main(style.theme))
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(style.font.font(size: 11.5 * style.scale))
                    .foregroundStyle(style.textColor.secondary(style.theme))
            }
        }
    }

    /// Drawn at the plate's size over the text scale, then scaled up: the
    /// axis labels grow with the text, and the plot keeps its place.
    @ViewBuilder
    private var plot: some View {
        let scale = max(0.5, style.scale)
        let size = CGSize(width: Self.plotSize.width / scale, height: Self.plotSize.height / scale)
        if let frame = SpecPlotFrame(data: data, display: display, size: size) {
            SpectrumPlotLayer(frame: frame, token: data.token, display: display, marks: marks, ownFluxUnit: data.ownFluxUnit,
                              look: .figure(style))
                .frame(width: size.width, height: size.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: Self.plotSize.width, height: Self.plotSize.height, alignment: .topLeading)
        }
    }

    /// The figure of `range` (in the unit shown; nil: all) of what the
    /// viewer shows — or why there is none.
    @MainActor
    static func make(model: SpecViewerModel, range: ClosedRange<Double>?, marks: [Mark], style: FITSExportStyle)
        throws(SpecExportProblem) -> SpecFigure {
        guard let source = model.selected, let data = model.plot, data.sourceID == source.id else {
            throw SpecExportProblem(message: String(localized: "The plot is not ready yet"))
        }
        var display = model.display
        display.band = nil
        if range != model.display.xRange { display.yRange = nil }
        display.xRange = range
        let o = data.spectrum.observation
        let unit = data.spectrum.spectralUnit
        let f = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...7)).grouping(.never)
        let shown = range ?? data.fullRange
        let points = SpectrumTable.count(data.spectrum, over: range)
        var legend = ["\(shown.lowerBound.formatted(f))–\(shown.upperBound.formatted(f)) \(unit.label)",
                      String(localized: "flux in \(data.spectrum.fluxUnit.label)"),
                      String(localized: "\(points) points")]
        if let r = o.resolvingPower { legend.append("R = \(Int(r).formatted())") }
        if data.spectrum.medium != .unknown { legend.append(data.spectrum.medium.said) }
        let subtitle = [[o.telescope, o.instrument].compactMap { $0 }.joined(separator: " "), o.dateObs ?? "",
                        source.url.lastPathComponent].filter { !$0.isEmpty }.joined(separator: " · ")
        return SpecFigure(data: data, display: display, marks: style.marks ? marks : [], title: source.title,
                          subtitle: subtitle, legend: legend.joined(separator: " · "), style: style)
    }
}

extension FITSExportStyle.FontKind {
    /// The figure's type at `size`. Serif is STIX Two, the journals' face,
    /// where the Mac has it: the system serif has no superscript minus, and
    /// "erg s⁻¹" printed with gaps (2026-11-04).
    func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        if self == .serif, NSFont(name: "STIX Two Text", size: size) != nil {
            return .custom("STIX Two Text", fixedSize: size).weight(weight)
        }
        return .system(size: size, weight: weight, design: design)
    }
}

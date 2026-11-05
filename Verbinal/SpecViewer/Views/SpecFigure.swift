// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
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
                              lines: listedLines, look: .figure(style))
                .frame(width: size.width, height: size.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: Self.plotSize.width, height: Self.plotSize.height, alignment: .topLeading)
        }
    }

    /// The figure of `region` of what the viewer shows — or why there is none.
    @MainActor
    static func make(model: SpecViewerModel, region: SpecExportRegion, marks: [Mark], style: FigureStyle)
        throws(SpecExportProblem) -> SpecFigure {
        guard let source = model.selected, let data = model.plot, data.sourceID == source.id else {
            throw SpecExportProblem(message: String(localized: "The plot is not ready yet"))
        }
        let range = try SpecExport.range(region, model: model, marks: marks)
        var display = model.display
        display.band = nil
        if range != model.display.xRange { display.yRange = nil }
        display.xRange = range
        let spectrum = data.spectrum
        let o = spectrum.observation
        let f = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...7)).grouping(.never)
        let shown = range ?? data.fullRange
        var legend: [(String, String)] = [
            (String(localized: "Region"), SpecExport.said(region, marks: marks)),
            (String(localized: "Range"), "\(shown.lowerBound.formatted(f))–\(shown.upperBound.formatted(f)) \(spectrum.spectralUnit.label)"),
            (String(localized: "Flux"), spectrum.fluxUnit.label),
            (String(localized: "Points"), SpectrumTable.count(spectrum, over: range).formatted()),
        ]
        if let choice = source.choice, source.choices.count > 1 { legend.append((String(localized: "Spectrum"), choice.name)) }
        if let date = o.dateObs { legend.append((String(localized: "Observed"), date)) }
        if let r = o.resolvingPower { legend.append((String(localized: "Resolving power"), "R = \(Int(r).formatted())")) }
        legend.append((String(localized: "Wavelengths"), spectrum.medium.said))
        if let frame = o.frameCorrection {
            legend.append((String(localized: "Already corrected"), "\(frame.frame), \((frame.velocity / 1000).formatted(.number.precision(.fractionLength(3)))) km/s"))
        }
        let shownMarks = style.marks ? marks : []
        if !shownMarks.isEmpty { legend.append((String(localized: "Marks"), "\(shownMarks.count)")) }
        let overlay = model.lineOverlay(in: spectrum.spectralUnit)
        if !display.lineLists.isEmpty {
            let titles = SpectralLineLists.all.filter { display.lineLists.contains($0.id) }.map(\.localizedTitle)
            legend.append((String(localized: "Lines"), titles.joined(separator: ", ")))
            legend.append((String(localized: "Redshift"), "z = \(display.redshift.formatted(.number.precision(.fractionLength(0...6))))"))
        }
        let instrument = [o.telescope, o.instrument].compactMap { $0 }.joined(separator: " · ")
        return SpecFigure(data: data, display: display, marks: shownMarks, listedLines: overlay.lines, title: source.title,
                          lines: instrument.isEmpty ? [] : [instrument], file: source.url.lastPathComponent,
                          made: FigureAttribution.made(), legend: legend,
                          source: ObservationSource.of(source.url, program: o.program)?.line, style: style)
    }
}


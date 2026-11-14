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
    /// The result on show, over it, as the screen draws it (plan 59 2.7).
    var result: SpecResultOverlay?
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
                              lines: listedLines, result: result, look: .figure(style))
                .frame(width: size.width, height: size.height)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: Self.plotSize.width, height: Self.plotSize.height, alignment: .topLeading)
        }
    }

    /// The figure of `region` of what the viewer shows — or why there is none.
    /// An export leaves the band selected out: a selection is working state,
    /// not content. The viewer's own picture (`get_spec_image`) keeps it, as
    /// the screen draws it (`keepsBand`, plan 61 T3), and the result on show
    /// over it, named in the legend (plan 61 T2).
    @MainActor
    static func make(model: SpecViewerModel, region: SpecExportRegion, marks: [Mark], style: FigureStyle,
                     result: SpecResultOverlay? = nil, keepsBand: Bool = false)
        throws(SpecExportProblem) -> SpecFigure {
        guard let source = model.selected, let data = model.plot, data.sourceID == source.id else {
            throw SpecExportProblem(message: String(localized: "The plot is not ready yet"))
        }
        let range = try SpecExport.range(region, model: model, marks: marks)
        var display = model.display
        if !keepsBand { display.band = nil }
        if range != model.display.xRange { display.yRange = nil }
        display.xRange = range
        let spectrum = data.spectrum
        let o = spectrum.observation
        let f = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...7)).grouping(.never)
        let shown = range ?? data.fullRange
        var legend: [(String, String)] = [
            (String(localized: "Region"), SpecExport.said(region, marks: marks)),
            (String(localized: "Range"), "\(shown.lowerBound.formatted(f))–\(shown.upperBound.formatted(f)) \(spectrum.spectralUnit.label)"),
            (spectrum.fluxUnit.isTemperature ? SpecPlotFrame.fluxName(spectrum) : String(localized: "Flux"), spectrum.fluxUnit.label),
            (String(localized: "Points"), SpectrumTable.count(spectrum, over: range).formatted()),
        ]
        // An echelle's orders alternate in colour, as on screen: said, or a reader sees two spectra (plan 61 T1).
        let orders = data.segments.filter { $0.range.map { $0.overlaps(shown) } ?? false }.count
        if orders > 1 { legend.append((String(localized: "Orders"), String(localized: "\(orders), in alternating colours"))) }
        if let choice = source.choice, source.choices.count > 1 { legend.append((String(localized: "Spectrum"), choice.name)) }
        // Drawn smoothed: said, as it is not the data as read (plan 66 P3).
        if let smoothed = data.smoothing.said { legend.append((String(localized: "Smoothing"), smoothed)) }
        if let date = o.dateObs { legend.append((String(localized: "Observed"), date)) }
        if let r = o.resolvingPower { legend.append((String(localized: "Resolving power"), "R = \(Int(r).formatted())")) }
        legend.append((String(localized: "Wavelengths"), spectrum.medium.said))
        // A velocity axis says what it is from; a radio line, which it is (plan 64).
        if let reference = SpecAxisNames.reference(spectrum.spectralUnit) { legend.append((String(localized: "Velocity"), reference)) }
        if let line = o.line { legend.append((String(localized: "Line"), line)) }
        if let frame = o.frameCorrection {
            legend.append((String(localized: "Already corrected"), frame.said(", ")))
        }
        let shownMarks = style.marks ? marks : []
        if !shownMarks.isEmpty { legend.append((String(localized: "Marks"), "\(shownMarks.count)")) }
        let overlay = model.lineOverlay(in: spectrum.spectralUnit)
        if !display.lineLists.isEmpty {
            let titles = SpectralLineLists.all.filter { display.lineLists.contains($0.id) }.map(\.localizedTitle)
            legend.append((String(localized: "Lines"), titles.joined(separator: ", ")))
            legend.append((String(localized: "Redshift"), "z = \(display.redshift.formatted(.number.precision(.fractionLength(0...6))))"))
        }
        if let result { legend.append((String(localized: "Result"), result.said)) }
        let instrument = [o.telescope, o.instrument].compactMap { $0 }.joined(separator: " · ")
        return SpecFigure(data: data, display: display, marks: shownMarks, listedLines: overlay.lines, result: result,
                          title: source.title, lines: instrument.isEmpty ? [] : [instrument], file: source.url.lastPathComponent,
                          made: FigureAttribution.made(), legend: legend,
                          source: ObservationSource.of(source.url, program: o.program)?.line, style: style)
    }
}


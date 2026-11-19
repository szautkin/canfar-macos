// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// The figure of what the viewer shows: its source's title, file and
/// choice, the export's region — what the chart's `SpecFigure` is given
/// (plan 69: the figure draws; the viewer says what it is of).
extension SpecFigure {
    /// The figure of `region` of what the viewer shows — or why there is none:
    /// the plot as the screen draws it, its band selected too, named in the
    /// legend, and the result on show over it (plan 61 T2, T3). Changed by
    /// the person, 2026-11-18: an export left the band out, as working state;
    /// it is drawn, but when it is the region itself, which it would tint all over.
    @MainActor
    static func make(model: SpecViewerModel, region: SpecExportRegion, marks: [Mark], style: FigureStyle,
                     overlay: SpecPlotOverlay? = nil)
        throws(SpecExportProblem) -> SpecFigure {
        guard let source = model.selected, let data = model.plot, data.sourceID == source.id else {
            throw SpecExportProblem(message: String(localized: "The plot is not ready yet"))
        }
        let range = try SpecExport.range(region, model: model, marks: marks)
        var display = model.display
        if region == .band { display.band = nil }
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
        if let band = display.band, band.overlaps(shown) {
            legend.append((String(localized: "Band"), "\(band.lowerBound.formatted(f))–\(band.upperBound.formatted(f)) \(spectrum.spectralUnit.label)"))
        }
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
        let listed = model.lineOverlay(in: spectrum.spectralUnit)
        if !display.lineLists.isEmpty {
            let titles = SpectralLineLists.all.filter { display.lineLists.contains($0.id) }.map(\.localizedTitle)
            legend.append((String(localized: "Lines"), titles.joined(separator: ", ")))
            legend.append((String(localized: "Redshift"), "z = \(display.redshift.formatted(.number.precision(.fractionLength(0...6))))"))
        }
        if let overlay { legend.append((String(localized: "Result"), overlay.said)) }
        let instrument = [o.telescope, o.instrument].compactMap { $0 }.joined(separator: " · ")
        return SpecFigure(data: data, display: display, marks: shownMarks, listedLines: listed.lines, overlay: overlay,
                          title: source.title, lines: instrument.isEmpty ? [] : [instrument], file: source.url.lastPathComponent,
                          made: FigureAttribution.made(), legend: legend,
                          source: ObservationSource.of(source.url, program: o.program)?.line, style: style)
    }
}

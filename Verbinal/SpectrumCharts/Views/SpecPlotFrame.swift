// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CoreGraphics
import Foundation
import VerbinalKit

/// One drawing of the plot: where the data area is, the ranges and axes
/// shown, and for each segment what to draw in its pixel columns — the
/// flux and the ±1σ band, from the envelopes (plan 55 tier 1.2). Made
/// again when the data, the view or the size change; never on a hover.
struct SpecPlotFrame {
    struct Drawing {
        /// The pixel column the rendering starts at, from the data area's left.
        let startColumn: CGFloat
        let flux: SeriesEnvelope.Rendering
        let low: SeriesEnvelope.Rendering?
        let high: SeriesEnvelope.Rendering?
    }

    static let margins = (left: 64.0, bottom: 38.0, top: 10.0, right: 14.0)

    let size: CGSize
    /// The data area, in the view's points.
    let plot: CGRect
    let xRange: ClosedRange<Double>
    let yRange: ClosedRange<Double>
    let xAxis: PlotAxis
    let yAxis: PlotAxis
    let drawings: [Drawing]
    let xTitle: String
    let yTitle: String
    /// The units drawn in.
    let spectralUnit: SpectralUnit
    let fluxUnit: FluxUnit

    init?(data: SpecPlotData, display: SpecDisplay, size: CGSize) {
        let plot = CGRect(x: Self.margins.left, y: Self.margins.top,
                          width: size.width - Self.margins.left - Self.margins.right,
                          height: size.height - Self.margins.top - Self.margins.bottom)
        guard plot.width > 20, plot.height > 20 else { return nil }
        let xRange = display.xRange ?? data.fullRange
        guard xRange.upperBound > xRange.lowerBound else { return nil }
        let width = xRange.upperBound - xRange.lowerBound
        var drawings: [Drawing] = []
        var lows: [Double] = [], highs: [Double] = []
        for segment in data.segments {
            guard let range = segment.range, range.upperBound >= xRange.lowerBound, range.lowerBound <= xRange.upperBound
            else { continue }
            let overlap = max(range.lowerBound, xRange.lowerBound)...min(range.upperBound, xRange.upperBound)
            let start = CGFloat((overlap.lowerBound - xRange.lowerBound) / width) * plot.width
            let end = CGFloat((overlap.upperBound - xRange.lowerBound) / width) * plot.width
            let columns = max(1, Int((end - start).rounded(.up)))
            let flux = segment.flux.rendering(over: overlap, columns: columns)
            Self.collect(flux, into: &lows, &highs)
            drawings.append(Drawing(startColumn: start.rounded(.down), flux: flux,
                                    low: display.showUncertainty ? segment.low?.rendering(over: overlap, columns: columns) : nil,
                                    high: display.showUncertainty ? segment.high?.rendering(over: overlap, columns: columns) : nil))
        }
        // A range of the person's own, when it is one: with no height, every y would be divided by nothing.
        let chosen = display.yRange.flatMap {
            $0.lowerBound.isFinite && $0.upperBound.isFinite && $0.upperBound > $0.lowerBound ? $0 : nil
        }
        let yRange = chosen ?? Self.signalRange(data, over: xRange)
            ?? PlotRange.robust(lows: lows, highs: highs) ?? 0...1
        self.size = size
        self.plot = plot
        self.xRange = xRange
        self.yRange = yRange
        self.drawings = drawings
        xAxis = PlotAxis(range: xRange, approximately: max(2, Int(plot.width / 110)))
        yAxis = PlotAxis(range: yRange, approximately: max(2, Int(plot.height / 60)))
        let spectrum = data.spectrum
        spectralUnit = spectrum.spectralUnit
        fluxUnit = spectrum.fluxUnit
        xTitle = xAxis.title(SpecAxisNames.name(spectrum.spectralUnit), unit: spectrum.spectralUnit.label)
        yTitle = yAxis.title(Self.fluxName(spectrum), unit: spectrum.fluxUnit.kind == .relative ? nil : spectrum.fluxUnit.label)
    }

    /// Where the spectrum has signal over `xRange`, by each order's S/N from
    /// its σ: its noisy orders do not set it (plan 59 3.3, U10).
    private static func signalRange(_ data: SpecPlotData, over xRange: ClosedRange<Double>) -> ClosedRange<Double>? {
        // Each segment's stretch in view, found by its envelope: the two have the same axis, in order.
        let inView = zip(data.spectrum.segments, data.segments).map { segment, drawn in
            (segment, drawn.flux.lowerIndex(xRange.lowerBound)..<drawn.flux.lowerIndex(xRange.upperBound.nextUp))
        }
        return PlotRange.signal(segments: inView.map { Array($0.flux[$1]) },
                                uncertainties: inView.map { segment, range in segment.uncertainty.map { Array($0[range]) } ?? [] })
    }

    private static func collect(_ rendering: SeriesEnvelope.Rendering, into lows: inout [Double], _ highs: inout [Double]) {
        switch rendering {
        case .points(let points):
            for p in points where p.y.isFinite { lows.append(p.y); highs.append(p.y) }
        case .columns(let columns):
            for c in columns.compactMap({ $0 }) { lows.append(c.low); highs.append(c.high) }
        }
    }

    /// What the y axis is: a flux, a relative one, or — for a radio
    /// spectrum in K — the temperature the file says it is on (plan 61).
    static func fluxName(_ spectrum: Spectrum1D) -> String {
        if spectrum.fluxUnit.isTemperature { return temperatureName(spectrum.observation.temperatureScale) }
        return spectrum.fluxUnit.kind == .relative ? String(localized: "Relative flux") : String(localized: "Flux")
    }

    /// A temperature scale (`TEMPSCAL`) as a radio astronomer names it;
    /// "Temperature" when the file does not say which — never guessed.
    static func temperatureName(_ scale: String?) -> String {
        switch scale?.uppercased().replacingOccurrences(of: " ", with: "") {
        case "TA*", "TA": String(localized: "Antenna temperature TA*")
        case "TMB", "TMB*": String(localized: "Main-beam temperature Tmb")
        case "TR*", "TR": String(localized: "Radiation temperature TR*")
        default: String(localized: "Temperature")
        }
    }

    // MARK: - Data and pixels

    func px(_ x: Double) -> CGFloat {
        plot.minX + CGFloat((x - xRange.lowerBound) / (xRange.upperBound - xRange.lowerBound)) * plot.width
    }

    func py(_ y: Double) -> CGFloat {
        plot.maxY - CGFloat((y - yRange.lowerBound) / (yRange.upperBound - yRange.lowerBound)) * plot.height
    }

    /// The spectral value under a point of the data area (its own coordinates).
    func x(atColumn column: CGFloat) -> Double {
        xRange.lowerBound + Double(column / plot.width) * (xRange.upperBound - xRange.lowerBound)
    }

    func y(atRow row: CGFloat) -> Double {
        yRange.upperBound - Double(row / plot.height) * (yRange.upperBound - yRange.lowerBound)
    }
}

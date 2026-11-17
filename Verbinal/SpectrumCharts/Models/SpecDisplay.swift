// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// How Spec Viewer shows the selected spectrum (plan 55 tier 1.2). A
/// display choice only: it never changes the data, and a measurement is
/// made on the data in its own units.
struct SpecDisplay: Equatable {
    /// Nil: the spectrum's own unit.
    var spectralUnit: SpectralUnit?
    /// Nil: the spectrum's own unit.
    var fluxUnit: FluxUnit?
    /// What the plot shows of the spectral axis, in the display unit; nil: all of it.
    var xRange: ClosedRange<Double>?
    /// The flux shown; nil: the robust range of what is in view.
    var yRange: ClosedRange<Double>?
    /// The band selected (⌘-drag), in the display unit.
    var band: ClosedRange<Double>?
    var showUncertainty = true
    /// Smoothing for the eye (plan 66 P3): the plot only — runs, the data
    /// exported and `get_spectrum` take the spectrum as read.
    var smoothing: SpectrumSmoothing = .none
    /// The marks looked for (plan 55 tier 1.4): it stays from source to source.
    var markFilter = SpecMarkFilter()
    /// The redshift the line lists are drawn at (plan 55 tier 1.2).
    var redshift: Double = 0
    /// The line lists shown, by id (`SpectralLineLists`).
    var lineLists: [String] = []
    /// Air or vacuum to draw them in; nil: the spectrum's, else vacuum.
    var lineMedium: Spectrum1D.Medium?
    /// A line the person chose a velocity axis from (plan 65): its name and
    /// place, in metres, in the spectrum's own medium; nil: the file's rest only.
    var velocityLine: VelocityLine?

    struct VelocityLine: Equatable {
        let name: String
        let metres: Double
    }

    /// Spectral units offered, beside the spectrum's own.
    static let spectralUnits: [SpectralUnit] = [
        .angstroms, .nanometres, .micrometres, .perCentimetre, .gigahertz, .megahertz, .kiloElectronVolts,
    ]

    /// Flux units `spectrum` can be shown in: its own, and the ones it converts to.
    static func fluxUnitChoices(of spectrum: Spectrum1D?) -> [FluxUnit] {
        guard let own = spectrum?.fluxUnit else { return [] }
        return [own] + FluxUnit.displayUnits.filter { $0 != own && own.converts(to: $0) }
    }
}

/// A spectrum ready to draw in the display's units: per segment, the
/// envelope of its flux and, when it has one, of its ±1σ band.
struct SpecPlotData: Sendable {
    struct Segment: Sendable {
        let flux: SeriesEnvelope
        /// flux − σ and flux + σ, NaN where σ is unknown.
        let low: SeriesEnvelope?
        let high: SeriesEnvelope?
        var range: ClosedRange<Double>? {
            guard let first = flux.x.first, let last = flux.x.last else { return nil }
            return first...last
        }
    }

    /// New with each preparation: what the drawing compares to know it is the same.
    let token = UUID()
    let sourceID: UUID
    let choiceID: String
    /// The flux unit the file wrote — the one a mark's flux is kept in.
    let ownFluxUnit: FluxUnit
    /// The spectrum in the display's units, as read: never smoothed.
    let spectrum: Spectrum1D
    /// How what is drawn is smoothed (plan 66 P3).
    var smoothing: SpectrumSmoothing = .none
    /// What is drawn: `spectrum`, smoothed — its σ the smoothed one's.
    var drawn: Spectrum1D
    let segments: [Segment]
    /// The whole spectral axis.
    let fullRange: ClosedRange<Double>

    /// The spectrum in `spectral` and `flux` units, ready to draw; nil when
    /// they do not apply to it (a relative flux in Jy).
    static func make(_ spectrum: Spectrum1D, sourceID: UUID, choiceID: String,
                     spectral: SpectralUnit, flux: FluxUnit, smoothing: SpectrumSmoothing = .none) -> SpecPlotData? {
        let shown: Spectrum1D
        if spectral == spectrum.spectralUnit && flux == spectrum.fluxUnit {
            shown = spectrum
        } else {
            guard let converted = spectrum.converted(spectral: spectral, flux: flux) else { return nil }
            shown = converted
        }
        let drawn = shown.smoothed(smoothing)
        let segments = drawn.segments.map { segment -> Segment in
            let band = segment.uncertainty.map { sigma in
                (zip(segment.flux, sigma).map { $0 - $1 }, zip(segment.flux, sigma).map { $0 + $1 })
            }
            return Segment(flux: SeriesEnvelope(x: segment.spectral, y: segment.flux),
                           low: band.map { SeriesEnvelope(x: segment.spectral, y: $0.0) },
                           high: band.map { SeriesEnvelope(x: segment.spectral, y: $0.1) })
        }
        guard let fullRange = shown.spectralRange else { return nil }
        return SpecPlotData(sourceID: sourceID, choiceID: choiceID, ownFluxUnit: spectrum.fluxUnit, spectrum: shown,
                            smoothing: smoothing, drawn: drawn, segments: segments, fullRange: fullRange)
    }

    /// The point nearest `x` in any segment, as drawn — smoothed, with its
    /// σ: what the cursor reads.
    func nearest(to x: Double) -> (x: Double, flux: Double, sigma: Double?)? {
        var best: (x: Double, flux: Double, sigma: Double?, distance: Double)?
        for (index, segment) in segments.enumerated() {
            guard let range = segment.range, range.lowerBound - (range.upperBound - range.lowerBound) * 0.01 <= x,
                  x <= range.upperBound + (range.upperBound - range.lowerBound) * 0.01 else { continue }
            let i = segment.flux.lowerIndex(x)
            for j in [i - 1, i] where j >= 0 && j < segment.flux.count {
                let distance = abs(segment.flux.x[j] - x)
                guard distance < (best?.distance ?? .infinity), segment.flux.y[j].isFinite else { continue }
                let sigma = drawn.segments[index].uncertainty?[j]
                best = (segment.flux.x[j], segment.flux.y[j], sigma.flatMap { $0.isFinite ? $0 : nil }, distance)
            }
        }
        return best.map { ($0.x, $0.flux, $0.sigma) }
    }
}

/// Smoothing as the person reads it (plan 66 P3).
extension SpectrumSmoothing {
    private static func channels(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    /// The menu's item: "Boxcar, 5 channels".
    var title: String {
        switch self {
        case .none: String(localized: "None")
        case .hanning: String(localized: "Hanning, ¼ ½ ¼")
        case .boxcar(let width): String(localized: "Boxcar, \(width) channels")
        case .gaussian(let fwhm): String(localized: "Gaussian, FWHM \(Self.channels(fwhm)) channels")
        }
    }

    /// The menu's label over the plot: "Smooth" for none, else short.
    var short: String {
        switch self {
        case .none: String(localized: "Smooth")
        case .hanning: String(localized: "Hanning")
        case .boxcar(let width): String(localized: "Boxcar \(width)")
        case .gaussian(let fwhm): String(localized: "Gaussian \(Self.channels(fwhm))")
        }
    }

    /// What a figure's legend and a caption say: "Hanning-smoothed"; nil for none.
    var said: String? {
        switch self {
        case .none: nil
        case .hanning: String(localized: "Hanning-smoothed")
        case .boxcar(let width): String(localized: "Boxcar-smoothed, \(width) channels")
        case .gaussian(let fwhm): String(localized: "Gaussian-smoothed, FWHM \(Self.channels(fwhm)) channels")
        }
    }
}

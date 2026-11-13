// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// The shown result on the spectrum (plan 59 2.7, U4, A8): a fit was drawn
/// in the side pane only, and the plot did not show the band it was of.
/// While a result is on show and its source selected, its model and its
/// band are drawn over the data, in the units shown, with a key entry.
struct SpecResultOverlay: Equatable, Sendable {
    /// The key's words: "Fit line profile: model".
    let label: String
    /// The series, in the spectral and flux units shown.
    let x: [Double]
    let y: [Double]
    /// The run's band, in the spectral unit shown; nil for the whole spectrum.
    let band: ClosedRange<Double>?
    /// What it is, for a figure's legend (plan 61 T2): the analysis, its
    /// sources by name, its run — every trace on a plate named.
    let said: String

    /// Whether any of it is in `range` of the axis (all of it when nil):
    /// its key says nothing of what is out of sight (plan 61 T2).
    func isInView(_ range: ClosedRange<Double>?) -> Bool {
        guard let range else { return true }
        if let band, band.overlaps(range) { return true }
        return x.contains { range.contains($0) }
    }

    /// `run`'s overlay on `source` shown in `spectral` and `flux`; nil when
    /// its analysis draws none, or the run is not of this source.
    @MainActor
    static func make(_ run: AnalysisRun, _ descriptor: AnalysisDescriptor, on source: SpecSource,
                     spectral: SpectralUnit, flux: FluxUnit) -> SpecResultOverlay? {
        guard run.inputs.first?.identity == source.identity, let spectrum = source.spectrum else { return nil }
        let units = Self.units(run, descriptor, spectrum)
        var x: [Double] = [], y: [Double] = []
        if let name = descriptor.overlay, let series = run.envelope.series[name] {
            for (a, b) in zip(series.x, series.y) {
                guard let metres = units.spectral.metres(a), let shownX = spectral.value(fromMetres: metres),
                      let shownY = FluxUnit.convert(b, from: units.flux, to: flux, atWavelength: metres) else { continue }
                x.append(shownX)
                y.append(shownY)
            }
        }
        let band = run.band.flatMap { $0.range(in: spectral) }
        guard !x.isEmpty || band != nil else { return nil }
        let title = Analyses.said(descriptor.title)
        let output = descriptor.outputs.first { $0.name == descriptor.overlay }.map { Analyses.said($0.title) }
        let sources = run.inputs.map(\.name).joined(separator: ", ")
        return SpecResultOverlay(label: output.map { "\(title): \($0)" } ?? title, x: x, y: y, band: band,
                                 said: String(localized: "\(title) · \(sources) · run \(run.id)"))
    }

    /// The units a run's series are in: those its values say, else the
    /// spectrum's own — what the recipe was sent.
    static func units(_ run: AnalysisRun, _ descriptor: AnalysisDescriptor, _ spectrum: Spectrum1D) -> (spectral: SpectralUnit, flux: FluxUnit) {
        func unit(of kind: AnalysisDescriptor.ValueUnit) -> String? {
            descriptor.outputs.lazy.compactMap { output -> String? in
                guard output.kind == .value(kind) else { return nil }
                return run.envelope.values[output.keys.first]?.unit
            }.first
        }
        let spectral = unit(of: .spectral).flatMap(SpectralUnit.parse) ?? spectrum.spectralUnit
        let flux = unit(of: .flux).flatMap(FluxUnit.parse) ?? spectrum.fluxUnit
        return (spectral, flux)
    }
}

extension AppState {
    /// The overlay of the result on show, when its source is the spectrum
    /// selected and the Analyses pane is showing, in any of its parts — the
    /// pane owns it (plan 61 T2): with the Source pane chosen, the person is
    /// looking at the source, and a result whose panel they cannot see is
    /// not drawn on its plot, nor on `get_spec_image`'s.
    var resultOverlay: SpecResultOverlay? {
        let viewer = specViewer
        guard viewer.detailPane == .analyses,
              let run = analyses.inspector.shown, let descriptor = analyses.runner.catalog[run.analysis],
              let source = viewer.selected, let spectral = viewer.shownSpectralUnit, let flux = viewer.shownFluxUnit else { return nil }
        return SpecResultOverlay.make(run, descriptor, on: source, spectral: spectral, flux: flux)
    }
}

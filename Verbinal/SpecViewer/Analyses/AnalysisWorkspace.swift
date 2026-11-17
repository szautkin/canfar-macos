// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// The spectra the analyses work on, and what a run takes of them (plan 69):
/// the analyses read a workspace through this one view, so which workspace
/// is said in one place.
extension AppState {
    /// The workspace the analyses work in: Spec Viewer's today; Remote
    /// Analysis's own once it is a tile (plan 69 phase 5).
    var analysisWorkspace: SpecViewerModel { specViewer }

    /// The project at work: the one place the app finds it (plan 69).
    var projectSession: SpecProjectSession { remoteAnalysis.session }
}

/// A run's band and unit, from the workspace's band and the unit it shows
/// (seam 3): the analyses' reading of the axis, not the workspace's.
extension SpecViewerModel {
    /// The band selected, as a run takes it: in the unit runs are set up in.
    var selectedBand: AnalysisBand? {
        guard let band = display.band, let range = inRunUnit(band), let unit = runSpectralUnit else { return nil }
        return AnalysisBand(lower: range.lowerBound, upper: range.upperBound, unit: unit.machine)
    }

    /// The unit a run is set up in — its band, its spectral parameters, the
    /// form's fields: the unit shown, but on a velocity axis the spectrum's
    /// own, as a velocity is of one rest and a run keeps no rest (plan 64 D6).
    var runSpectralUnit: SpectralUnit? {
        guard let shown = shownSpectralUnit else { return nil }
        return shown.dimension == .velocity ? selectedSpectrum?.spectralUnit : shown
    }

    /// `range` of the axis shown, in the unit runs are set up in.
    func inRunUnit(_ range: ClosedRange<Double>) -> ClosedRange<Double>? {
        guard let shown = shownSpectralUnit, let unit = runSpectralUnit else { return nil }
        guard let a = SpectralUnit.convert(range.lowerBound, from: shown, to: unit),
              let b = SpectralUnit.convert(range.upperBound, from: shown, to: unit) else { return nil }
        return min(a, b)...max(a, b)
    }
}

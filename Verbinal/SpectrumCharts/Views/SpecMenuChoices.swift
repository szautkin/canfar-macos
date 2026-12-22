// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

// What the chart's menus offer, the same in the Mac's toolbar and in the Adjust
// sheet on iPhone and iPad; each screen dresses its own menu.

/// The spectral units: the file's own, the others, and the velocities.
struct SpecSpectralUnitChoices<Model: SpectrumChartModel>: View {
    let model: Model

    var body: some View {
        if let own = model.selectedSpectrum?.spectralUnit {
            // A unit chosen from the list is ticked there, even when it is the file's.
            MenuChoice(String(localized: "\(own.label) — as the file"), on: model.display.spectralUnit == nil) {
                model.setSpectralUnit(nil)
            }
        }
        Divider()
        ForEach(SpecDisplay.spectralUnits, id: \.id) { unit in
            MenuChoice(unit.label, on: model.display.spectralUnit != nil && model.shownSpectralUnit == unit) {
                model.setSpectralUnit(unit)
            }
        }
        // From the rest the file names, in its convention and frames (plan 64).
        let velocities = model.velocityChoices
        if !velocities.isEmpty {
            Divider()
            Section("Velocity") {
                ForEach(velocities, id: \.id) { unit in
                    MenuChoice(SpecAxisNames.menuLabel(unit), on: model.display.spectralUnit == unit) {
                        model.setSpectralUnit(unit)
                    }
                }
            }
        }
    }
}

/// The flux units the spectrum can be shown in, its own first.
struct SpecFluxUnitChoices<Model: SpectrumChartModel>: View {
    let model: Model

    var body: some View {
        ForEach(Array(model.fluxUnitChoices.enumerated()), id: \.offset) { index, unit in
            MenuChoice(index == 0 ? String(localized: "\(unit.label) — as the file") : unit.label,
                       on: model.shownFluxUnit == unit) { model.setFluxUnit(index == 0 ? nil : unit) }
        }
    }
}

/// The smoothings offered, those with a width under their kind's heading.
struct SpecSmoothingChoices<Model: SpectrumChartModel>: View {
    let model: Model

    var body: some View {
        choices { if case .boxcar = $0 { false } else if case .gaussian = $0 { false } else { true } }
        Section("Boxcar") {
            choices { if case .boxcar = $0 { true } else { false } }
        }
        Section("Gaussian") {
            choices { if case .gaussian = $0 { true } else { false } }
        }
    }

    private func choices(_ kind: (SpectrumSmoothing) -> Bool) -> some View {
        ForEach(SpectrumSmoothing.offered.filter(kind), id: \.id) { choice in
            MenuChoice(choice.title, on: model.display.smoothing == choice) { model.setSmoothing(choice) }
        }
    }
}

/// Air or vacuum for the line lists, as a picker's choices.
struct SpecLineMediumChoices<Model: SpectrumChartModel>: View {
    let model: Model

    var body: some View {
        Text(model.selectedSpectrum?.medium == .air ? "As the Spectrum: in Air" : "As the Spectrum: in Vacuum")
            .tag(Spectrum1D.Medium?.none)
        Text("In Air").tag(Spectrum1D.Medium?.some(.air))
        Text("In Vacuum").tag(Spectrum1D.Medium?.some(.vacuum))
    }
}

extension SpecDisplay {
    /// The redshifts the line lists can be drawn at.
    static let redshiftRange: ClosedRange<Double> = -0.5...15

    /// A typed redshift, held to `redshiftRange`.
    static func redshift(typed z: Double) -> Double {
        max(redshiftRange.lowerBound, min(redshiftRange.upperBound, z))
    }

    /// cz at `redshift`, in km/s.
    var recessionSpeed: Double { redshift * PhysicalConstants.codata2018.speedOfLight / 1000 }
}

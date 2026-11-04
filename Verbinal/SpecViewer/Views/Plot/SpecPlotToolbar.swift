// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Over the plot: the units the spectrum is shown in, its ±1σ band, the
/// band selected, and Fit (plan 55 tier 1.2). Units are a display choice;
/// a measurement is made on the data in its own units.
struct SpecPlotToolbar: View {
    @Bindable var model: SpecViewerModel
    /// Keeps the band selected as a mark (plan 55 tier 1.4).
    var markBand: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            spectralMenu
            fluxMenu
            Toggle(isOn: $model.display.showUncertainty) { Text("±1σ") }
                .toggleStyle(.button)
                .disabled(!(model.selected?.spectrum?.hasUncertainty ?? false))
                .help(Text("Show the ±1σ band from the file's uncertainty"))
                .pointable("spec.uncertainty")
            if let band = model.display.band, let unit = model.shownSpectralUnit {
                Divider().frame(height: 16)
                // Seen narrow on screen (2026-11-04): the band's numbers wrapped
                // over five lines. They give way to the word when room is short.
                ViewThatFits(in: .horizontal) {
                    Text(bandText(band, unit))
                    Text("Band")
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                if let markBand {
                    Button("Mark Band", action: markBand)
                        .buttonStyle(.borderless)
                        .fixedSize()
                        .help(Text("Keep this band as a mark on the spectrum"))
                        .pointable("spec.markBand")
                }
                Button("Clear Band") { model.display.band = nil }
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .pointable("spec.clearBand")
            }
            Spacer()
            if model.display.yRange != nil {
                Button("Auto Flux") { model.display.yRange = nil }
                    .fixedSize()
                    .help(Text("The flux range chosen from what is in view (⌥-scroll zooms the flux)"))
                    .pointable("spec.autoFlux")
            }
            Button("Fit") { model.fit() }
                .fixedSize()
                .help(Text("Show the whole spectrum (double-click the plot)"))
                .pointable("spec.fit")
        }
        .controlSize(.small)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var spectralMenu: some View {
        Menu {
            if let own = model.selected?.spectrum?.spectralUnit {
                Button { model.setSpectralUnit(nil) } label: { check(model.shownSpectralUnit == own, String(localized: "\(own.label) — as the file")) }
            }
            Divider()
            ForEach(SpecDisplay.spectralUnits, id: \.id) { unit in
                Button { model.setSpectralUnit(unit) } label: { check(model.display.spectralUnit != nil && model.shownSpectralUnit == unit, unit.label) }
            }
        } label: {
            Text(model.shownSpectralUnit?.label ?? "—")
        }
        .fixedSize()
        .accessibilityLabel(Text("Spectral unit"))
        .help(Text("The spectral axis's unit"))
        .pointable("spec.spectralUnit")
    }

    private var fluxMenu: some View {
        Menu {
            ForEach(Array(model.fluxUnitChoices.enumerated()), id: \.offset) { index, unit in
                Button { model.setFluxUnit(index == 0 ? nil : unit) } label: {
                    check(model.shownFluxUnit == unit,
                          index == 0 ? String(localized: "\(unit.label) — as the file") : unit.label)
                }
            }
        } label: {
            Text(model.shownFluxUnit?.label ?? "—")
        }
        .fixedSize()
        .disabled(model.fluxUnitChoices.count < 2)
        .accessibilityLabel(Text("Flux unit"))
        .help(Text("The flux axis's unit"))
        .pointable("spec.fluxUnit")
    }

    @ViewBuilder
    private func check(_ on: Bool, _ title: String) -> some View {
        if on { Label(title, systemImage: "checkmark") } else { Text(title) }
    }

    private func bandText(_ band: ClosedRange<Double>, _ unit: SpectralUnit) -> String {
        let f = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...7)).grouping(.never)
        return String(localized: "Band \(band.lowerBound.formatted(f))–\(band.upperBound.formatted(f)) \(unit.label)")
    }
}

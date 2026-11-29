// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// How the spectrum is shown, over the plot (plan 90): its units, ±1σ, the
/// smoothing for the eye, and the line lists at a redshift — what the Mac's
/// plot toolbar shows, in a row that wraps on a narrow phone.
struct iOSSpecControls: View {
    @Bindable var model: SpecViewerModel

    var body: some View {
        FlowLayout(spacing: 8) {
            spectralMenu
            fluxMenu
            Toggle(isOn: $model.display.showUncertainty) { Text("±1σ") }
                .toggleStyle(.button)
                .disabled(!(model.selectedSpectrum?.hasUncertainty ?? false))
                .accessibilityHint(Text("Shows the ±1σ band from the file's uncertainty"))
            smoothMenu
            linesMenu
            if !model.display.lineLists.isEmpty { redshiftField }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var spectralMenu: some View {
        Menu {
            if let own = model.selectedSpectrum?.spectralUnit {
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
                Section("Velocity") {
                    ForEach(velocities, id: \.id) { unit in
                        MenuChoice(SpecAxisNames.menuLabel(unit), on: model.display.spectralUnit == unit) {
                            model.setSpectralUnit(unit)
                        }
                    }
                }
            }
        } label: {
            Text(model.shownSpectralUnit?.label ?? "—")
        }
        .accessibilityLabel(Text("Spectral unit"))
    }

    private var fluxMenu: some View {
        Menu {
            ForEach(Array(model.fluxUnitChoices.enumerated()), id: \.offset) { index, unit in
                MenuChoice(index == 0 ? String(localized: "\(unit.label) — as the file") : unit.label,
                           on: model.shownFluxUnit == unit) { model.setFluxUnit(index == 0 ? nil : unit) }
            }
        } label: {
            Text(model.shownFluxUnit?.label ?? "—")
        }
        .disabled(model.fluxUnitChoices.count < 2)
        .accessibilityLabel(Text("Flux unit"))
    }

    private var smoothMenu: some View {
        let on = model.display.smoothing
        return Menu {
            ForEach(SpectrumSmoothing.offered.prefix(2), id: \.id) { choice in
                MenuChoice(choice.title, on: on == choice) { model.setSmoothing(choice) }
            }
            Section("Boxcar") {
                ForEach(SpectrumSmoothing.offered.filter { if case .boxcar = $0 { true } else { false } }, id: \.id) { choice in
                    MenuChoice(choice.title, on: on == choice) { model.setSmoothing(choice) }
                }
            }
            Section("Gaussian") {
                ForEach(SpectrumSmoothing.offered.filter { if case .gaussian = $0 { true } else { false } }, id: \.id) { choice in
                    MenuChoice(choice.title, on: on == choice) { model.setSmoothing(choice) }
                }
            }
        } label: {
            Text(on.short)
        }
        .accessibilityLabel(Text("Smoothing"))
        .accessibilityHint(Text("Smooths what the plot draws, to see a weak line through the noise"))
    }

    /// The line lists laid over the spectrum, and air or vacuum.
    private var linesMenu: some View {
        let shown = model.display.lineLists
        let fileMedium = model.selectedSpectrum?.medium
        return Menu {
            ForEach(SpectralLineLists.all) { list in
                MenuChoice(list.localizedTitle, on: shown.contains(list.id)) {
                    if shown.contains(list.id) { model.display.lineLists.removeAll { $0 == list.id } }
                    else { model.display.lineLists.append(list.id) }
                }
            }
            Divider()
            Picker(selection: $model.display.lineMedium) {
                Text(fileMedium == .air ? "As the Spectrum: in Air" : "As the Spectrum: in Vacuum").tag(Spectrum1D.Medium?.none)
                Text("In Air").tag(Spectrum1D.Medium?.some(.air))
                Text("In Vacuum").tag(Spectrum1D.Medium?.some(.vacuum))
            } label: { Text("Wavelengths") }
            .pickerStyle(.inline)
            Divider()
            Button("Hide Lines") { model.display.lineLists = [] }.disabled(shown.isEmpty)
        } label: {
            Text(shown.isEmpty ? String(localized: "Lines") : String(localized: "Lines (\(shown.count))"))
        }
        .accessibilityLabel(Text("Line lists"))
    }

    /// The redshift the lists are drawn at: typed, with a keypad.
    private var redshiftField: some View {
        HStack(spacing: 4) {
            Text("z").italic().foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("z", value: Binding(get: { model.display.redshift },
                                          set: { model.display.redshift = max(-0.5, min(15, $0)) }),
                      format: .number.precision(.fractionLength(0...6)))
                .keyboardType(.decimalPad)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 84)
                .accessibilityLabel(Text("Redshift"))
        }
    }
}

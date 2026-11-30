// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Spec's Adjust sheet, as Cube's and FITS's (plan 90): how the spectrum is
/// shown — its units, ±1σ and the smoothing for the eye; the line lists at a
/// redshift; and Verify, what was read of the file and what it did not say.
struct iOSSpecControls: View {
    @Bindable var model: SpecViewerModel
    @Binding var section: Section
    @Environment(\.dismiss) private var dismiss

    enum Section: String, CaseIterable, Identifiable {
        case display, lines, verify
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .display: return "Display"
            case .lines: return "Lines"
            case .verify: return "Verify"
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $section) {
                    ForEach(Section.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)
                switch section {
                case .display: display
                case .lines: lines
                case .verify: verify
                }
            }
            .navigationTitle(model.selected?.title ?? String(localized: "Spec"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    // MARK: - Display

    private var display: some View {
        Form {
            SwiftUI.Section("Units") {
                LabeledContent("Spectral unit") { spectralMenu }
                LabeledContent("Flux unit") { fluxMenu }
            }
            SwiftUI.Section {
                Toggle("±1σ", isOn: $model.display.showUncertainty)
                    .disabled(!(model.selectedSpectrum?.hasUncertainty ?? false))
            } footer: {
                Text("Shows the ±1σ band from the file's uncertainty")
            }
            SwiftUI.Section {
                LabeledContent("Smoothing") { smoothMenu }
            } footer: {
                Text("Smooths what the plot draws, to see a weak line through the noise")
            }
        }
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
                SwiftUI.Section("Velocity") {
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
    }

    private var smoothMenu: some View {
        let on = model.display.smoothing
        return Menu {
            ForEach(SpectrumSmoothing.offered.prefix(2), id: \.id) { choice in
                MenuChoice(choice.title, on: on == choice) { model.setSmoothing(choice) }
            }
            SwiftUI.Section("Boxcar") {
                ForEach(SpectrumSmoothing.offered.filter { if case .boxcar = $0 { true } else { false } }, id: \.id) { choice in
                    MenuChoice(choice.title, on: on == choice) { model.setSmoothing(choice) }
                }
            }
            SwiftUI.Section("Gaussian") {
                ForEach(SpectrumSmoothing.offered.filter { if case .gaussian = $0 { true } else { false } }, id: \.id) { choice in
                    MenuChoice(choice.title, on: on == choice) { model.setSmoothing(choice) }
                }
            }
        } label: {
            Text(on.short)
        }
    }

    // MARK: - Lines

    /// The line lists laid over the spectrum, air or vacuum, and the redshift they are drawn at.
    private var lines: some View {
        let fileMedium = model.selectedSpectrum?.medium
        return Form {
            SwiftUI.Section("Line Lists") {
                ForEach(SpectralLineLists.all) { list in
                    Toggle(list.localizedTitle, isOn: Binding(
                        get: { model.display.lineLists.contains(list.id) },
                        set: { on in
                            if on { if !model.display.lineLists.contains(list.id) { model.display.lineLists.append(list.id) } }
                            else { model.display.lineLists.removeAll { $0 == list.id } }
                        }))
                }
            }
            SwiftUI.Section {
                Picker("Wavelengths", selection: $model.display.lineMedium) {
                    Text(fileMedium == .air ? "As the Spectrum: in Air" : "As the Spectrum: in Vacuum").tag(Spectrum1D.Medium?.none)
                    Text("In Air").tag(Spectrum1D.Medium?.some(.air))
                    Text("In Vacuum").tag(Spectrum1D.Medium?.some(.vacuum))
                }
            }
            SwiftUI.Section {
                LabeledContent("Redshift") {
                    TextField("z", value: Binding(get: { model.display.redshift },
                                                  set: { model.display.redshift = max(-0.5, min(15, $0)) }),
                              format: .number.precision(.fractionLength(0...6)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                }
            } footer: {
                Text("The redshift the line lists are drawn at: cz = \((model.display.redshift * 299_792.458).formatted(.number.precision(.fractionLength(0)))) km/s")
            }
        }
    }

    // MARK: - Verify

    /// What was read of the file, what it did not say and was taken, and the facts said of it.
    @ViewBuilder
    private var verify: some View {
        if let source = model.selected {
            SpecSourceDetail(source: source, choose: { model.choose($0, of: source.id) },
                             say: { model.setFacts($0, of: source.id) }) { EmptyView() }
        } else {
            ContentUnavailableView("No Spectrum Open", systemImage: "chart.xyaxis.line")
        }
    }
}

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
            SpecSpectralUnitChoices(model: model)
        } label: {
            Text(model.shownSpectralUnit?.label ?? "—")
        }
    }

    private var fluxMenu: some View {
        Menu {
            SpecFluxUnitChoices(model: model)
        } label: {
            Text(model.shownFluxUnit?.label ?? "—")
        }
        .disabled(model.fluxUnitChoices.count < 2)
    }

    private var smoothMenu: some View {
        Menu {
            SpecSmoothingChoices(model: model)
        } label: {
            Text(model.display.smoothing.short)
        }
    }

    // MARK: - Lines

    /// The line lists laid over the spectrum, air or vacuum, and the redshift they are drawn at.
    private var lines: some View {
        Form {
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
                    SpecLineMediumChoices(model: model)
                }
            }
            SwiftUI.Section {
                LabeledContent("Redshift") {
                    TextField("z", value: Binding(get: { model.display.redshift },
                                                  set: { model.display.redshift = SpecDisplay.redshift(typed: $0) }),
                              format: .number.precision(.fractionLength(0...6)))
                        // A blueshift needs a minus, and typing needs Return: the decimal pad has neither.
                        .keyboardType(.numbersAndPunctuation)
                        .multilineTextAlignment(.trailing)
                }
            } footer: {
                Text("The redshift the line lists are drawn at: cz = \(model.display.recessionSpeed.formatted(.number.precision(.fractionLength(0)))) km/s")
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

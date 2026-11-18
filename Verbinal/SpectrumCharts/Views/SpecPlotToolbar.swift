// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Over the plot: the units the spectrum is shown in, its ±1σ band, what a
/// drag does, the band selected, the zoom and Fit, and how the plot is
/// worked (plan 55 tiers 1.2, 1.4). Everything the gestures do has a
/// control in sight (Norman: visibility; Nielsen: recognition rather than
/// recall). Units are a display choice; a measurement is made on the data
/// in its own units.
struct SpecPlotToolbar<Model: SpectrumChartModel>: View {
    @Bindable var model: Model
    /// The screen's prefix for its controls' ids: "spec" makes `spec.fit` (plan 69 D4).
    @Environment(\.controlIDPrefix) private var idPrefix
    /// Keeps the band selected as a mark (plan 55 tier 1.4).
    var markBand: (() -> Void)?
    /// Opens Export: a figure or the data, whole or a stretch.
    var export: (() -> Void)?
    @State private var showingHelp = false

    /// Two rows, by purpose (plan 59 3.5, U13): what is shown — the units,
    /// ±1σ, the orders, the line lists at z — beside the view's zoom and Fit;
    /// then what a drag does and the band it made, beside Export and help.
    /// A row wraps where its pane is narrow: none is cut off or hidden.
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            row { shown } trailing: { view }
            row { work } trailing: { files }
        }
        .controlSize(.small)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private func row<Leading: View, Trailing: View>(@ViewBuilder _ leading: () -> Leading,
                                                    @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(alignment: .top, spacing: 10) {
            FlowLayout(spacing: 10) { leading() }
            HStack(spacing: 6) { trailing() }.fixedSize()
        }
    }

    /// What is shown: the units, ±1σ, the orders' colours, the line lists at z.
    @ViewBuilder
    private var shown: some View {
        spectralMenu
        fluxMenu
        Toggle(isOn: $model.display.showUncertainty) { Text("±1σ") }
            .toggleStyle(.button)
            .disabled(!(model.selectedSpectrum?.hasUncertainty ?? false))
            .help(Text("Show the ±1σ band from the file's uncertainty"))
            .pointable("\(idPrefix).uncertainty")
        smoothMenu
        if (model.selectedSpectrum?.segments.count ?? 0) > 1 { ordersKey }
        linesMenu
        redshiftField
    }

    /// What a drag does, and the band it selected.
    @ViewBuilder
    private var work: some View {
        toolPicker(long: true)
        if let band = model.display.band, let unit = model.shownSpectralUnit {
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
                    .buttonStyle(.bordered)
                    .fixedSize()
                    .help(Text("Keep this band as a mark on the spectrum"))
                    .pointable("\(idPrefix).markBand")
            }
            Button("Clear Band") { model.display.band = nil }
                .buttonStyle(.bordered)
                .fixedSize()
                .help(Text("Let the band go: nothing is selected"))
                .pointable("\(idPrefix).clearBand")
        }
    }

    /// The view: its flux range, the zoom and Fit.
    @ViewBuilder
    private var view: some View {
        if model.display.yRange != nil {
            Button("Auto Flux") { model.display.yRange = nil }
                .fixedSize()
                .help(Text("The flux range chosen from what is in view (⌥-scroll zooms the flux)"))
                .pointable("\(idPrefix).autoFlux")
        }
        HStack(spacing: 2) {
            Button { model.zoomOut() } label: { Image(systemName: "minus.magnifyingglass").hitArea() }
                .disabled(!model.canZoomOut)
                .help(Text("Zoom out (⌘−)"))
                .accessibilityLabel(Text("Zoom Out"))
                .pointable("\(idPrefix).zoomOut")
            Button { model.zoomIn() } label: { Image(systemName: "plus.magnifyingglass").hitArea() }
                .help(Text("Zoom in (⌘+)"))
                .accessibilityLabel(Text("Zoom In"))
                .pointable("\(idPrefix).zoomIn")
        }
        Button("Fit") { model.fit() }
            .fixedSize()
            .disabled(!model.canZoomOut && model.display.yRange == nil)
            .help(Text("Show the whole spectrum (⌥⌘0, or double-click the plot)"))
            .pointable("\(idPrefix).fit")
    }

    /// Export and how to work the plot.
    @ViewBuilder
    private var files: some View {
        if let export {
            Button(action: export) { Label("Export…", systemImage: "square.and.arrow.up") }
                .labelStyle(.iconOnly)
                .help(Text("Export a figure or the data — all of the spectrum, the view, the band selected or around a mark"))
                .accessibilityLabel(Text("Export…"))
                .pointable("\(idPrefix).export", opens: "Export Spectrum")
        }
        Button { showingHelp.toggle() } label: { Image(systemName: "questionmark.circle").hitArea() }
            .buttonStyle(.borderless)
            .help(Text("How to work the plot"))
            .accessibilityLabel(Text("How to Work the Plot"))
            .uiPresented("How to Work the Plot", .popover, isPresented: $showingHelp)
            .popover(isPresented: $showingHelp, arrowEdge: .bottom) { SpecPlotHelp() }
            .pointable("\(idPrefix).help", opens: "How to Work the Plot")
    }

    /// Smoothing for the eye (plan 66 P3): a weak line seen through the
    /// noise. What is drawn only; the label says it is on.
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
        .fixedSize()
        .accessibilityLabel(Text("Smoothing"))
        .help(Text("Smooth what the plot draws, to see a weak line through the noise; σ is the smoothed one's. Runs and the data exported take the spectrum as read."))
        .pointable("\(idPrefix).smooth")
    }

    /// The line lists laid over the spectrum, and air or vacuum (plan 55 tier 1.2).
    private var linesMenu: some View {
        let shown = model.display.lineLists
        let fileMedium = model.selectedSpectrum?.medium
        return Menu {
            ForEach(SpectralLineLists.all) { list in
                MenuChoice(list.localizedTitle, on: shown.contains(list.id)) {
                    if shown.contains(list.id) { model.display.lineLists.removeAll { $0 == list.id } }
                    else { model.display.lineLists.append(list.id) }
                }
                .help(Text(list.summary))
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
        .fixedSize()
        .help(Text("Lay known lines over the spectrum, at the redshift z; right-click one to keep it as a mark"))
        .accessibilityLabel(Text("Line lists"))
        .pointable("\(idPrefix).lines")
    }

    /// The redshift the lists are drawn at: typed, or stepped.
    private var redshiftField: some View {
        HStack(spacing: 3) {
            Text("z").italic().foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("z", value: Binding(get: { model.display.redshift },
                                          set: { model.display.redshift = max(-0.5, min(15, $0)) }),
                      format: .number.precision(.fractionLength(0...6)))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 70)
                .accessibilityLabel(Text("Redshift"))
            Stepper(value: $model.display.redshift, in: -0.5...15, step: 0.0001) { Text("Redshift") }
                .labelsHidden()
                .accessibilityLabel(Text("Redshift, a step at a time"))
        }
        .disabled(model.display.lineLists.isEmpty)
        .pointable("\(idPrefix).redshift")
        .padding(1)
        .contentShape(Rectangle())
        .help(model.display.lineLists.isEmpty
              ? Text("z is the redshift line lists are drawn at: choose a list in Lines first")
              : Text("The redshift the line lists are drawn at: cz = \((model.display.redshift * 299_792.458).formatted(.number.precision(.fractionLength(0)))) km/s"))
    }

    /// What the plot's two colours are: echelle orders, alternating (plan 59 3.2, U8).
    private var ordersKey: some View {
        HStack(spacing: 3) {
            ForEach(Array(SpectrumPlotLayer.segmentColours.enumerated()), id: \.offset) { _, colour in
                RoundedRectangle(cornerRadius: 2).fill(colour).frame(width: 10, height: 10)
            }
            Text("Orders").font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Orders alternate in blue and orange"))
        .help(Text("The spectrum's echelle orders, drawn in turn in blue and orange where they overlap"))
    }

    /// What a drag on the plot does.
    private func toolPicker(long: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            picker(long: long)
            picker(long: false)
        }
        .help(Text("What a drag on the plot does: move along the spectrum, select a band, or mark a line with a click (Esc goes back to Move)"))
        .pointable("\(idPrefix).tool")
    }

    private func picker(long: Bool) -> some View {
        Picker(selection: $model.plotTool) {
            Text("Move").tag(SpecPlotTool.move)
            (long ? Text("Select Band") : Text("Band")).tag(SpecPlotTool.band)
            (long ? Text("Mark Line") : Text("Line")).tag(SpecPlotTool.line)
        } label: {
            Text("Drag")
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
        .accessibilityLabel(Text("What a drag on the plot does"))
    }

    private var spectralMenu: some View {
        Menu {
            if let own = model.selectedSpectrum?.spectralUnit {
                MenuChoice(String(localized: "\(own.label) — as the file"), on: model.shownSpectralUnit == own) { model.setSpectralUnit(nil) }
            }
            Divider()
            ForEach(SpecDisplay.spectralUnits, id: \.id) { unit in
                MenuChoice(unit.label, on: model.display.spectralUnit != nil && model.shownSpectralUnit == unit) { model.setSpectralUnit(unit) }
            }
            // From the rest the file names, in its convention and frames (plan 64).
            let velocities = model.velocityChoices
            if !velocities.isEmpty {
                Divider()
                Section("Velocity") {
                    ForEach(velocities, id: \.id) { unit in
                        MenuChoice(SpecAxisNames.menuLabel(unit), on: model.display.spectralUnit == unit) { model.setSpectralUnit(unit) }
                    }
                }
            }
        } label: {
            Text(model.shownSpectralUnit?.label ?? "—")
        }
        .fixedSize()
        .accessibilityLabel(Text("Spectral unit"))
        .help(Text(model.shownSpectralUnit.map(SpecAxisNames.title) ?? String(localized: "The spectral axis's unit")))
        .pointable("\(idPrefix).spectralUnit")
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
        .fixedSize()
        .disabled(model.fluxUnitChoices.count < 2)
        .accessibilityLabel(Text("Flux unit"))
        .pointable("\(idPrefix).fluxUnit")
        // A disabled menu says why and what to do (plan 59 3.2, U8): on the container, as a disabled control says nothing.
        .padding(1)
        .contentShape(Rectangle())
        .help(Text(SpecPlotHelp.flux(model.shownFluxUnit, convertible: model.fluxUnitChoices.count >= 2)))
    }

    private func bandText(_ band: ClosedRange<Double>, _ unit: SpectralUnit) -> String {
        let f = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...7)).grouping(.never)
        return String(localized: "Band \(band.lowerBound.formatted(f))–\(band.upperBound.formatted(f)) \(unit.label)")
    }
}

/// How the plot is worked, from the toolbar's ? — every gesture with what it
/// does, so none has to be remembered.
struct SpecPlotHelp: View {
    private static let rows: [(LocalizedStringKey, LocalizedStringKey)] = [
        ("Scroll or pinch", "Zoom around the pointer"),
        ("Drag or swipe", "Move along the spectrum"),
        ("⌥-scroll", "Zoom the flux; Auto Flux gives it back"),
        ("⌘-drag, or Select Band", "Select a band, then Mark Band keeps it"),
        ("Click, with Mark Line", "Mark a line there"),
        ("Right-click", "Mark a line, or remove the mark under the pointer"),
        ("Double-click", "Show the whole spectrum"),
        ("Esc", "Clear the band, then go back to Move"),
        ("⌘+  ⌘−  ⌥⌘0", "Zoom in, zoom out, show it all"),
        ("The strip under the plot", "Drag its window to move it, an edge to resize it, elsewhere to draw a new one"),
        ("⌘Z", "Take back a mark added, renamed or removed"),
        ("Lines and z", "Lay known lines over the spectrum at a redshift; the cursor says how far from the nearest, in km/s"),
        ("Right-click a listed line", "Keep it as a mark of yours, named"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Working the plot").font(.headline)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 6) {
                ForEach(Array(Self.rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        Text(row.0).font(.callout.weight(.medium)).gridColumnAlignment(.trailing)
                        Text(row.1).font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 440)
    }

    /// What the flux menu says: its unit, or why it offers no other — a
    /// relative flux has no physical unit; a temperature is no flux (plan 64).
    static func flux(_ unit: FluxUnit?, convertible: Bool) -> String {
        if convertible { return String(localized: "The flux axis's unit") }
        if let unit, unit.isTemperature {
            return String(localized: "A temperature in \(unit.label): it is not shown as a flux, which would need the telescope's beam and efficiencies.")
        }
        return String(localized: "This flux is \(unit?.label ?? "relative"): it has no physical unit to be shown in another. A calibrated spectrum can be.")
    }
}

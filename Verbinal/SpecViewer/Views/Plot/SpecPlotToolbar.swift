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
struct SpecPlotToolbar: View {
    @Bindable var model: SpecViewerModel
    /// Keeps the band selected as a mark (plan 55 tier 1.4).
    var markBand: (() -> Void)?
    /// Opens Export: a figure or the data, whole or a stretch.
    var export: (() -> Void)?
    @State private var showingHelp = false

    /// On one line where it fits; else the controls wrap, the view's on a
    /// line of their own at the right — none is cut off or hidden.
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                leading(long: true)
                Spacer(minLength: 10)
                trailing
            }
            HStack(spacing: 10) {
                leading(long: false)
                Spacer(minLength: 10)
                trailing
            }
            VStack(alignment: .leading, spacing: 6) {
                FlowLayout(spacing: 10) { leading(long: false) }
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    trailing
                }
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    /// What is shown and what a drag does; the tools' long names when `long`.
    @ViewBuilder
    private func leading(long: Bool) -> some View {
        spectralMenu
        fluxMenu
        Toggle(isOn: $model.display.showUncertainty) { Text("±1σ") }
            .toggleStyle(.button)
            .disabled(!(model.selected?.spectrum?.hasUncertainty ?? false))
            .help(Text("Show the ±1σ band from the file's uncertainty"))
            .pointable("spec.uncertainty")
        separator
        linesMenu
        redshiftField
        separator
        toolPicker(long: long)
        if let band = model.display.band, let unit = model.shownSpectralUnit {
            separator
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
    }

    /// The view: its flux range, export, zoom, Fit and how to work it.
    @ViewBuilder
    private var trailing: some View {
        if model.display.yRange != nil {
            Button("Auto Flux") { model.display.yRange = nil }
                .fixedSize()
                .help(Text("The flux range chosen from what is in view (⌥-scroll zooms the flux)"))
                .pointable("spec.autoFlux")
        }
        if let export {
            Button(action: export) { Label("Export…", systemImage: "square.and.arrow.up") }
                .labelStyle(.iconOnly)
                .help(Text("Export a figure or the data — all of the spectrum, the view, the band selected or around a mark"))
                .accessibilityLabel(Text("Export…"))
                .pointable("spec.export", opens: "Export Spectrum")
        }
        HStack(spacing: 2) {
            Button { model.zoomOut() } label: { Image(systemName: "minus.magnifyingglass") }
                .disabled(!model.canZoomOut)
                .help(Text("Zoom out (⌘−)"))
                .accessibilityLabel(Text("Zoom Out"))
                .pointable("spec.zoomOut")
            Button { model.zoomIn() } label: { Image(systemName: "plus.magnifyingglass") }
                .help(Text("Zoom in (⌘+)"))
                .accessibilityLabel(Text("Zoom In"))
                .pointable("spec.zoomIn")
        }
        Button("Fit") { model.fit() }
            .fixedSize()
            .disabled(!model.canZoomOut && model.display.yRange == nil)
            .help(Text("Show the whole spectrum (⌥⌘0, or double-click the plot)"))
            .pointable("spec.fit")
        Button { showingHelp.toggle() } label: { Image(systemName: "questionmark.circle") }
            .buttonStyle(.borderless)
            .help(Text("How to work the plot"))
            .accessibilityLabel(Text("How to Work the Plot"))
            .uiPresented("How to Work the Plot", .popover, isPresented: $showingHelp)
            .popover(isPresented: $showingHelp, arrowEdge: .bottom) { SpecPlotHelp() }
            .pointable("spec.help", opens: "How to Work the Plot")
    }

    /// The line lists laid over the spectrum, and air or vacuum (plan 55 tier 1.2).
    private var linesMenu: some View {
        let shown = model.display.lineLists
        let fileMedium = model.selected?.spectrum?.medium
        return Menu {
            ForEach(SpectralLineLists.all) { list in
                Button {
                    if shown.contains(list.id) { model.display.lineLists.removeAll { $0 == list.id } }
                    else { model.display.lineLists.append(list.id) }
                } label: { check(shown.contains(list.id), list.localizedTitle) }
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
        .pointable("spec.lines")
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
        .help(Text("The redshift the line lists are drawn at: cz = \((model.display.redshift * 299_792.458).formatted(.number.precision(.fractionLength(0)))) km/s"))
        .pointable("spec.redshift")
    }

    private var separator: some View {
        Rectangle().fill(.separator).frame(width: 1, height: 16).accessibilityHidden(true)
    }

    /// What a drag on the plot does.
    private func toolPicker(long: Bool) -> some View {
        picker(long: long)
        .help(Text("What a drag on the plot does: move along the spectrum, select a band, or mark a line with a click (Esc goes back to Move)"))
        .pointable("spec.tool")
    }

    private func picker(long: Bool) -> some View {
        Picker(selection: $model.plotTool) {
            Text("Move").tag(SpecViewerModel.PlotTool.move)
            (long ? Text("Select Band") : Text("Band")).tag(SpecViewerModel.PlotTool.band)
            (long ? Text("Mark Line") : Text("Line")).tag(SpecViewerModel.PlotTool.line)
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
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VerbinalKit

/// Spec Viewer's Export (plan 55 tier 1.4), as the FITS and Cube viewers'
/// sheets: what to export — a figure or the data — and of what: the whole
/// spectrum, the view on screen, the band selected, or around the mark
/// picked out. A figure is previewed — over a checkerboard when its
/// background is transparent, so what shows through is seen — and saved as
/// PNG or PDF; the data as ECSV (astropy) or CSV, in the units shown or the
/// file's, with a look at what is written.
struct SpecExportView: View {
    let model: SpecViewerModel
    /// The marks shown on the plot (the filter's), and the one picked out.
    let marks: [Mark]
    let selectedMark: String?
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Self.keys.theme) private var themeRaw = FITSExportStyle.Theme.light.rawValue
    @AppStorage(Self.keys.font) private var fontRaw = FITSExportStyle.FontKind.sans.rawValue
    @AppStorage(Self.keys.scale) private var scale = 1.0
    @AppStorage(Self.keys.annotate) private var annotate = true
    @AppStorage(Self.keys.transparent) private var transparent = false
    @AppStorage(Self.keys.textColor) private var textColorRaw = FITSExportStyle.TextColor.auto.rawValue
    @AppStorage(Self.keys.marks) private var showMarks = true
    @AppStorage(Self.whatKey) private var whatRaw = SpecExportRequest.What.figure.rawValue
    @AppStorage(Self.formatKey) private var formatRaw = SpectrumTable.Format.ecsv.rawValue
    @AppStorage(Self.asFileKey) private var asFile = false
    @State private var region = SpecExportRegion.whole
    @State private var previewImage: NSImage?
    @State private var tablePreview = ""
    /// Why it cannot be exported, or the last save's outcome.
    @State private var message: String?

    /// Spec Viewer's own figure choices, in the style the FITS viewer's sheet uses.
    static let keys = FITSExportStyle.Keys(prefix: "specExport")
    static let whatKey = "specExport.what"
    static let formatKey = "specExport.format"
    static let asFileKey = "specExport.asFile"

    private var style: FITSExportStyle {
        FITSExportStyle(theme: FITSExportStyle.Theme(rawValue: themeRaw) ?? .light,
                        font: FITSExportStyle.FontKind(rawValue: fontRaw) ?? .sans,
                        scale: scale, annotate: annotate, transparent: transparent,
                        textColor: FITSExportStyle.TextColor(rawValue: textColorRaw) ?? .auto, marks: showMarks)
    }

    private var isFigure: Bool { whatRaw == SpecExportRequest.What.figure.rawValue }
    private var format: SpectrumTable.Format { SpectrumTable.Format(rawValue: formatRaw) ?? .ecsv }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Export Spectrum").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }
            }
            Picker("Export", selection: $whatRaw) {
                Text("Figure").tag(SpecExportRequest.What.figure.rawValue)
                Text("Data").tag(SpecExportRequest.What.data.rawValue)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .pointable("spec.export.what")
            regionPicker
            if isFigure { figureControls } else { dataControls }
            if let message {
                Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(width: 580)
        .onAppear { region = initialRegion; refresh() }
        .onChange(of: style) { refresh() }
        .onChange(of: region) { refresh() }
        .onChange(of: whatRaw) { refresh() }
        .onChange(of: formatRaw) { refresh() }
        .onChange(of: asFile) { refresh() }
    }

    // MARK: - What of it

    /// The band when one is selected, else the mark picked out, else the
    /// view when zoomed in, else all of it — what the person was looking at.
    private var initialRegion: SpecExportRegion {
        if model.display.band != nil { return .band }
        if let selectedMark { return .mark(selectedMark) }
        return model.display.xRange == nil ? .whole : .view
    }

    private var regionPicker: some View {
        Picker("Region", selection: $region) {
            Text("Whole spectrum").tag(SpecExportRegion.whole)
            if let range = model.display.xRange {
                Text("View on screen, \(stretch(range))").tag(SpecExportRegion.view)
            }
            if let band = model.display.band {
                Text("Selected band, \(stretch(band))").tag(SpecExportRegion.band)
            }
            if let selectedMark, let mark = marks.first(where: { $0.id == selectedMark }) {
                Text("Around \(MarkSummary.title(mark))").tag(SpecExportRegion.mark(selectedMark))
            }
        }
        .pointable("spec.export.region")
    }

    private func stretch(_ range: ClosedRange<Double>) -> String {
        let f = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...6)).grouping(.never)
        return "\(range.lowerBound.formatted(f))–\(range.upperBound.formatted(f)) \(model.shownSpectralUnit?.label ?? "")"
    }

    // MARK: - A figure

    @ViewBuilder
    private var figureControls: some View {
        Group {
            if let previewImage {
                Image(nsImage: previewImage).resizable().scaledToFit()
                    .background { if transparent { Checkerboard() } }
                    .padding(6)
            } else {
                Text("Nothing to draw.").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 250)
        .background(Color(white: 0.15))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
        Picker("Theme", selection: $themeRaw) {
            Text("Journal light").tag(FITSExportStyle.Theme.light.rawValue)
            Text("Cockpit dark").tag(FITSExportStyle.Theme.dark.rawValue)
        }.pickerStyle(.segmented)
        Picker("Font", selection: $fontRaw) {
            Text("Sans").tag(FITSExportStyle.FontKind.sans.rawValue)
            Text("Mono").tag(FITSExportStyle.FontKind.mono.rawValue)
            Text("Serif").tag(FITSExportStyle.FontKind.serif.rawValue)
        }.pickerStyle(.segmented)
        Picker("Text color", selection: $textColorRaw) {
            Text("Auto").tag(FITSExportStyle.TextColor.auto.rawValue)
            Text("White").tag(FITSExportStyle.TextColor.white.rawValue)
            Text("Black").tag(FITSExportStyle.TextColor.black.rawValue)
            Text("Cyan").tag(FITSExportStyle.TextColor.cyan.rawValue)
            Text("Amber").tag(FITSExportStyle.TextColor.amber.rawValue)
        }.pickerStyle(.segmented)
        HStack {
            Text("Text scale").font(.callout)
            Slider(value: $scale, in: 0.75...1.5)
            Text(String(format: "%.2f×", scale)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }
        HStack(spacing: 16) {
            Toggle("Annotations (header + legend)", isOn: $annotate)
            Toggle("Marks", isOn: $showMarks).disabled(marks.isEmpty)
            Toggle("Transparent background", isOn: $transparent)
        }
        if transparent {
            Text("The page shows through: Journal light's dark ink is for a light page, Cockpit dark's light ink for a dark one.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        HStack(spacing: 10) {
            Button("PNG 2×") { saveFigure(.png, scale: 2) }.pointable("spec.export.png2")
            Button("PNG 4×") { saveFigure(.png, scale: 4) }.pointable("spec.export.png4")
            Button("PDF…") { saveFigure(.pdf, scale: 1) }.pointable("spec.export.pdf")
            Spacer()
        }
        .buttonStyle(.borderedProminent)
        .disabled(previewImage == nil)
    }

    private func figure() throws(SpecExportProblem) -> SpecFigure {
        let range = try SpecExport.range(region, model: model, marks: marks)
        return try SpecFigure.make(model: model, range: range, marks: marks, style: style)
    }

    private func saveFigure(_ kind: FigureFile.Format, scale: CGFloat) {
        guard let source = model.selected, let unit = model.shownSpectralUnit else { return }
        do {
            let range = try SpecExport.range(region, model: model, marks: marks)
            let plate = try figure()
            switch FigureFile.save(plate, as: kind, scale: scale, name: SpecExport.baseName(source, range: range, unit: unit)) {
            case .success(let url)?: message = String(localized: "Saved \(url.lastPathComponent)")
            case .failure(let error)?: message = String(localized: "Could not save the figure: \(error.localizedDescription)")
            case nil: break
            }
        } catch {
            message = error.message
        }
    }

    // MARK: - The data

    @ViewBuilder
    private var dataControls: some View {
        Picker("Format", selection: $formatRaw) {
            Text("ECSV — astropy reads its units").tag(SpectrumTable.Format.ecsv.rawValue)
            Text("CSV").tag(SpectrumTable.Format.csv.rawValue)
        }
        .pointable("spec.export.format")
        Picker("Units", selection: $asFile) {
            Text("As shown, \(unitsText(shown: true))").tag(false)
            Text("As the file, \(unitsText(shown: false))").tag(true)
        }
        .pointable("spec.export.units")
        ScrollView([.vertical, .horizontal]) {
            Text(tablePreview.isEmpty ? " " : tablePreview)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
        }
        .frame(height: 200)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
        HStack {
            Button("Save…") { saveTable() }
                .buttonStyle(.borderedProminent)
                .disabled(tablePreview.isEmpty)
                .pointable("spec.export.saveData", opens: "Save Spectrum")
            Spacer()
        }
    }

    private func unitsText(shown: Bool) -> String {
        let spectrum = model.selected?.spectrum
        let spectral = shown ? model.shownSpectralUnit : spectrum?.spectralUnit
        let flux = shown ? model.shownFluxUnit : spectrum?.fluxUnit
        return [spectral?.label, flux?.label].compactMap { $0 }.joined(separator: ", ")
    }

    private func table() throws(SpecExportProblem) -> (text: String, name: String, points: Int) {
        try SpecExport.table(region, model: model, marks: marks, format: format, asFile: asFile)
    }

    private func saveTable() {
        do {
            let made = try table()
            let panel = NSSavePanel()
            panel.allowedContentTypes = [format == .csv ? .commaSeparatedText : UTType(filenameExtension: "ecsv") ?? .plainText]
            panel.nameFieldStringValue = "\(made.name).\(format.rawValue)"
            guard UIPresentations.shared.runModal(panel, "Save Spectrum") == .OK, let url = panel.url else { return }
            try SpecExport.write(made.text, to: url)
            message = String(localized: "Saved \(url.lastPathComponent): \(made.points) points")
        } catch let problem as SpecExportProblem {
            message = problem.message
        } catch {
            message = String(localized: "Could not save the spectrum: \(error.localizedDescription)")
        }
    }

    // MARK: - Showing what will be written

    private func refresh() {
        message = nil
        do {
            if isFigure {
                let renderer = ImageRenderer(content: try figure())
                renderer.scale = 1
                previewImage = renderer.nsImage
            } else {
                let made = try table()
                let lines = made.text.split(separator: "\n", omittingEmptySubsequences: false)
                tablePreview = lines.prefix(24).joined(separator: "\n") + (lines.count > 25 ? "\n…" : "")
                message = String(localized: "\(made.points) points")
            }
        } catch {
            previewImage = nil
            tablePreview = ""
            message = error.message
        }
    }
}

extension SpecExport {
    /// Writes a table — recorded as a change, whoever exports it, and sent
    /// to the person's storage with their other results when they keep them there.
    @MainActor
    static func write(_ text: String, to url: URL, changes: ChangeLog = .shared) throws {
        let what = "a spectrum to \(url.lastPathComponent)"
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            changes.done("export_spectrum", what)
            ResultDestination.shared.kept(url, area: .spectra)
        } catch {
            changes.failed("export_spectrum", what, because: error.localizedDescription)
            throw error
        }
    }
}

/// What shows through a transparent figure, as image editors draw it.
private struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let side: CGFloat = 8
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.93)))
            for row in 0..<Int((size.height / side).rounded(.up)) {
                for column in 0..<Int((size.width / side).rounded(.up)) where (row + column).isMultiple(of: 2) {
                    context.fill(Path(CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side)),
                                 with: .color(Color(white: 0.78)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

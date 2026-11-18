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
    @Environment(\.controlIDPrefix) private var idPrefix
    let model: SpecViewerModel
    /// The marks shown on the plot (the filter's), and the one picked out.
    let marks: [Mark]
    let selectedMark: String?
    @Environment(\.dismiss) private var dismiss
    /// Spec Viewer's own figure choices, kept as they change.
    @State private var style = FigureStyle.stored(keys: .spec)
    @AppStorage(Self.whatKey) private var whatRaw = SpecExportRequest.What.figure.rawValue
    @AppStorage(Self.formatKey) private var formatRaw = SpectrumTable.Format.ecsv.rawValue
    @AppStorage(Self.asFileKey) private var asFile = false
    @State private var region = SpecExportRegion.whole
    @State private var previewImage: NSImage?
    @State private var tablePreview = ""
    /// Why it cannot be exported, or the last save's outcome.
    @State private var message: String?

    static let whatKey = "specExport.what"
    static let formatKey = "specExport.format"
    static let asFileKey = "specExport.asFile"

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
            .pointable("\(idPrefix).export.what")
            regionPicker
            if isFigure { figureControls } else { dataControls }
            if let message {
                Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20)
        .frame(width: 580)
        .onAppear { region = initialRegion; refresh() }
        .onChange(of: style) { style.store(keys: .spec); refresh() }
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
        .pointable("\(idPrefix).export.region")
    }

    private func stretch(_ range: ClosedRange<Double>) -> String {
        let f = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...6)).grouping(.never)
        return "\(range.lowerBound.formatted(f))–\(range.upperBound.formatted(f)) \(model.shownSpectralUnit?.label ?? "")"
    }

    // MARK: - A figure

    @ViewBuilder
    private var figureControls: some View {
        FigurePreview(image: previewImage, transparent: style.transparent, empty: "Nothing to draw.")
        FigureStyleControls(style: $style, hasMarks: !marks.isEmpty)
        FigureSaveButtons { saveFigure($0, scale: $1) }
            .disabled(previewImage == nil)
    }

    private func figure() throws(SpecExportProblem) -> SpecFigure {
        try SpecFigure.make(model: model, region: region, marks: marks, style: style)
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
        .pointable("\(idPrefix).export.format")
        Picker("Units", selection: $asFile) {
            Text("As shown, \(unitsText(shown: true))").tag(false)
            Text("As the file, \(unitsText(shown: false))").tag(true)
        }
        .pointable("\(idPrefix).export.units")
        if model.display.smoothing != .none {
            Text("The data are written as read, not smoothed as the plot is.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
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
                .pointable("\(idPrefix).export.saveData", opens: "Save Spectrum")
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
    /// A table written for a tool: to Downloads, under a name with the date
    /// and time, as `FigureExport` writes a figure.
    @MainActor
    static func toDownloads(_ text: String, stem: String, format: SpectrumTable.Format) throws -> URL {
        let dest = DownloadsFolder.timestampedURL(stem: stem, ext: format.rawValue)
        try write(text, to: dest)
        return dest
    }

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

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VerbinalKit

/// A result's Export (plan 55 2.9.3b), as Spec Viewer's own: a figure —
/// data, model and residuals with what made them, previewed, in the figure
/// style every viewer has — or the values, ECSV with the run's provenance
/// or CSV, previewed. Into the run's project (`products/`, in the person's
/// storage first), or onto this Mac where they choose.
struct AnalysisExportView: View {
    @Environment(AppState.self) private var appState
    let run: AnalysisRun
    let descriptor: AnalysisDescriptor
    let close: () -> Void
    @State private var style = FigureStyle.stored(keys: .analysis)
    @AppStorage("analysisExport.what") private var whatRaw = AnalysisExportRequest.What.figure.rawValue
    @AppStorage("analysisExport.format") private var formatRaw = "ecsv"
    @State private var destination = AnalysisExportRequest.Destination.project
    @State private var previewImage: NSImage?
    @State private var tablePreview = ""
    @State private var message: String?
    @State private var saving = false

    private var what: AnalysisExportRequest.What { AnalysisExportRequest.What(rawValue: whatRaw) ?? .figure }
    private var place: AnalysisRunPlace? { appState.place(of: run) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Export Result").font(.title2.bold())
                Spacer()
                Button("Done", action: close)
            }
            Picker("Export", selection: $whatRaw) {
                Text("Figure").tag(AnalysisExportRequest.What.figure.rawValue)
                Text("Values").tag(AnalysisExportRequest.What.values.rawValue)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .pointable("analysisExport.what")
            destinationPicker
            if what == .figure { figureControls } else { valuesControls }
            if let message {
                Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(20)
        .frame(width: 600)
        .onAppear {
            if place == nil { destination = .mac }
            refresh()
        }
        .onChange(of: style) { style.store(keys: .analysis); refresh() }
        .onChange(of: whatRaw) { refresh() }
        .onChange(of: formatRaw) { refresh() }
    }

    // MARK: - Where

    private var destinationPicker: some View {
        Picker("Save to", selection: $destination) {
            switch place {
            case .storage(let project)?:
                Text("The project, in your CANFAR storage (\(project)/products)").tag(AnalysisExportRequest.Destination.project)
            case .mac?:
                Text("The project, on this Mac (products)").tag(AnalysisExportRequest.Destination.project)
            case nil:
                EmptyView()
            }
            Text("A place on this Mac…").tag(AnalysisExportRequest.Destination.mac)
        }
        .pointable("analysisExport.destination")
    }

    // MARK: - A figure

    @ViewBuilder
    private var figureControls: some View {
        FigurePreview(image: previewImage, transparent: style.transparent, empty: "Nothing to draw.")
        FigureStyleControls(style: $style, hasMarks: false)
        FigureSaveButtons { format, scale in save(format.rawValue, scale: scale) }
            .disabled(previewImage == nil || saving)
    }

    // MARK: - The values

    @ViewBuilder
    private var valuesControls: some View {
        Picker("Format", selection: $formatRaw) {
            Text("ECSV — astropy reads it, with the run's provenance").tag("ecsv")
            Text("CSV").tag("csv")
        }
        .pointable("analysisExport.format")
        ScrollView([.vertical, .horizontal]) {
            Text(tablePreview.isEmpty ? " " : tablePreview)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
        }
        .frame(height: 220)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
        HStack {
            Button(destination == .mac ? "Save…" : "Save") { save(formatRaw, scale: 1) }
                .buttonStyle(.borderedProminent)
                .disabled(tablePreview.isEmpty || saving)
                .pointable("analysisExport.saveValues", opens: "Save Values")
            Spacer()
        }
    }

    // MARK: - Saving

    private func save(_ format: String, scale: CGFloat) {
        let name = AnalysisExport.fileName(run, what, format: format)
        if destination == .mac, what == .figure {
            // As Spec Viewer's own Export: the save panel straight from the button.
            let figure = AnalysisFigure(run: run, descriptor: descriptor, style: style)
            switch FigureFile.save(figure, as: FigureFile.Format(rawValue: format) ?? .png, scale: scale,
                                   name: (name as NSString).deletingPathExtension) {
            case .success(let url)?: message = String(localized: "Saved \(url.lastPathComponent)")
            case .failure(let error)?: message = String(localized: "Could not save the figure: \(error.localizedDescription)")
            case nil: break
            }
            return
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                if destination == .project {
                    let data = try AnalysisExport.data(run, descriptor, what: what, format: format, scale: scale, style: style)
                    let at = try await appState.keepInProject(data, named: name, of: run)
                    message = String(localized: "Saved \(name), at \(at)")
                } else {
                    try await saveValues(format, name: name)
                }
            } catch {
                message = Problem(error).message
            }
        }
    }

    private func saveValues(_ format: String, name: String) async throws {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format == "csv" ? .commaSeparatedText : UTType(filenameExtension: "ecsv") ?? .plainText]
        panel.nameFieldStringValue = name
        guard await UIPresentations.shared.runModal(panel, "Save Values") == .OK, let url = panel.url else { return }
        let data = try AnalysisExport.data(run, descriptor, what: .values, format: format, scale: 1, style: style)
        let what = "\(name) of the run \(run.id) to \(url.lastPathComponent)"
        do {
            try data.write(to: url, options: .atomic)
            ChangeLog.shared.done("export_analysis_run", what)
            ResultDestination.shared.kept(url, area: .spectra)
        } catch {
            ChangeLog.shared.failed("export_analysis_run", what, because: error.localizedDescription)
            throw error
        }
        message = String(localized: "Saved \(url.lastPathComponent)")
    }

    // MARK: - Showing what will be written

    private func refresh() {
        message = nil
        switch what {
        case .figure:
            let renderer = ImageRenderer(content: AnalysisFigure(run: run, descriptor: descriptor, style: style))
            renderer.scale = 1
            previewImage = renderer.nsImage
        case .values:
            let text = AnalysisResultTable.values(run, descriptor, format: AnalysisResultTable.Format(rawValue: formatRaw) ?? .ecsv)
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            tablePreview = lines.prefix(30).joined(separator: "\n") + (lines.count > 31 ? "\n…" : "")
        }
    }
}

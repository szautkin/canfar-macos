// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import SwiftUI
import VerbinalKit

/// Export sheet — region, style controls, a live preview, and PNG/PDF
/// output. The FITS twin of `CubeExportView` (same layout, same
/// persisted-style idiom, `fitsExport.*` keys).
struct FITSExportView: View {
    let model: FITSViewerModel
    /// The image's marks, drawn on the figure.
    var marks: [Mark] = []
    /// The region the sheet opens on.
    var initialRegion: FITSFigureRegion = .image
    @Environment(\.dismiss) private var dismiss
    /// The FITS viewer's own choices, kept as they change.
    @State private var style = FigureStyle.stored(keys: .fits)
    @State private var region: FITSFigureRegion = .image
    @State private var previewImage: NSImage?
    /// Why the figure cannot be made, or the last save's outcome.
    @State private var message: String?

    /// The figure of the chosen region, or why there is none.
    private var figure: Result<FITSFigure, FITSFigureProblem> {
        Result { () throws(FITSFigureProblem) in try model.figure(region, marks: marks) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Export Figure").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }
            }

            // What of it, then how it looks: the order of every export sheet.
            Picker("Region", selection: $region) {
                Text("Whole image").tag(FITSFigureRegion.image)
                Text("View on screen").tag(FITSFigureRegion.view)
                if case .mark(let id) = initialRegion, let mark = marks.first(where: { $0.id == id }) {
                    Text("Around \(MarkSummary.title(mark))").tag(initialRegion)
                }
                if let size = initialRegion.boxSize {
                    Text("Selected area, \(size.width) × \(size.height) pixels").tag(initialRegion)
                }
            }
            preview
            FigureStyleControls(style: $style, hasMarks: !marks.isEmpty)
            FigureSaveButtons { save($0, scale: $1) }
                .disabled(previewImage == nil)

            if let message {
                Text(message).font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(width: 560)
        // A change of region draws the preview itself: once, not twice.
        .onAppear { if region == initialRegion { rebuildPreview() } else { region = initialRegion } }
        .onChange(of: style) { style.store(keys: .fits); rebuildPreview() }
        .onChange(of: region) { rebuildPreview() }
    }

    private var preview: some View {
        FigurePreview(image: previewImage, transparent: style.transparent, empty: "Open a FITS image to export.")
    }

    private func rebuildPreview() {
        switch figure {
        case .success(let figure):
            message = nil
            let renderer = ImageRenderer(content: FITSExportPlate.make(model: model, figure: figure, style: style))
            renderer.scale = 1
            previewImage = renderer.nsImage
        case .failure(let problem):
            previewImage = nil
            message = problem.message
        }
    }

    private func save(_ format: FigureFile.Format, scale: CGFloat) {
        guard case .success(let figure) = figure else { return }
        let plate = FITSExportPlate.make(model: model, figure: figure, style: style)
        switch FigureFile.save(plate, as: format, scale: scale, name: FITSExportPlate.baseName(for: model)) {
        case .success(let url)?:
            message = String(localized: "Saved \(url.lastPathComponent)")
        case .failure(let error)?:
            message = String(localized: "Could not save the figure: \(error.localizedDescription)")
        case nil:
            break
        }
    }
}

/// Headless figure export for the `export_fits_figure` agent tool — the
/// sheet's output with no sheet and no save panel, in the sheet's last
/// style unless the request says otherwise. Returns the file written (in
/// ~/Downloads).
@MainActor
func exportFITSFigureHeadless(model: FITSViewerModel, request: FITSFigureRequest, marks: [Mark]) throws -> URL {
    // A table's spectrum is its own figure (plan 19 F1, QA N13: "No rendered
    // FITS image is open"); what only an image has is refused, saying so.
    if let table = model.table {
        guard let spectrum = table.spectrum else {
            throw FITSFigureProblem(kind: .spectrum, message: String(localized: "This table holds no spectrum to draw"))
        }
        guard request.region == .view || request.region == .image else {
            throw FITSFigureProblem(kind: .spectrum, message: String(localized: "A spectrum is drawn whole — region is for images; leave it out"))
        }
        guard request.marks != true else {
            throw FITSFigureProblem(kind: .spectrum, message: String(localized: "A spectrum has no marks — leave marks out"))
        }
        let style = FigureStyle.stored(keys: .fits).overridden(dark: request.dark)
        let figure = FITSSpectrumFigure(spectrum: spectrum, caption: model.figureCaption, dark: style.theme == .dark)
        return try FigureExport.toDownloads(figure, stem: model.figureCaption.baseName, format: request.format, scale: request.scale)
    }
    let figure = try model.figure(request.region, marks: marks)
    let style = FigureStyle.stored(keys: .fits).overridden(marks: request.marks, annotate: request.annotate, dark: request.dark)
    let plate = FITSExportPlate.make(model: model, figure: figure, style: style)
    return try FigureExport.toDownloads(plate, stem: FITSExportPlate.baseName(for: model), format: request.format, scale: request.scale)
}

/// Publication figure plate: header (object / instrument / file / date),
/// the rendered image, and a legend (colorbar + stretch + cuts + WCS +
/// dimensions).
private struct FITSExportPlate: View {
    let title: String
    let subtitle: String
    let fileName: String
    let date: String
    let figure: FITSFigure
    let stops: [Color]
    let style: FigureStyle
    /// Where the image came from, in one line (plan 56).
    let source: String?

    /// Assemble the plate from the live model (main-actor reads happen
    /// here, once, so the View itself stays a value snapshot).
    @MainActor
    static func make(model: FITSViewerModel, figure: FITSFigure, style: FigureStyle) -> FITSExportPlate {
        let caption = model.figureCaption
        return FITSExportPlate(
            title: caption.title,
            subtitle: caption.subtitle,
            fileName: caption.fileName,
            date: FigureAttribution.made(),
            figure: figure,
            stops: colormapPreviewStops(model.renderParams.colormap),
            style: style,
            source: ObservationSource.of(caption.fileURL, program: caption.program)?.line)
    }

    @MainActor
    static func baseName(for model: FITSViewerModel) -> String {
        model.figureCaption.baseName
    }

    var body: some View {
        FigurePlate(title: title, lines: subtitle.isEmpty ? [] : [subtitle], file: fileName, made: date,
                    legend: figure.legend, source: source, ink: style.ink, annotate: style.annotate, width: 760) {
            Image(decorative: figure.content, scale: 1)
                .resizable()
                .scaledToFit()
                .overlay {
                    if style.marks, !figure.marks.isEmpty {
                        GeometryReader { geo in
                            if let projection = figure.markProjection(width: geo.size.width) {
                                MarkOverlay(marks: figure.marks, selectedID: nil, projection: projection, showsGrips: false, keepsLabelsInside: true)
                            }
                        }
                    }
                }
                .fontDesign(style.font.design)
                .padding(style.annotate ? 14 : 0)
        } bar: {
            LinearGradient(colors: stops, startPoint: .leading, endPoint: .trailing)
                .frame(width: 160, height: 10)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(style.theme.line))
        }
    }
}

#endif

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit
#if os(macOS)
import AppKit
#endif

// The Cube Viewer's figure export — its style, its sheet and its plate —
// apart from the panel that opens it (2026-10-16: the panel's file had
// grown past its budget).

#if os(macOS)
extension FigureStyle.Theme {
    /// `background` as the linear RGBA the Metal snapshot expects — defined
    /// here so the plate and the GPU background can't drift apart.
    var backgroundRGBA: SIMD4<Float> { self == .dark ? SIMD4(0.05, 0.05, 0.05, 1) : SIMD4(1, 1, 1, 1) }
}

/// Export sheet — style controls, a live preview, and PNG/PDF output.
struct CubeExportView: View {
    let model: CubeViewerModel
    /// The cube's marks, drawn on the figure.
    var marks: [Mark] = []
    @Environment(\.dismiss) private var dismiss
    /// The Cube Viewer's own choices, kept as they change.
    @State private var style = FigureStyle.stored(keys: .cube)
    /// The view as it was captured: the picture, its axes, marks and words.
    @State private var shot: CubeFigureShot?
    @State private var previewImage: NSImage?
    /// The last save's outcome.
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Export Figure").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }
            }

            preview

            FigureStyleControls(style: $style, hasMarks: !marks.isEmpty)
            FigureSaveButtons { save($0, scale: $1) }
                .disabled(shot == nil)

            if let message {
                Text(message).font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(width: 560)
        .onAppear { shot = currentShot(); rebuildPreview() }
        .onChange(of: style) { old, new in
            new.store(keys: .cube)
            // The volume's snapshot has the theme's background, or none.
            if old.theme != new.theme || old.transparent != new.transparent { shot = currentShot() }
            rebuildPreview()
        }
    }

    private var preview: some View {
        FigurePreview(image: previewImage, transparent: style.transparent, empty: "Open a cube and choose Slice or Volume to export.")
    }

    /// Render the plate to an image for an accurate preview (recomputed on change).
    private func rebuildPreview() {
        guard let shot else { previewImage = nil; return }
        let renderer = ImageRenderer(content: CubeExportPlate(shot: shot, marks: marks, style: style))
        renderer.scale = 1
        previewImage = renderer.nsImage
    }

    private func currentShot() -> CubeFigureShot? {
        CubeFigureShot(model: model, style: style)
    }

    private func save(_ format: FigureFile.Format, scale: CGFloat) {
        guard let shot else { return }
        let plate = CubeExportPlate(shot: shot, marks: marks, style: style)
        switch FigureFile.save(plate, as: format, scale: scale, name: shot.fileName) {
        case .success(let url)?:
            message = String(localized: "Saved \(url.lastPathComponent)")
        case .failure(let error)?:
            message = String(localized: "Could not save the figure: \(error.localizedDescription)")
        case nil:
            break
        }
    }
}

/// What a figure shows of the viewer, taken at one moment: playback, the
/// orbit and an assistant move on while the sheet is open.
@MainActor
private struct CubeFigureShot {
    let content: CGImage
    let metadata: CubeFigureMetadata
    let date: String
    let fileName: String
    let stops: [Color]
    let isSlice: Bool
    /// The volume's axis captions; nil on a slice.
    let axes: (labels: CubeAxisLabels, geometry: CubeVolumeGeometry)?
    let marks: (CGSize) -> MarkProjection?

    init?(model: CubeViewerModel, style: FigureStyle) {
        guard let content = model.figureContent(style: style) else { return nil }
        self.content = content
        metadata = model.figureMetadata()
        date = FigureAttribution.made()
        fileName = model.figureBaseName
        stops = colormapPreviewStops(model.colormap)
        isSlice = model.viewMode == .slice
        axes = model.viewMode == .volume
            ? model.volumeGeometry.map { (CubeAxisLabels(model), $0) } : nil
        marks = model.figureMarks()
    }
}

extension CubeViewerModel {
    /// The picture a figure shows: the slice, or a volume snapshot on the
    /// style's background (none when transparent).
    func figureContent(style: FigureStyle) -> CGImage? {
        guard viewMode == .volume else { return sliceImage }
        let background: SIMD4<Float>? = style.transparent ? nil : style.theme.backgroundRGBA
        return volumeSnapshot?(CubeViewerConstants.exportWidth, CubeViewerConstants.exportHeight, background)
    }

    /// The figure file's name: the object and the channel or "volume".
    var figureBaseName: String {
        let base = objectName ?? "cube"
        return "\(base)_\(viewMode == .slice ? "ch\(channel + 1)" : "volume")"
    }
}

/// What an agent's `export_cube_figure` asks for. Style fields left out
/// are what the person last chose in the Export Figure sheet.
struct CubeFigureRequest: Codable, Sendable, Equatable {
    var scale: Double = 2
    var format: FigureFile.Format = .png
    var marks: Bool?

    init(scale: Double = 2, format: FigureFile.Format = .png, marks: Bool? = nil) {
        self.scale = scale
        self.format = format
        self.marks = marks
    }

    /// A proposal made before formats and marks held only `scale`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scale = try c.decodeIfPresent(Double.self, forKey: .scale) ?? 2
        format = try c.decodeIfPresent(FigureFile.Format.self, forKey: .format) ?? .png
        marks = try c.decodeIfPresent(Bool.self, forKey: .marks)
    }
}

/// Headless figure export for the `export_cube_figure` agent tool — the
/// sheet's output with no sheet and no save panel, in the sheet's last
/// style. Lives in this file because `CubeExportPlate` is deliberately
/// private to it. Returns the written file URL (in ~/Downloads).
@MainActor
func exportCubeFigureHeadless(model: CubeViewerModel, request: CubeFigureRequest, marks: [Mark]) throws -> URL {
    guard model.hasData else {
        throw ToolFailureReason.notOpen(
            "No cube is open in the Cube Viewer — call open_cube, then navigate_to(mode: cubeViewer).")
    }
    let style = FigureStyle.stored(keys: .cube).overridden(marks: request.marks)
    guard let shot = CubeFigureShot(model: model, style: style) else {
        throw ToolFailureReason.backendError(
            "No rendered image is available yet — call navigate_to(mode: cubeViewer) so the render lands, then retry export_cube_figure.")
    }
    let plate = CubeExportPlate(shot: shot, marks: marks, style: style)
    return try FigureExport.toDownloads(plate, stem: shot.fileName, format: request.format, scale: request.scale)
}

/// Publication figure plate: header (title / instrument / file / date), the
/// rendered image, and a legend (colorbar + WCS ranges + dimensions + NaN + mode).
private struct CubeExportPlate: View {
    let shot: CubeFigureShot
    let marks: [Mark]
    let style: FigureStyle

    private var metadata: CubeFigureMetadata { shot.metadata }

    var body: some View {
        FigurePlate(title: metadata.title, lines: [metadata.instrument, "\(metadata.channelLabel)   \(metadata.spectral)"].filter { !$0.isEmpty },
                    file: metadata.fileName, made: shot.date, legend: legend, source: metadata.source, ink: style.ink,
                    annotate: style.annotate, width: 1000) {
            Image(decorative: shot.content, scale: 1)
                // A slice's pixels stay square and sharp, as on screen.
                .interpolation(shot.isSlice ? .none : .high)
                .resizable()
                .scaledToFit()
                .overlay {
                    if let axes = shot.axes {
                        CubeAxisCaptionLayer(labels: axes.labels) {
                            axes.geometry.camera(for: $0, distanceScale: CubeViewerConstants.exportDistanceScale)
                        }
                    }
                }
                .overlay {
                    if style.marks, !marks.isEmpty {
                        GeometryReader { geo in
                            if let projection = shot.marks(geo.size) {
                                MarkOverlay(marks: marks, selectedID: nil, projection: projection, showsGrips: false, keepsLabelsInside: true)
                            }
                        }
                    }
                }
                .padding(style.annotate ? 14 : 0)
        } bar: {
            HStack(spacing: 8) {
                Text(metadata.valueLo).monospacedDigit().foregroundStyle(style.textColor.main(style.theme))
                RoundedRectangle(cornerRadius: 2)
                    .fill(LinearGradient(colors: shot.stops, startPoint: .leading, endPoint: .trailing))
                    .frame(height: 12)
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(style.theme.line))
                Text(metadata.valueHi).monospacedDigit().foregroundStyle(style.textColor.main(style.theme))
                if !metadata.unit.isEmpty { Text(metadata.unit).foregroundStyle(style.textColor.secondary(style.theme)) }
                Text("· \(metadata.stretch) · \(metadata.colormap)").foregroundStyle(style.textColor.secondary(style.theme))
            }
            .font(style.ink.font(11))
        }
    }

    /// What the figure shows, as the plate's legend.
    private var legend: [(String, String)] {
        var entries = [(String(localized: "Dimensions"), metadata.dimensions)]
        if let ra = metadata.raRange { entries.append((metadata.lonLabel, ra)) }
        if let dec = metadata.decRange { entries.append((metadata.latLabel, dec)) }
        if !metadata.spectralRange.isEmpty { entries.append((String(localized: "Spectral"), metadata.spectralRange)) }
        entries.append(("NaN", metadata.nan))
        entries.append((String(localized: "Mode"), metadata.mode))
        return entries
    }
}

#endif

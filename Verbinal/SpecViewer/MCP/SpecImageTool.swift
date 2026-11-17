// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CoreGraphics
import Foundation
import MCPCore
import SwiftUI
import VerbinalKit

/// `get_spec_image` (plan 55 tier 1.6): the viewer picture tool, for Spec
/// Viewer — the plot as shown, drawn as its figures are: one drawing, not a
/// second to keep in step.
extension ViewerImageTool {
    static func spec(picture: @escaping @Sendable (Int) async throws -> ViewerPicture) -> Self {
        Self(definition: AIToolDefinition.withStaticSchema(
            name: "get_spec_image",
            description: "See what Spec Viewer shows: a picture of the selected spectrum over the stretch on screen, in the units shown, with its ±1σ band, marks, the line lists at z, the band selected, and — while the Analyses pane shows, as on screen — the result on show, named in the legend with its sources and run; an echelle's alternating colours are said to be its orders — drawn as its figures are, on their plate (object, instrument, file, where it came from), in the person's figure style on an opaque page. The caption gives the source, the units, the range shown, z, the line lists, the band and the marks. Read values with get_spectrum; change the view with set_spec_view. Capped to stay under the client's response limit.",
            schema: ViewerImageArgs.schema), picture: picture)
    }
}

extension AppState {
    func makeGetSpecImageTool() -> ViewerImageTool {
        ViewerImageTool.spec { [weak self] maxSide in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            return try await MainActor.run {
                let model = self.specViewer
                guard let source = model.selected else { throw ToolFailureReason.notOpen("No spectrum is open in Spec Viewer") }
                let marks = self.specMarks.list.shown
                // The person's look, always legible: an opaque page, its legend and marks.
                var style = FigureStyle.stored(keys: .spec)
                style.transparent = false
                style.annotate = true
                style.marks = true
                // What the screen shows: the band selected (plan 61 T3), and the result on show,
                // named in the legend (plan 59 2.7, plan 61 T2).
                let plate: SpecFigure
                do {
                    plate = try SpecFigure.make(model: model, region: .view, marks: marks, style: style,
                                                overlay: self.resultOverlay, keepsBand: true)
                } catch let problem as SpecExportProblem {
                    throw ToolFailureReason.notOpen(problem.message)
                }
                let renderer = ImageRenderer(content: plate)
                renderer.scale = 2
                guard let drawn = renderer.cgImage else { throw ToolFailureReason.backendError("Spec Viewer's plot could not be drawn") }
                let display = model.display
                var caption: [String: JSONValue] = [
                    "source": .string(source.title),
                    "file": .string(source.url.lastPathComponent),
                    "spectralUnit": .string(model.shownSpectralUnit?.label ?? ""),
                    "fluxUnit": .string(model.shownFluxUnit?.label ?? ""),
                    "redshift": .double(display.redshift),
                    "lineLists": .array(display.lineLists.map(JSONValue.string)),
                    "marks": .int(marks.count),
                    "sources": .int(model.sources.count),
                ]
                if let range = display.xRange { caption["range"] = .array([.double(range.lowerBound), .double(range.upperBound)]) }
                if let band = display.band { caption["band"] = .array([.double(band.lowerBound), .double(band.upperBound)]) }
                if let result = self.resultOverlay { caption["result"] = .string(result.label) }
                return ViewerPicture(image: AgentImageEncoding.fitting(drawn, maxSide: maxSide), caption: caption)
            }
        }
    }
}

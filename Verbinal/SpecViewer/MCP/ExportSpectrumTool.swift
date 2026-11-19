// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// `export_spectrum` — Spec Viewer's Export as a tool (plan 55 tier 1.4), as
/// `export_fits_figure` and `export_cube_figure` are the other viewers': a
/// figure (PNG, PDF) or the data (ECSV, CSV) of the selected source — all
/// of it, the view, the band selected, around a mark, or a stretch given —
/// written to Downloads once the person allows it.
struct ExportSpectrumTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite

    struct Args: Decodable, Sendable {
        var what: String?
        var region: String?
        var mark: String?
        var range: [Double]?
        var format: String?
        var scale: Double?
        var units: String?
        var marks: Bool?
        var dark: Bool?
        var annotate: Bool?
    }
    typealias Payload = SpecExportRequest

    /// `export_spectrum`'s, or its twin `export_analysis_spectrum`'s (plan 69 D3): its proposal's kind too.
    var definition = Self.specDefinition
    /// The screen whose selected source it exports, as its summary says it.
    var screen = SpecViewerModel.Names.specViewer.screen

    static let specDefinition = AIToolDefinition.withStaticSchema(
        name: "export_spectrum",
        description: "Export Spec Viewer's selected source (select another with set_spec_view `source`) as the Export sheet does, to the person's Downloads. `what`: \"figure\" (the default — the plot as the viewer draws it, its units, ±1σ band and marks, with the band selected and each mark's label, on an annotated plate in the style last chosen in Spec Viewer's Export sheet; `format` png or pdf, `scale` the PNG's multiplier 1–4, default 2; `marks`, `dark`, `annotate` override the style) or \"data\" (a table of the points: `format` ecsv — astropy reads its units and the header says where the spectrum came from — or csv; in the units shown, or the file's own with `units: \"file\"`). `region`: \"view\" (the default: what the plot shows, its zoom — all of it until zoomed), \"whole\", \"band\" (the band selected), \"mark\" (around the mark `mark`, by id: a band's width again on each side, ±0.5 % of a line's wavelength), or \"range\" (`range` [low, high] in the unit shown). Proposal-gated; once applied, the answer's `file` is the path it wrote.",
        schema: schema)

    static let schema = #"""
        {
          "type": "object",
          "properties": {
            "what": { "type": "string", "enum": ["figure", "data"] },
            "region": { "type": "string", "enum": ["whole", "view", "band", "mark", "range"] },
            "mark": { "type": "string", "description": "A mark's id, for region \"mark\" (list_spectrum_annotations)." },
            "range": { "type": "array", "items": { "type": "number" }, "minItems": 2, "maxItems": 2, "description": "For region \"range\", in the unit shown." },
            "format": { "type": "string", "enum": ["png", "pdf", "ecsv", "csv"], "description": "Default png for a figure, ecsv for data." },
            "scale": { "type": "number", "minimum": 1, "maximum": 4 },
            "units": { "type": "string", "enum": ["display", "file"], "description": "Data only. Default display." },
            "marks": { "type": "boolean" },
            "dark": { "type": "boolean" },
            "annotate": { "type": "boolean" }
          },
          "additionalProperties": false
        }
        """#

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        guard let what = SpecExportRequest.What(rawValue: args.what ?? "figure") else {
            throw ToolFailureReason.invalidArgument("what is figure or data")
        }
        let formats = what == .figure ? ["png", "pdf"] : ["ecsv", "csv"]
        let format = args.format?.lowercased() ?? formats[0]
        guard formats.contains(format) else {
            throw ToolFailureReason.invalidArgument("a \(what.rawValue) is \(formats.joined(separator: " or "))")
        }
        let scale = args.scale ?? 2
        guard (1...4).contains(scale) else { throw ToolFailureReason.invalidArgument("scale must be between 1 and 4") }
        guard ["display", "file"].contains(args.units ?? "display") else { throw ToolFailureReason.invalidArgument("units is display or file") }
        var request = SpecExportRequest(what: what, region: args.region ?? "view", mark: args.mark, range: args.range, format: format,
                                        scale: scale, asFile: args.units == "file", marks: args.marks, dark: args.dark,
                                        annotate: args.annotate)
        do { _ = try request.exportRegion() } catch { throw ToolFailureReason.invalidArgument(error.message) }
        request.format = format
        let of = switch request.region {
        case "whole": "the whole spectrum"
        case "view": "the spectrum as its plot shows it"
        case "band": "the band selected of the spectrum"
        case "mark": "the spectrum around its mark \(request.mark ?? "")"
        default: "a stretch of the spectrum"
        }
        return try ProposalPlan.encoding(
            kind: definition.name,
            summary: "Export \(of) in \(screen) as \(format.uppercased()) to Downloads",
            payload: request)
    }
}

/// The Export sheet's output with no sheet and no save panel, in the
/// style last chosen in Spec Viewer's sheet unless the request says otherwise; the file
/// written, in Downloads.
@MainActor
func exportSpectrumHeadless(model: SpecViewerModel, request: SpecExportRequest, marks: [Mark]) throws(SpecExportProblem) -> URL {
    guard let source = model.selected, let unit = model.shownSpectralUnit else {
        throw SpecExportProblem(message: "No spectrum is open in \(model.names.screen)")
    }
    let region = try request.exportRegion()
    switch request.what {
    case .figure:
        let format = FigureFile.Format(rawValue: request.format ?? "png") ?? .png
        let style = FigureStyle.stored(keys: .spec).overridden(marks: request.marks, annotate: request.annotate, dark: request.dark)
        let range = try SpecExport.range(region, model: model, marks: marks)
        let plate = try SpecFigure.make(model: model, region: region, marks: marks, style: style)
        do {
            return try FigureExport.toDownloads(plate, stem: SpecExport.baseName(source, range: range, unit: unit),
                                                format: format, scale: request.scale)
        } catch {
            throw SpecExportProblem(message: "Could not write the figure: \(error.localizedDescription)")
        }
    case .data:
        let format = SpectrumTable.Format(rawValue: request.format ?? "ecsv") ?? .ecsv
        let made = try SpecExport.table(region, model: model, marks: marks, format: format, asFile: request.asFile)
        do { return try SpecExport.toDownloads(made.text, stem: made.name, format: format) } catch {
            throw SpecExportProblem(message: "Could not write the spectrum: \(error.localizedDescription)")
        }
    }
}

extension AppState {
    /// What Spec Viewer's proposals do once the person allows them.
    func makeSpecViewerAppliers(activity: AgentActivityStore) -> [any ProposalApplier] {
        [makeExportApplier(kind: ExportSpectrumTool.specDefinition.name, activity: activity) { $0.specScreen }]
    }

    /// An export, of `screen`'s selected source, once the person allows it (plan 69: twins, one implementation).
    func makeExportApplier(kind: String, activity: AgentActivityStore,
                           _ screen: @escaping @MainActor (AppState) -> WorkspaceScreen) -> any ProposalApplier {
        ResultApplier<SpecExportRequest>(
            kind: kind,
            run: { [weak self] request in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                return try await MainActor.run {
                    let shown = screen(self)
                    do throws(SpecExportProblem) {
                        return try exportSpectrumHeadless(model: shown.workspace, request: request,
                                                          marks: self.marks(of: shown).list.shown).path
                    } catch {
                        throw ProposalApplyError.backendError(error.message)
                    }
                }
            },
            activity: activity)
    }
}

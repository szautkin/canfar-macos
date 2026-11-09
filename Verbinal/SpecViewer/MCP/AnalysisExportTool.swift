// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// `export_analysis_run` — a result's Export as a tool (plan 55 2.9.3b): a
/// run's figure or values, into its project's `products/` or to Downloads.
struct ExportAnalysisRunTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite

    struct Args: Decodable, Sendable {
        let run: String
        var what: String?
        var format: String?
        var scale: Double?
        var to: String?
        var dark: Bool?
        var annotate: Bool?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "export_analysis_run",
        description: "Export a run of the open Spec Viewer project (list_analysis_runs) as the result's Export sheet does. `what`: \"figure\" (the default — the data, the fitted model and the residuals on an annotated plate with the run's provenance and values, in the style last chosen in that sheet; `format` png or pdf, `scale` the PNG's multiplier 1–4, default 2; `dark`, `annotate` override the style) or \"values\" (each value with its σ and unit; `format` ecsv — with the run's provenance in its header — or csv). `to`: \"project\" (the default — the run's project, `products/<run>_figure.png` or `_values.ecsv`, in the person's CANFAR storage when the project is there) or \"mac\" (the person's Downloads). Proposal-gated; its kind is where it writes — adding to storage, or files on this Mac. Once applied, the answer's `file` says where it is.",
        schema: #"""
        {
          "type": "object",
          "required": ["run"],
          "properties": {
            "run": { "type": "string", "minLength": 1 },
            "what": { "type": "string", "enum": ["figure", "values"] },
            "format": { "type": "string", "enum": ["png", "pdf", "ecsv", "csv"], "description": "Default png for a figure, ecsv for values." },
            "scale": { "type": "number", "minimum": 1, "maximum": 4 },
            "to": { "type": "string", "enum": ["project", "mac"] },
            "dark": { "type": "boolean" },
            "annotate": { "type": "boolean" }
          },
          "additionalProperties": false
        }
        """#)

    /// Where the run is kept — `storage` or `mac` — or why it cannot be exported.
    let place: @Sendable (String) async throws -> String

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        guard let what = AnalysisExportRequest.What(rawValue: args.what ?? "figure") else {
            throw ToolFailureReason.invalidArgument("what is figure or values")
        }
        let format = args.format?.lowercased() ?? what.formats[0]
        guard what.formats.contains(format) else {
            throw ToolFailureReason.invalidArgument("\(what.rawValue) is \(what.formats.joined(separator: " or "))")
        }
        let scale = args.scale ?? 2
        guard (1...4).contains(scale) else { throw ToolFailureReason.invalidArgument("scale must be between 1 and 4") }
        guard let to = AnalysisExportRequest.Destination(rawValue: args.to ?? "project") else {
            throw ToolFailureReason.invalidArgument("to is project or mac")
        }
        let kept = try await place(args.run)
        let written = to == .mac ? "mac" : kept
        let request = AnalysisExportRequest(run: args.run, what: what, format: format, scale: scale, to: to, place: written,
                                            dark: args.dark, annotate: args.annotate)
        let into = to == .mac ? "to Downloads" : (kept == "storage" ? "into its project in your CANFAR storage" : "into its project on this Mac")
        return try ProposalPlan.encoding(
            kind: "export_analysis_run",
            summary: "Export the \(what.rawValue) of the run \(args.run) as \(format.uppercased()) \(into)",
            payload: request)
    }
}

extension AppState {
    /// Where the open project's run `id` is kept, for a proposal's kind.
    func analysisRunPlace(_ id: String) throws -> String {
        guard let open = specViewer.projects.open else {
            throw ToolFailureReason.notOpen("No project is open: a run is exported from the open one (list_spec_projects).")
        }
        guard open.project.runs.contains(where: { $0.id == id }) else {
            throw ToolFailureReason.invalidArgument("No run \(id) in the open project: list_analysis_runs lists them.")
        }
        return open.entry.place.rawValue
    }
}

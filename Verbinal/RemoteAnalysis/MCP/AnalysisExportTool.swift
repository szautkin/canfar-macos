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
        description: "Export a run of the project open in Remote Analysis (list_analysis_runs) as the result's Export sheet does. `what`: \"figure\" (the default — the data, the fitted model and the residuals on an annotated plate with the run's provenance and values, in the style last chosen in that sheet; `format` png or pdf, `scale` the PNG's multiplier 1–4, default 2; `dark`, `annotate` override the style) or \"values\" (each value with its σ and unit; `format` ecsv — with the run's provenance in its header — or csv). `to`: \"project\" (the default — the run's project, `products/<run>_figure.png` or `_values.ecsv`, in the person's CANFAR storage when the project is there) or \"mac\" (the person's Downloads). Proposal-gated; its kind is where it writes — adding to storage, or files on this Mac. Once applied, the answer's `file` says where it is.",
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
    /// Where the open project's run `id` is kept, for a proposal's kind; a failed
    /// run has nothing to export, and can still be deleted.
    func analysisRunPlace(_ id: String, toExport: Bool = true) throws -> String {
        guard let open = projectSession.projects.open else {
            throw ToolFailureReason.notOpen("No project is open: a run is exported from the open one (list_projects).")
        }
        guard let entry = open.project.runs.first(where: { $0.id == id }) else {
            throw ToolFailureReason.invalidArgument("No run \(id) in the open project: list_analysis_runs lists them.")
        }
        if toExport, entry.failure != nil {
            throw ToolFailureReason.invalidArgument("The run \(id) failed: it has no values or figure to export.")
        }
        return open.entry.place.rawValue
    }
}

/// `export_analysis_table` — Export All Runs as a tool (plan 55 2.9.3c).
struct ExportAnalysisTableTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite

    struct Args: Decodable, Sendable {
        let analysis: String
        var format: String?
        var to: String?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "export_analysis_table",
        description: "Every finished run of one analysis in the project open in Remote Analysis, one row each, oldest first (a failed run has no values to write) — the run, when it finished, its sources and band, every value it ran with, then each value with its σ and unit (`centre_1`, `centre_1_sigma`, `centre_1_unit`…) — as Export All Runs writes them: to compare lines or epochs. `format` ecsv (the default) or csv. `to`: \"project\" (the default — `products/<analysis>_runs.ecsv` in the project, in the person's CANFAR storage when it is there) or \"mac\" (Downloads). Proposal-gated; its kind is where it writes. Once applied, the answer's `file` says where it is.",
        schema: #"""
        {
          "type": "object",
          "required": ["analysis"],
          "properties": {
            "analysis": { "type": "string", "minLength": 1 },
            "format": { "type": "string", "enum": ["ecsv", "csv"] },
            "to": { "type": "string", "enum": ["project", "mac"] }
          },
          "additionalProperties": false
        }
        """#)

    /// Where the open project is kept — `storage` or `mac` — once it has runs of the analysis.
    let place: @Sendable (String) async throws -> String

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let format = args.format?.lowercased() ?? "ecsv"
        guard ["ecsv", "csv"].contains(format) else { throw ToolFailureReason.invalidArgument("format is ecsv or csv") }
        guard let to = AnalysisExportRequest.Destination(rawValue: args.to ?? "project") else {
            throw ToolFailureReason.invalidArgument("to is project or mac")
        }
        let kept = try await place(args.analysis)
        let request = AnalysisTableExportRequest(analysis: args.analysis, format: format, to: to, place: to == .mac ? "mac" : kept)
        let into = to == .mac ? "to Downloads" : (kept == "storage" ? "into the project in your CANFAR storage" : "into the project on this Mac")
        return try ProposalPlan.encoding(kind: "export_analysis_table",
                                         summary: "Export every finished run of \(args.analysis) as \(format.uppercased()) \(into)",
                                         payload: request)
    }
}

/// `delete_analysis_run` — Delete Run… as a tool (plan 55 2.9.3c): a run's
/// line, its folder and its products. Destructive: it waits for the person
/// unless they allow that kind.
struct DeleteAnalysisRunTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive

    struct Args: Decodable, Sendable {
        let run: String
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "delete_analysis_run",
        description: "Delete a run of the project open in Remote Analysis (list_analysis_runs): its line in the runs table, its folder (`runs/<id>/`: request, spectrum, result, record) and its products (`products/<id>_*`, the recipe's and those exported from it) — from the person's CANFAR storage, or this Mac, wherever the project is. It cannot be undone. Proposal-gated; its kind is a removal from where it is, which waits for the person unless they allow it.",
        schema: #"""
        {
          "type": "object",
          "required": ["run"],
          "properties": { "run": { "type": "string", "minLength": 1 } },
          "additionalProperties": false
        }
        """#)

    /// What deleting it would remove.
    let removal: @Sendable (String) async throws -> AnalysisRunRemoval

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let removal = try await removal(args.run)
        let from = removal.place == "storage" ? "your CANFAR storage" : "this Mac"
        return try ProposalPlan.encoding(
            kind: "delete_analysis_run",
            summary: "Delete the run \(args.run) — \(removal.products.count) product(s) and its folder — from \(from)",
            payload: removal)
    }
}

extension AppState {
    /// Where the open project is kept, once it has runs of `analysis`.
    func analysisTablePlace(_ analysis: String) throws -> String {
        guard let open = projectSession.projects.open else {
            throw ToolFailureReason.notOpen("No project is open: runs are exported from the open one (list_projects).")
        }
        guard open.project.runs.contains(where: { $0.analysis == analysis && $0.failure == nil }) else {
            throw ToolFailureReason.invalidArgument("No runs of \(analysis) in the open project: list_analysis_runs lists them.")
        }
        return open.entry.place.rawValue
    }

    /// What deleting run `id` would remove, for its proposal.
    func analysisRunRemoval(_ id: String) async throws -> AnalysisRunRemoval {
        _ = try analysisRunPlace(id, toExport: false)
        do { return try await removal(ofRun: id) } catch { throw ToolFailureReason.backendError(Problem(error).message) }
    }
}

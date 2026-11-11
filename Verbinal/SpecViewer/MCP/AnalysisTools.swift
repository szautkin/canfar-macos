// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// What an analysis tool's proposal carries: the request, resolved when the
/// tool was called — its source with its file's checksum, its band in the
/// unit shown, its parameters as given — so what the person allows is what
/// runs.
struct AnalysisToolRequest: Codable, Sendable, Equatable {
    let analysis: String
    let inputs: [AnalysisInput]
    let band: AnalysisBand?
    let parameters: [String: JSONValue]
    let rerun: Bool

    var request: AnalysisRequest {
        AnalysisRequest(analysis: analysis, inputs: inputs, band: band, parameters: parameters)
    }
}

/// One tool per analysis, made from its descriptor (plan 55 2.7): its name,
/// schema and description are the descriptor's, so a descriptor cannot be
/// without its tool, nor a tool say what its descriptor does not. A
/// proposal: what it runs is checked, and refused by name, before anything
/// is asked of the person — a blocked analysis is never queued.
struct AnalysisTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite
    typealias Args = [String: JSONValue]

    /// The proposals' kind, one applier for every analysis: "Run …".
    static let proposalKind = "run_analysis"

    let descriptor: AnalysisDescriptor
    let definition: AIToolDefinition
    let prepare: @Sendable (AnalysisDescriptor, [String: JSONValue]) async throws -> AnalysisToolRequest

    init(descriptor: AnalysisDescriptor,
         prepare: @escaping @Sendable (AnalysisDescriptor, [String: JSONValue]) async throws -> AnalysisToolRequest) {
        self.descriptor = descriptor
        self.prepare = prepare
        definition = AIToolDefinition(name: descriptor.id, description: Self.description(of: descriptor),
                                      inputSchema: AnalysisSchema.inputSchema(of: descriptor, adding: Self.common(for: descriptor)))
    }

    /// What an analysis tool takes besides the descriptor's own: its
    /// spectrum (`source`), or, for one of images, photometry or several
    /// spectra, its sources (`sources`, plan 55 2.10); and `rerun`.
    static func common(for descriptor: AnalysisDescriptor) -> [String: JSONValue] {
        var common: [String: JSONValue] = [
            "rerun": .object(["type": .string("boolean"), "default": .bool(false),
                              "description": .string("Run it again even when the same data and parameters ran before; else that run is answered at once.")]),
        ]
        let inputs = descriptor.inputs
        if inputs.data == .spectrum, inputs.count.upperBound == 1 {
            common["source"] = .object(["type": .string("string"),
                                        "description": .string("The spectrum: its id from get_spec_view's sources. Without it, the one selected.")])
        } else {
            let count = inputs.count
            let takes = count.lowerBound == count.upperBound ? "\(count.lowerBound)" : "\(count.lowerBound) to \(count.upperBound)"
            let said = count.upperBound == 1 ? inputs.data.said.one : inputs.data.said.several
            common["sources"] = .object([
                "type": .string("array"), "items": .object(["type": .string("string")]),
                "minItems": .int(count.lowerBound), "maxItems": .int(count.upperBound),
                "description": .string("Its \(said) — it takes \(takes) — by id, title or file name, as get_spec_view lists them. Without it, those open in Spec Viewer, as many as it takes."),
            ])
        }
        return common
    }

    static func description(of descriptor: AnalysisDescriptor) -> String {
        let how: String
        switch descriptor.engine.kind {
        case .canfar:
            how = "It runs on the person's CANFAR compute session, starting it when it is stopped (about 1–2 min); the spectrum goes as Spec Viewer reads it, cut to the band; the run is kept in the open project (runs/<id>/run.json, its products in products/). Proposal-gated: it uses the person's allocation. Once applied, the answer gives the run's id and its values with σ; get_analysis_run reads it whole. A run that takes long goes on as a job (get_job_status)."
        case .native:
            how = "It runs on this Mac, at once, and is kept in the open project. Once applied, the answer gives the run's id and its values with σ."
        }
        return AnalysisSchema.description(of: descriptor) + " " + how + " list_analyses says whether it can run now, and why not."
    }

    func plan(_ args: [String: JSONValue], context: AIToolContext) async throws -> ProposalPlan {
        let request = try await prepare(descriptor, args)
        let sources = request.inputs.map(\.name).joined(separator: ", ")
        let band = request.band.map { " over \(AnalysisTools.number($0.lower))–\(AnalysisTools.number($0.upper)) \($0.unit)" } ?? ""
        return try ProposalPlan.encoding(kind: Self.proposalKind, summary: "Run \(descriptor.title) on \(sources)\(band)",
                                         payload: request)
    }
}

/// The analyses' read tools, and the answer an analysis gives.
enum AnalysisTools {
    struct Listing: Encodable, Sendable {
        let analyses: [Entry]
        /// Where runs are kept now: the open project, or nowhere lasting.
        let runsKept: String
    }

    struct Inputs: Encodable, Sendable {
        let kind: String
        /// [fewest, most].
        let count: [Int]
    }

    struct Entry: Encodable, Sendable {
        let id: String
        let title: String
        let engine: String
        let area: String
        let summary: String
        let method: String
        /// For a native analysis, the library function it ports.
        let basedOn: String?
        /// For a CANFAR analysis, the packages it needs.
        let needs: [String]?
        /// What it takes: spectrum, image or photometry, and how many (plan 55 2.10).
        let inputs: Inputs
        /// none, optional or required.
        let band: String
        let parameters: [String]
        let usualSeconds: [Int]
        /// ready, or blocked with why.
        let availability: String
        let blockedBy: String?
        let why: String?
    }

    static func entry(_ descriptor: AnalysisDescriptor, _ availability: AnalysisAvailability) -> Entry {
        let blocked: AnalysisBlock?
        if case .blocked(let block) = availability { blocked = block } else { blocked = nil }
        let basedOn: String?
        if case .native(let function) = descriptor.engine { basedOn = function } else { basedOn = nil }
        return Entry(id: descriptor.id, title: descriptor.title, engine: descriptor.engine.kind.rawValue,
                     area: descriptor.area.rawValue, summary: descriptor.summary, method: descriptor.method,
                     basedOn: basedOn, needs: descriptor.engine.kind == .canfar ? descriptor.engine.needs : nil,
                     inputs: Inputs(kind: descriptor.inputs.data.rawValue,
                                    count: [descriptor.inputs.count.lowerBound, descriptor.inputs.count.upperBound]),
                     band: descriptor.inputs.band.rawValue, parameters: descriptor.parameters.map(\.name),
                     usualSeconds: [descriptor.usualSeconds.lowerBound, descriptor.usualSeconds.upperBound],
                     availability: blocked == nil ? "ready" : "blocked", blockedBy: blocked?.code, why: blocked?.english)
    }

    /// A run as `get_analysis_run` answers it: its provenance and values,
    /// its series as counts unless asked for.
    struct Run: Encodable, Sendable {
        let id: String
        let analysis: String
        let version: String
        let engine: String
        let method: String
        let sources: [AnalysisInput]
        let band: AnalysisBand?
        let parameters: [String: JSONValue]
        let startedAt: String
        let finishedAt: String
        let values: [String: AnalysisEnvelope.Measured]
        let texts: [String: String]
        let series: [String: AnalysisEnvelope.Series]?
        let seriesPoints: [String: Int]
        let products: [String: String]
        let warnings: [AnalysisEnvelope.Note]
        let env: [String: String]
        let record: String?

        init(_ run: AnalysisRun, withSeries: Bool, record: String?) {
            let iso = ISO8601DateFormatter()
            id = run.id
            analysis = run.analysis
            version = run.version
            engine = run.engine.rawValue
            method = run.method
            sources = run.inputs
            band = run.band
            parameters = run.parameters
            startedAt = iso.string(from: run.startedAt)
            finishedAt = iso.string(from: run.finishedAt)
            values = run.envelope.values
            texts = run.envelope.texts
            series = withSeries ? run.envelope.series : nil
            seriesPoints = run.envelope.series.mapValues(\.x.count)
            products = run.envelope.products
            warnings = run.envelope.warnings
            env = run.envelope.env
            self.record = record
        }
    }

    /// What a finished run found, in a sentence: each value with its σ
    /// and unit, its warnings and products.
    static func sentence(_ outcome: AnalysisOutcome) -> String {
        let run = outcome.run
        let values = run.envelope.values.sorted { $0.key < $1.key }.map { name, measured in
            let sigma = measured.sigma.map { " ± \(number($0))" } ?? ""
            let unit = measured.unit.map { " \($0)" } ?? ""
            return "\(name) = \(number(measured.value))\(sigma)\(unit)"
        } + run.envelope.texts.sorted { $0.key < $1.key }.map { "\($0.key) = \($0.value)" }
        var said = "\(run.analysis) run \(run.id)\(outcome.reused ? " (an earlier run with the same data and parameters, answered again)" : ""): "
            + values.joined(separator: "; ") + "."
        if !run.envelope.warnings.isEmpty {
            said += " Warnings: " + run.envelope.warnings.map(\.text).joined(separator: " ")
        }
        if !run.envelope.products.isEmpty {
            said += " Products: " + run.envelope.products.values.sorted().joined(separator: ", ") + "."
        }
        return said
    }

    /// A number as a person reads it: six significant figures.
    static func number(_ value: Double) -> String {
        value == 0 ? "0" : String(format: "%.6g", value)
    }
}

/// `list_analyses`: every analysis, its engine, and whether it can run now.
struct ListAnalysesTool: JSONReadTool {
    typealias Args = EmptyArgs
    typealias Output = AnalysisTools.Listing
    let definition = AIToolDefinition.withStaticSchema(
        name: "list_analyses",
        description: "Every analysis Spec Viewer offers, native (on this Mac, for everyone) or CANFAR (on the person's compute session): its id — also its tool's name — title, what it does and by what method, the library function a native one ports or the packages a CANFAR one needs, whether it takes a band, its parameters (its tool's schema says each), its usual time, and whether it can run now or is blocked, and why (signedOut, noComputeImage, needsPackages, noEngine). `runsKept` says where runs go: the open project, or, with none open, nowhere lasting. Read-only.",
        schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)
    let read: @Sendable () async -> Output
    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output { await read() }
}

/// `list_analysis_runs`: the open project's runs table.
struct ListAnalysisRunsTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable {
        let project: String?
        let runs: [Entry]
        let note: String
    }

    struct Entry: Encodable, Sendable {
        let id: String
        let analysis: String
        let version: String
        let engine: String
        let finishedAt: String
        let sources: [String]
        let reusable: Bool
        let record: String
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_analysis_runs",
        description: "The open Spec Viewer project's analysis runs, oldest first: each run's id, analysis, version, engine, when it finished, its sources, whether it can be reused (its sources had checksums), and its record's path in the project. get_analysis_run reads one whole. Read-only.",
        schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)
    let read: @Sendable () async -> Output
    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output { await read() }
}

/// `get_analysis_run`: one run of the open project, whole.
struct GetAnalysisRunTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        let id: String
        var series: Bool?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_analysis_run",
        description: "One analysis run of the open Spec Viewer project, by its id (list_analysis_runs, or an analysis tool's answer): its provenance — analysis, version, engine, method, sources with their checksums, band, every parameter — and what it gave: values with σ and unit, warnings, products (paths in the project), and the versions it ran with. Its series (the model, the residuals…) come as point counts unless `series` is true. Read-only.",
        schema: #"""
        {
          "type": "object",
          "required": ["id"],
          "properties": {
            "id": { "type": "string", "minLength": 1 },
            "series": { "type": "boolean", "description": "Also give each series' points (binned to 4000 at most)." }
          },
          "additionalProperties": false
        }
        """#)
    let read: @Sendable (Args) async throws -> AnalysisTools.Run
    func handle(_ args: Args, context: AIToolContext) async throws -> AnalysisTools.Run { try await read(args) }
}

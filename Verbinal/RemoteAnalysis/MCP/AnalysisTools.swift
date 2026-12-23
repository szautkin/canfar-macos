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
    /// The unit its spectral parameters are in without a band (plan 68 T1); nil in a proposal made before.
    var parametersUnit: String?
    let rerun: Bool
    /// The values taken from the source's earlier runs, not given (QA
    /// 2026-11-14): said with the proposal and the answer. Nil when none.
    var fromRuns: [CheckAnalysisTool.Output.FromRun]? = nil
    /// What was said before the run (plan 59 M2): the person reads it with
    /// the proposal, and the answer carries it. Nil in a proposal made before.
    var cautions: [AnalysisCaution]?

    /// An analysis tool's call is always an assistant's: it is the run's author.
    var request: AnalysisRequest {
        AnalysisRequest(analysis: analysis, inputs: inputs, band: band, parameters: parameters, parametersUnit: parametersUnit, by: .assistant)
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
                                        "description": .string("The spectrum: its id from get_analysis_view's sources. Without it, the one selected.")])
        } else {
            let count = inputs.count
            let takes = count.lowerBound == count.upperBound ? "\(count.lowerBound)" : "\(count.lowerBound) to \(count.upperBound)"
            let said = count.upperBound == 1 ? inputs.data.said.one : inputs.data.said.several
            common["sources"] = .object([
                "type": .string("array"), "items": .object(["type": .string("string")]),
                "minItems": .int(count.lowerBound), "maxItems": .int(count.upperBound),
                "description": .string("Its \(said) — it takes \(takes) — by id, title or file name, as get_analysis_view lists them. Without it, those open in Remote Analysis, as many as it takes."),
            ])
        }
        return common
    }

    static func description(of descriptor: AnalysisDescriptor) -> String {
        let how: String
        switch descriptor.engine.kind {
        case .canfar:
            let inputs = descriptor.inputs
            let sent = inputs.count.upperBound == 1 ? "the \(inputs.data.said.one) goes" : "the \(inputs.data.said.several) go"
            let cut = inputs.data == .spectrum && inputs.band != .none ? ", cut to the band" : ""
            how = "It runs on the person's CANFAR compute session, starting it when it is stopped (about 1–2 min); \(sent) as Remote Analysis reads it\(cut); the run is kept in the open project (runs/<id>/run.json, its products in products/). Proposal-gated: it uses the person's allocation. Once applied, the answer gives the run's id and its values with σ; get_analysis_run reads it whole. A run that takes long goes on as a job (get_job_status)."
        case .native:
            how = "It runs on this Mac, at once, and is kept in the open project. Once applied, the answer gives the run's id and its values with σ."
        }
        return AnalysisSchema.description(of: descriptor) + " " + how + " list_analyses says whether it can run now, and why not."
    }

    func plan(_ args: [String: JSONValue], context: AIToolContext) async throws -> ProposalPlan {
        let request = try await prepare(descriptor, args)
        let sources = request.inputs.map(\.name).joined(separator: ", ")
        let band = request.band.map { " over \(NumberText.said($0.lower))–\(NumberText.said($0.upper)) \($0.unit)" } ?? ""
        return try ProposalPlan.encoding(kind: Self.proposalKind,
                                         summary: "Run \(descriptor.title) on \(sources)\(band).\(AnalysisTools.said(fromRuns: request.fromRuns))\(AnalysisTools.said(request.cautions ?? []))",
                                         payload: request)
    }
}

/// The analyses' read tools, and the answer an analysis gives.
enum AnalysisTools {
    /// What an assistant's run that did not run comes back as (QA 2026-11-17):
    /// a refused input — checked before sending, or by the recipe — is the
    /// call's argument refused, said as a refusal checked before sending is;
    /// anything else, the failure in words.
    static func applyError(_ failure: AnalysisFailure) -> ProposalApplyError {
        if case .invalidInput(let input, let why) = failure { return .refused(argument: input, why: why) }
        return .backendError(failure.english)
    }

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
        /// The unit its spectral parameters are in when it has no band (plan 68 T1); with one, the band's.
        let parametersUnit: String?
        let startedAt: String
        let finishedAt: String
        let values: [String: AnalysisEnvelope.Measured]
        let texts: [String: String]
        let series: [String: AnalysisEnvelope.Series]?
        let seriesPoints: [String: Int]
        let products: [String: String]
        /// Each warning, with what can be done about it as the calls that do it (plan 59 M3).
        let warnings: [Warning]
        let env: [String: String]
        let record: String?
        /// Who ran it — `person` or `assistant`, its author; absent for a run kept before it was said.
        let by: String?
        /// The analysis tool's call that makes this run again: change it, and call it (plan 59 2.4).
        let call: AnalysisToolCall?

        struct Warning: Encodable, Sendable {
            let code: String
            let text: String
            let args: [String: JSONValue]?
            let remedies: [CheckAnalysisTool.Remedy]
        }

        init(_ run: AnalysisRun, withSeries: Bool, record: String?, call: AnalysisToolCall? = nil,
             remedies: (AnalysisRemedy) -> [AnalysisToolCall] = { _ in [] }) {
            id = run.id
            by = run.by?.rawValue
            analysis = run.analysis
            version = run.version
            engine = run.engine.rawValue
            method = run.method
            sources = run.inputs
            band = run.band
            parameters = run.parameters
            parametersUnit = run.parametersUnit
            startedAt = run.startedAt.formatted(.iso8601)
            finishedAt = run.finishedAt.formatted(.iso8601)
            values = run.envelope.values
            texts = run.envelope.texts
            series = withSeries ? run.envelope.series : nil
            seriesPoints = run.envelope.series.mapValues(\.x.count)
            products = run.envelope.products
            warnings = run.envelope.warnings.map { note in
                Warning(code: note.code, text: note.text, args: note.args, remedies: (note.remedies ?? []).map { remedy in
                    CheckAnalysisTool.Remedy(remedy, analysis: run.analysis, calls: remedies(remedy))
                })
            }
            env = run.envelope.env
            self.record = record
            self.call = call
        }
    }

    /// What a finished run found, in a sentence: each value with its σ
    /// and unit, its warnings and products.
    static func sentence(_ outcome: AnalysisOutcome) -> String {
        let run = outcome.run
        let values = run.envelope.values.sorted { $0.key < $1.key }.map { name, measured in
            let sigma = measured.sigma.map { " ± \(NumberText.said($0))" } ?? ""
            let unit = measured.unit.map { " \($0)" } ?? ""
            // Every digit, and as the person reads it: to the digits its σ holds (plan 59 A7).
            let shown = measured.sigma == nil ? "" : " (\(MeasuredText.said(measured.value, sigma: measured.sigma))"
                + (MeasuredText.unit(measured.unit).isEmpty ? "" : " \(MeasuredText.unit(measured.unit))") + ")"
            return "\(name) = \(NumberText.said(measured.value))\(sigma)\(unit)\(shown)"
        } + run.envelope.texts.sorted { $0.key < $1.key }.map { "\($0.key) = \($0.value)" }
        var said = "\(run.analysis) run \(run.id)\(outcome.reused ? " (an earlier run with the same data and parameters, answered again)" : ""): "
            + values.joined(separator: "; ") + "."
        if !run.envelope.warnings.isEmpty {
            said += " Warnings: " + run.envelope.warnings.map(\.text).joined(separator: " ")
            if run.envelope.warnings.contains(where: { !($0.remedies ?? []).isEmpty }) {
                said += " get_analysis_run gives what can be done about them, as the calls that do it."
            }
        }
        if !run.envelope.products.isEmpty {
            said += " Products: " + run.envelope.products.values.sorted().joined(separator: ", ") + "."
        }
        return said
    }
}

/// `list_analyses`: every analysis, its engine, and whether it can run now.
struct ListAnalysesTool: JSONReadTool {
    typealias Args = EmptyArgs
    typealias Output = AnalysisTools.Listing
    let definition = AIToolDefinition.withStaticSchema(
        name: "list_analyses",
        description: "Every analysis Remote Analysis offers, native (on this Mac, for everyone) or CANFAR (on the person's compute session): its id — also its tool's name — title, what it does and by what method, the library function a native one ports or the packages a CANFAR one needs, whether it takes a band, its parameters (its tool's schema says each), its usual time, and whether it can run now or is blocked, and why (signedOut, noComputeImage, needsPackages, noEngine). `runsKept` says where runs go: the open project, or, with none open, nowhere lasting. Read-only.",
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
        /// What tells it from the others, as its row says it: its sources and one value (plan 59 2.9).
        let summary: String
        /// Why it gave no result, for a run that failed (plan 59 2.6); it has no record.
        var failed: String?
        /// For a run that failed: the analysis tool's call that asks it again, to change and call.
        var call: AnalysisToolCall?
        /// Who ran it — `person` or `assistant`, its author; absent for a run kept before it was said.
        var by: String?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_analysis_runs",
        description: "The analysis runs of the project open in Remote Analysis, oldest first: each run's id, analysis, version, engine, when it finished, its sources, whether it can be reused (its sources had checksums), its record's path in the project, and `summary`, what tells it from the others as its row in the runs list says it — its sources and one telling value. A run that failed is listed too, with `failed` (why) and `call` (the analysis tool's call that asks it again, to change and call; its `unit` is the unit its band is written in, the one Remote Analysis shows now); it has no record. get_analysis_run reads one whole. Read-only.",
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
        description: "One analysis run of the project open in Remote Analysis, by its id (list_analysis_runs, or an analysis tool's answer): its provenance — analysis, version, engine, method, sources with their checksums, band, every parameter — and what it gave: values with σ and unit, warnings — each with its remedies as the calls that apply them, as the result's buttons do — products (paths in the project), and the versions it ran with; `call`, the analysis tool's call that makes it again, to change and call (the result's Change and Run Again) — its `unit` is the unit its band and spectral values are written in, the one Remote Analysis shows now, as the tool takes them. Its series (the model, the residuals…) come as point counts unless `series` is true. Read-only.",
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

// MARK: - Before the run (plan 59 M2)

/// `check_analysis`: for the arguments an analysis tool takes, what would
/// be sent and what can be known before the run — the cautions the
/// Inspector shows above Run, in the same order, each remedy as the calls
/// that apply it.
struct CheckAnalysisTool: JSONReadTool {
    typealias Args = [String: JSONValue]
    static let name = "check_analysis"

    struct Source: Encodable, Sendable {
        let id: String
        let title: String
        let identity: String
        /// What the person said of it.
        let facts: SourceFacts
    }

    struct Remedy: Encodable, Sendable {
        let code: String
        let text: String
        /// parameter, band, fact, leaveOut, runAgain.
        let kinds: [String]
        /// Whether the person's button runs it again at once.
        let runsAgain: Bool
        /// The calls that apply it, in order; the last runs the analysis.
        let calls: [AnalysisToolCall]
    }

    struct Caution: Encodable, Sendable {
        let code: String
        let text: String
        /// The source it is about, by id.
        let source: String?
        let args: [String: JSONValue]
        let remedies: [Remedy]
    }

    struct Output: Encodable, Sendable {
        let analysis: String
        let sources: [Source]
        let band: AnalysisBand?
        /// ready; refused — the call as given is refused, `problems` says why; or blocked — no project
        /// open, or the compute image: `blockedBy` and `why` say why.
        let availability: String
        let blockedBy: String?
        let why: String?
        /// What its descriptor refuses of these arguments; empty when nothing.
        let problems: [String]
        let cautions: [Caution]
        /// The analysis tool's call for these arguments, as they resolve.
        let call: AnalysisToolCall
        /// Values not given that an earlier run of the source gives, as the
        /// form suggests them (plan 68 T5): Baseline's rms and channels for
        /// Line moments, each with the run it is from. Absent when none.
        var fromRuns: [FromRun]? = nil
        /// What was changed in reading the arguments: a band given high to low, taken low first.
        var note: String? = nil

        struct FromRun: Codable, Sendable, Equatable {
            let parameter: String
            let value: JSONValue
            /// The run it is from: get_analysis_run reads it.
            let run: String
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: name,
        description: "Before running an analysis: for `analysis` (an analysis tool's name, list_analyses) and the same arguments its tool takes — `source` or `sources`, `band`, its parameters — the sources and band they resolve to, `availability` — ready, refused (the call as given is refused: `problems` says why) or blocked (the compute image, or no project open to keep the run in: `blockedBy`, `why`) — what its descriptor refuses (`problems`), and `cautions`: what can be known before the run from the sources as they are open (no error column, air or vacuum not said…), each with its remedies — `calls`, the exact calls that apply one (set_analysis_source_facts, then the analysis tool with its arguments changed). The Inspector shows the same list above Run, in the same order. Read-only.",
        schema: #"""
        {
          "type": "object",
          "required": ["analysis"],
          "properties": {
            "analysis": { "type": "string", "description": "The analysis, by its tool's name (e.g. spec_fit_line_profile)." },
            "source": { "type": "string" },
            "sources": { "type": "array", "items": { "type": "string" } },
            "band": { "type": "array", "items": { "type": "number" }, "minItems": 2, "maxItems": 2 },
            "rerun": { "type": "boolean" }
          },
          "additionalProperties": true
        }
        """#)
    let read: @Sendable (Args) async throws -> Output
    func handle(_ args: Args, context: AIToolContext) async throws -> Output { try await read(args) }
}

extension CheckAnalysisTool.Remedy {
    /// `remedy` of `analysis` as a tool answer gives it, with the calls that apply it.
    init(_ remedy: AnalysisRemedy, analysis: String, calls: [AnalysisToolCall]) {
        self.init(code: remedy.code, text: remedy.saying(analysis: analysis)?.english ?? remedy.text,
                  kinds: remedy.kinds.map(\.rawValue).sorted(), runsAgain: remedy.run, calls: calls)
    }
}

extension AnalysisTools {
    /// `setup`'s cautions as a tool answer gives them: each remedy with its calls.
    @MainActor
    static func cautions(_ setup: AnalysisSetup, in viewer: SpecViewerModel) -> [CheckAnalysisTool.Caution] {
        setup.cautions.map { caution in
            CheckAnalysisTool.Caution(
                code: caution.code, text: caution.text,
                source: caution.source.flatMap(viewer.sourceID(identity:))?.uuidString, args: caution.args,
                remedies: caution.remedies.map { remedy in
                    CheckAnalysisTool.Remedy(remedy, analysis: setup.descriptor.id,
                                             calls: AnalysisRemedies.calls(remedy, for: setup, in: viewer))
                })
        }
    }

    /// What is said before the run, in a sentence: an analysis tool's answer carries it.
    static func said(_ cautions: [AnalysisCaution]) -> String {
        cautions.isEmpty ? "" : " Before the run: " + cautions.map(\.text).joined(separator: " ")
    }

    /// " baselineChannels = 6137, from run 20261114-235906-32c0, as the form fills it."
    static func said(fromRuns: [CheckAnalysisTool.Output.FromRun]?) -> String {
        guard let fromRuns, !fromRuns.isEmpty else { return "" }
        return " " + fromRuns.map { "\($0.parameter) = \(AnalysisPython.literal($0.value)), from run \($0.run)" }.joined(separator: "; ")
            + ", as the form fills it (not given; null leaves it out)."
    }
}

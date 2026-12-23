// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// `set_analysis_form`: the Inspector's analysis form as the person works it
/// — choosing an analysis (the list's rows, "Other Analyses…"), typing its
/// values, the Band row, ticking sources, and putting a run back in it
/// (Change and Run Again) — so an assistant can do all a person does there
/// (2026-11-14, the person: an assistant does 100% of the UI). It never
/// runs: Run is the analysis's own tool, and the answer gives that call.
enum SetAnalysisFormTool {
    static let name = "set_analysis_form"

    struct Args: Decodable, Sendable {
        /// The analysis to choose, by id: the list's row (it folds to it).
        let analysis: String?
        /// The list of analyses open (Other Analyses…) or folded.
        let listOpen: Bool?
        /// Values as typed: a JSON value, or the text the person would type
        /// ("6555–6570, 6580–6590"); null gives one back to its default.
        let values: [String: JSONValue]?
        /// "whole" or "selected": the Band row, for an analysis that may take a band.
        let band: String?
        /// The sources ticked, for an analysis of several: ids, names or identities.
        let sources: [String]?
        /// A run of the open project put back in the form, as Change and Run Again does.
        let fromRun: String?
    }

    /// The form as the person sees it.
    struct Output: Encodable, Sendable {
        let analysis: String?
        let title: String?
        /// Whether the list of analyses is open, or folded to the chosen one.
        let listOpen: Bool
        /// The unit spectral values are typed in: the unit shown, km/s too (plan 68 D2).
        let unit: String?
        let values: [Value]
        /// "whole" or "selected", for an analysis that may take a band; nil otherwise.
        let band: String?
        /// The band selected on the plot, in the unit shown.
        let selectedBand: [Double]?
        /// The sources it runs on: the one selected, or those ticked.
        let sources: [String]
        /// What is said above Run (code and sentence).
        let cautions: [Caution]
        /// What Run waits for, or why it would find nothing; nil when it can run.
        let waiting: String?
        /// What Run would send: the analysis tool's call, its values in the unit shown.
        let call: AnalysisToolCall?
        /// What a fromRun left out: its sources no longer open.
        let missing: [String]?

        struct Value: Encodable, Sendable {
            let name: String
            let title: String
            /// What the field holds: set, suggested, or its default (nil: none).
            let value: JSONValue?
            /// As the field shows it.
            let shown: String
            let state: String
            /// Where a suggestion is from: the run, or the selection.
            let from: String?
            let problem: String?
        }

        struct Caution: Encodable, Sendable {
            let code: String
            let text: String
        }
    }

    static func make(_ perform: @escaping @Sendable (Args) async -> Result<Output, ToolFailureReason>) -> LiveViewTool<Args, Output> {
        LiveViewTool(definition: .withStaticSchema(
            name: name,
            description: "Work Remote Analysis's analysis form as the person does, in the Inspector's Analysis part: `analysis` chooses one (an analysis tool's name, list_analyses) as its row in the list does, the list folding to it; `listOpen` opens the list again (Other Analyses…) or folds it; `values` types its values — each by its parameter's name, as a JSON value or as the text the person types (\"6555–6570, 6580–6590\", \"-12 – 20\"), a value on the spectral axis in the unit Spec Viewer shows, km/s too; null gives one back to its default; `band` is the Band row — \"whole\" (the whole spectrum) or \"selected\" (the band selected on the plot) — for an analysis that may take one; `sources` ticks the sources of an analysis of several (ids, names or identities, in the list's order); `fromRun` puts a run of the open project back in the form, its sources, band and values, as Change and Run Again does. With nothing, answers the form. Never runs: what Run would send is `call`, the analysis tool's call — call it to run. Answers the form: each value as the field shows it, whether set, suggested (and from which run) or default, with any problem; the cautions above Run; `waiting`, what Run waits for. Live-applied; no proposal.",
            schema: #"""
            {
              "type": "object",
              "properties": {
                "analysis": { "type": "string", "description": "The analysis to choose, by its tool's name (spec_line_moments…)." },
                "listOpen": { "type": "boolean", "description": "Open the list of analyses (Other Analyses…), or fold it to the chosen one." },
                "values": { "type": "object", "description": "Its values as typed, by parameter name: a JSON value, or the text typed; null gives back the default." },
                "band": { "type": "string", "enum": ["whole", "selected"] },
                "sources": { "type": "array", "items": { "type": "string" } },
                "fromRun": { "type": "string", "description": "A run's id (list_analysis_runs): back in the form, as Change and Run Again." }
              },
              "additionalProperties": false
            }
            """#), perform: perform)
    }
}

extension AppState {
    func makeSetAnalysisFormTool() -> LiveViewTool<SetAnalysisFormTool.Args, SetAnalysisFormTool.Output> {
        SetAnalysisFormTool.make { [weak self] args in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            do {
                return .success(try await self.setAnalysisForm(args))
            } catch let reason as ToolFailureReason {
                return .failure(reason)
            } catch {
                return .failure(.backendError(errorWords(error)))
            }
        }
    }

    /// Does to the form what each argument's control does, in the order the
    /// person would: the analysis, a run put back, the band row, the ticks,
    /// then the values typed.
    @MainActor
    func setAnalysisForm(_ args: SetAnalysisFormTool.Args) async throws -> SetAnalysisFormTool.Output {
        let viewer = analysisWorkspace
        let model = analyses.inspector
        let catalog = analyses.runner.catalog
        var missing: [String]?
        let changes = args.analysis != nil || args.listOpen != nil || args.values != nil || args.band != nil
            || args.sources != nil || args.fromRun != nil
        // Everything is checked before anything is set: a call refused leaves the form as it was.
        if let id = args.analysis, catalog[id] == nil {
            throw ToolFailureReason.invalidArgument("analysis is one of \(catalog.all.map(\.id).joined(separator: ", ")): list_analyses says each")
        }
        var entry: SpecProject.Run?
        if let id = args.fromRun {
            guard projectSession.projects.open != nil else {
                throw ToolFailureReason.notOpen("No project is open: a run is read from the open one (list_projects).")
            }
            guard let found = projectSession.projects.open?.project.runs.first(where: { $0.id == id }) else {
                throw ToolFailureReason.invalidArgument("No run \(id) in the open project: list_analysis_runs lists them.")
            }
            if let analysis = args.analysis, analysis != found.analysis {
                throw ToolFailureReason.invalidArgument("The run \(id) is of \(found.analysis): give one of `analysis` and `fromRun`.")
            }
            entry = found
        }
        let descriptor = (entry?.analysis ?? args.analysis ?? model.chosen).flatMap { catalog[$0] }
        if descriptor == nil, args.band != nil || args.sources != nil || args.values != nil {
            throw ToolFailureReason.invalidArgument("No analysis is chosen: give `analysis` with them.")
        }
        var ticks: [UUID]?
        if let descriptor {
            if let band = args.band {
                guard descriptor.inputs.band == .optional else {
                    throw ToolFailureReason.invalidArgument(descriptor.inputs.band == .required
                        ? "\(descriptor.id) always runs on the band selected (set_analysis_view band)."
                        : "\(descriptor.id) takes no band.")
                }
                guard ["whole", "selected"].contains(band) else { throw ToolFailureReason.invalidArgument("band is whole or selected") }
            }
            if let keys = args.sources {
                let inputs = descriptor.inputs
                guard !(inputs.data == .spectrum && inputs.count.upperBound == 1) else {
                    throw ToolFailureReason.invalidArgument("\(descriptor.id) runs on the spectrum selected: set_analysis_view source selects it.")
                }
                let open = AppState.openSources(of: inputs.data, in: viewer)
                ticks = try keys.map { key in
                    let found = try viewer.source(named: key, of: [inputs.data])
                    guard open.contains(where: { $0.id == found.id }) else {
                        throw ToolFailureReason.unknownTarget("“\(key)” is not one of the sources it takes: get_analysis_view lists them.")
                    }
                    return found.id
                }
            }
            if let unknown = args.values?.keys.sorted().first(where: { descriptor.parameter($0) == nil }) {
                throw ToolFailureReason.invalidArgument("\(unknown) is not one of \(descriptor.id)'s values (\(descriptor.parameters.map(\.name).joined(separator: ", ")))")
            }
        }

        if changes {
            remoteAnalysis.detailPane = .analyses
            model.part = .analysis
        }
        if let id = args.analysis { model.chosen = id }
        if let entry {
            let loaded = if entry.failure == nil, let run = await projectSession.projects.run(id: entry.id) {
                AnalysisRunLoading.load(run, into: self)
            } else {
                AnalysisRunLoading.load(entry, into: self)
            }
            missing = loaded?.missing
        }
        if let open = args.listOpen { model.listOpen = open }
        guard let descriptor else { return Self.formOutput(nil, missing: missing, in: self) }
        if let band = args.band { model.setUsesBand(band == "selected", in: descriptor.id) }
        if let ticks {
            model.tickOnly(ticks, in: descriptor.id, among: AppState.openSources(of: descriptor.inputs.data, in: viewer).map(\.id))
        }
        if let values = args.values {
            // As typed: in the unit shown, the form's values following it first (plan 68 T7).
            model.follow(viewer.shownSpectralUnit)
            for (name, given) in values.sorted(by: { $0.key < $1.key }) {
                guard let parameter = descriptor.parameter(name) else { continue }
                model.set(Self.typed(given, for: parameter), for: parameter, in: descriptor.id)
            }
        }
        if changes {
            // What the form suggests follows, as it does on screen.
            AnalysisInspector.suggest(descriptor, viewer, model, marks: viewer.markTarget.map { marks.marks(on: $0) } ?? [])
            await AnalysisInspector.suggestFromRuns(descriptor, viewer, model, projects: projectSession.projects)
        }
        return Self.formOutput(descriptor, missing: missing, in: self)
    }

    /// A value as the person types it: a text parsed as the field parses it;
    /// a JSON value as it is; null nothing, the default.
    static func typed(_ given: JSONValue, for parameter: AnalysisParameter) -> JSONValue? {
        guard case .string(let text) = given else {
            if case .integer = parameter.kind, case .double(let number) = given, let whole = Int(exactly: number) { return .int(whole) }
            return given == .null ? nil : given
        }
        switch parameter.kind {
        case .number: return AnalysisParameterField.number(text)
        case .integer: return AnalysisParameterField.integerValue(text)
        case .numbers: return AnalysisParameterField.numbers(text)
        case .ranges: return AnalysisParameterField.ranges(text)
        case .flag: return Bool(text.trimmingCharacters(in: .whitespaces).lowercased()).map { .bool($0) } ?? given
        case .choice: return given
        }
    }

    @MainActor
    private static func formOutput(_ descriptor: AnalysisDescriptor?, missing: [String]?, in state: AppState) -> SetAnalysisFormTool.Output {
        let viewer = state.analysisWorkspace
        let model = state.analyses.inspector
        let unit = viewer.shownSpectralUnit
        guard let descriptor else {
            return .init(analysis: nil, title: nil, listOpen: true, unit: unit?.label, values: [], band: nil,
                         selectedBand: nil, sources: [], cautions: [], waiting: "Choose an analysis.", call: nil, missing: missing)
        }
        let problems = model.problems(of: descriptor)
        let values = descriptor.parameters.map { parameter -> SetAnalysisFormTool.Output.Value in
            let value = model.value(of: parameter, in: descriptor.id)
            let set = model.parameters(of: descriptor.id)[parameter.name] != nil
            let suggested = model.isSuggested(parameter, in: descriptor.id)
            let text = AnalysisParameterField.text(value)
            let shown = text.isEmpty ? "" : text + (parameter.isSpectral && unit != nil ? " \(unit?.label ?? "")" : "")
            return .init(name: parameter.name, title: parameter.title, value: value,
                         shown: shown,
                         state: suggested ? "suggested" : set ? "set" : "default",
                         from: suggested ? model.suggestedRun(parameter, in: descriptor.id).map { "run \($0)" } ?? "the selection" : nil,
                         problem: problems[parameter.name].map(AnalysisParameterField.said))
        }
        let setup = AnalysisInspector.setup(descriptor, state)
        let selected = viewer.display.band.map { [$0.lowerBound, $0.upperBound] }
        let waiting = AnalysisInspector.missing(descriptor, viewer, model, problems, projects: state.projectSession.projects) ?? AnalysisInspector.refused(setup, in: model)
        return .init(analysis: descriptor.id, title: descriptor.title, listOpen: model.listOpen, unit: unit?.label, values: values,
                     band: descriptor.inputs.band == .optional ? (model.usesBand(descriptor) ? "selected" : "whole") : nil,
                     selectedBand: selected, sources: setup.sources.map(\.said),
                     cautions: model.cautions(of: setup).map { .init(code: $0.code, text: $0.text) },
                     waiting: waiting, call: AnalysisToolCall(tool: descriptor.id, arguments: setup.toolArguments(in: viewer)),
                     missing: missing)
    }
}

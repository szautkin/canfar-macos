// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// What the analysis tools need of the app (plan 55 2.7): the viewer's
/// sources and band, the one runner, and the open project's runs.
extension AppState {
    func makeAnalysisTools() -> [any AITool] {
        let prepare: @Sendable (AnalysisDescriptor, [String: JSONValue]) async throws -> AnalysisToolRequest = { [weak self] descriptor, args in
            guard let self else { throw ToolFailureReason.backendError("app state gone") }
            return try await self.prepareAnalysis(descriptor, args)
        }
        let analyses: [any AITool] = AnalysisCatalog.standard.all.map { AnalysisTool(descriptor: $0, prepare: prepare) }
        return analyses + [
            ListAnalysesTool { [weak self] in
                guard let self else { return AnalysisTools.Listing(analyses: [], runsKept: "") }
                return await self.analysisListing()
            },
            // The form as the person works it: choose, type, the band row, ticks, a run back (2026-11-14).
            makeSetAnalysisFormTool(),
            CheckAnalysisTool { [weak self] args in
                guard let self else { throw ToolFailureReason.backendError("app state gone") }
                return try await self.checkAnalysis(args)
            },
            ListAnalysisRunsTool { [weak self] in
                guard let self else { return .init(project: nil, runs: [], note: "") }
                return await self.analysisRunsListing()
            },
            GetAnalysisRunTool { [weak self] args in
                guard let self else { throw ToolFailureReason.backendError("app state gone") }
                return try await self.analysisRun(args)
            },
            GetAnalysisCodeTool { [weak self] args in
                guard let self else { throw ToolFailureReason.backendError("app state gone") }
                return try await self.analysisCodeAnswer(args)
            },
            ExportAnalysisRunTool { [weak self] id in
                guard let self else { throw ToolFailureReason.backendError("app state gone") }
                return try await self.analysisRunPlace(id)
            },
            ExportAnalysisTableTool { [weak self] analysis in
                guard let self else { throw ToolFailureReason.backendError("app state gone") }
                return try await self.analysisTablePlace(analysis)
            },
            DeleteAnalysisRunTool { [weak self] id in
                guard let self else { throw ToolFailureReason.backendError("app state gone") }
                return try await self.analysisRunRemoval(id)
            },
        ]
    }

    /// The one applier for every analysis: it runs the request and answers
    /// with the run's id and what it found.
    func makeAnalysisAppliers(activity: AgentActivityStore) -> [any ProposalApplier] {
        [ResultApplier<AnalysisExportRequest>(
            kind: "export_analysis_run",
            run: { [weak self] request in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                do {
                    return try await self.exportAnalysisRun(request)
                } catch {
                    throw ProposalApplyError.backendError(Problem(error).message)
                }
            },
            activity: activity),
         ResultApplier<AnalysisTableExportRequest>(
            kind: "export_analysis_table",
            run: { [weak self] request in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                do { return try await self.exportAnalysisTable(request) } catch {
                    throw ProposalApplyError.backendError(Problem(error).message)
                }
            },
            activity: activity),
         ResultApplier<AnalysisRunRemoval>(
            kind: "delete_analysis_run",
            result: { [weak self] removal in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                do {
                    let removed = try await self.deleteAnalysisRun(removal.run)
                    return AutoAppliedAck.Extra(id: removed.run, note: "Deleted the run \(removed.run): \(removed.products.count) product(s) and its folder.")
                } catch {
                    throw ProposalApplyError.backendError(Problem(error).message)
                }
            },
            activity: activity),
         ResultApplier<AnalysisToolRequest>(
            kind: AnalysisTool.proposalKind,
            result: { [weak self] request in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                do {
                    let ran = try await self.runForAssistant(request)
                    return AutoAppliedAck.Extra(id: ran.outcome.run.id,
                                                note: AnalysisTools.sentence(ran.outcome) + AnalysisTools.said(fromRuns: request.fromRuns)
                                                    + AnalysisTools.said(request.cautions ?? []))
                } catch let failure as AnalysisFailure {
                    throw AnalysisTools.applyError(failure)
                } catch let problem as Problem {
                    throw ProposalApplyError.backendError(problem.message)
                }
            },
            activity: activity)]
    }

    /// Every analysis an assistant runs comes through here: the panel shows
    /// it under way and says whose it is, as it does the person's own.
    private func runForAssistant(_ request: AnalysisToolRequest) async throws -> Analyses.Ran {
        if agentsService.followAgentActivity { remoteAnalysis.detailPane = .analyses }
        return try await analyses.inspector.run(forAssistant: request.request.analysis) { [analyses] in
            try await analyses.run(request.request, rerun: request.rerun)
        }
    }

    // MARK: - A call, resolved (the tool adapter)

    /// What an analysis tool takes besides the descriptor's own parameters.
    static let toolArguments: Set<String> = ["source", "sources", "band", "rerun"]

    /// `args` as a request of `descriptor` (plan 59 0.1): resolved to a setup
    /// by the tools' vocabulary, then the typed core — whose refusal is said
    /// here, at the edge, as a tool says it.
    func prepareAnalysis(_ descriptor: AnalysisDescriptor, _ args: [String: JSONValue]) async throws -> AnalysisToolRequest {
        // What the form fills from the source's earlier runs, when not given (QA 2026-11-14).
        let (setup, taken) = await withRunValues(try analysisSetup(descriptor, args), args: args)
        let request: AnalysisRequest
        do {
            request = try await analysisRequest(setup)
        } catch {
            throw error == .blocked(.signedOut) ? ToolFailureReason.authRequired : ToolFailureReason.invalidArgument(error.english)
        }
        return AnalysisToolRequest(analysis: request.analysis, inputs: request.inputs, band: request.band,
                                   parameters: request.parameters, parametersUnit: request.parametersUnit,
                                   rerun: args["rerun"] == .bool(true),
                                   fromRuns: taken.isEmpty ? nil : taken.map { .init(parameter: $0.parameter, value: $0.value, run: $0.run) },
                                   cautions: setup.cautions)
    }

    /// `setup` with the values its source's earlier runs give (`AnalysisInspector.fromRuns`)
    /// for those `args` does not give — as the form fills them, so an assistant's run is the
    /// person's (QA 2026-11-14: Line moments on Baseline's product ran without its channels) —
    /// and which they were. A value given, null too, stays as given.
    func withRunValues(_ setup: AnalysisSetup, args: [String: JSONValue]) async -> (AnalysisSetup, [AnalysisInspector.FromRun]) {
        guard setup.sources.count == 1, let source = analysisWorkspace.sources.first(where: { $0.id == setup.sources[0].id }) else {
            return (setup, [])
        }
        let taken = await AnalysisInspector.fromRuns(setup.descriptor, for: source, band: setup.band, in: projectSession.projects)
            .filter { args[$0.parameter] == nil }
        guard !taken.isEmpty else { return (setup, []) }
        var parameters = setup.parameters
        for value in taken { parameters[value.parameter] = value.value }
        return (AnalysisSetup(descriptor: setup.descriptor, sources: setup.sources, band: setup.band, parameters: parameters,
                              selected: setup.selected, parametersUnit: setup.parametersUnit), taken)
    }

    /// `args` as a setup: its sources (`sources`, `source`, else as
    /// `analysisSources` says), its band (`band` in the unit shown, else the
    /// band selected), and its parameters — the tool's own arguments left out.
    func analysisSetup(_ descriptor: AnalysisDescriptor, _ args: [String: JSONValue]) throws(ToolFailureReason) -> AnalysisSetup {
        let viewer = analysisWorkspace
        let chosen = try analysisSources(descriptor, args)
        var band: AnalysisBand?
        if let given = args["band"], given != .null {
            // In the unit shown; on a velocity axis, sent in the spectrum's own (plan 64 D6).
            guard case .array(let edges) = given, edges.count == 2, let a = Self.number(edges[0]), let b = Self.number(edges[1]),
                  a != b, let range = viewer.inRunUnit(min(a, b)...max(a, b)), let unit = viewer.runSpectralUnit else {
                throw .invalidArgument("band is [from, to] in the spectral unit Remote Analysis shows.")
            }

            band = AnalysisBand(lower: range.lowerBound, upper: range.upperBound, unit: unit.machine)
        } else if descriptor.inputs.band == .required {
            // An optional band is the whole spectrum unless given (plan 59 A9), as the person's form defaults to it.
            band = viewer.selectedBand
        }
        // In the unit shown, as the form takes them; set up in the unit runs are (plan 68 D2).
        let parameters = AnalysisSetup.inRunUnit(args.filter { !Self.toolArguments.contains($0.key) }, of: descriptor, viewer: viewer)
        return AnalysisSetup(descriptor: descriptor, sources: chosen, band: band, parameters: parameters, selected: viewer.selectedBand,
                             parametersUnit: viewer.runSpectralUnit?.machine)
    }

    /// The sources a run takes (plan 55 2.10): those `sources` names (or
    /// `source`), by the one key rule (plan 59 0.2); else the one spectrum
    /// selected for an analysis of one; else those open of its kind, as many
    /// as it takes.
    func analysisSources(_ descriptor: AnalysisDescriptor, _ args: [String: JSONValue]) throws(ToolFailureReason) -> [OpenSource] {
        let inputs = descriptor.inputs
        let kind = inputs.data
        let open = Self.openSources(of: kind, in: analysisWorkspace)
        let named = try Self.namedSources(args)
        var chosen: [OpenSource] = []
        if !named.isEmpty {
            for key in named {
                let found = try analysisWorkspace.source(named: key, of: [kind])
                guard let source = open.first(where: { $0.id == found.id }) else {
                    throw .unknownTarget("No \(kind.said.one) “\(key)” is open in Remote Analysis: get_analysis_view lists them.")
                }
                chosen.append(source)
            }
        } else if kind == .spectrum, inputs.count.upperBound == 1 {
            guard let selected = analysisWorkspace.selected, let shown = open.first(where: { $0.id == selected.id }) else {
                throw .notOpen(analysisScreen.nothingOpen)
            }
            chosen = [shown]
        } else {
            chosen = Array(open.prefix(inputs.count.upperBound))
        }
        guard inputs.count.contains(chosen.count) else {
            let count = inputs.count
            let needed = count.lowerBound == count.upperBound ? "\(count.lowerBound)" : "from \(count.lowerBound) to \(count.upperBound)"
            let said = count.upperBound == 1 ? kind.said.one : kind.said.several
            throw .invalidArgument("\(descriptor.title) takes \(needed) \(said); \(chosen.count) \(named.isEmpty ? "open in Remote Analysis" : "named"). add_to_project adds more.")
        }
        return chosen
    }

    /// The sources `sources` or `source` name; empty when neither is given. Given and not a name,
    /// it is refused: taken as not given, the run would be of other sources than asked.
    static func namedSources(_ args: [String: JSONValue]) throws(ToolFailureReason) -> [String] {
        if let given = args["sources"], given != .null {
            guard case .array(let items) = given, !items.isEmpty else { throw .invalidArgument("sources is a list of names, ids or files") }
            var named: [String] = []
            for item in items {
                guard case .string(let key) = item else { throw .invalidArgument("sources is a list of names, ids or files") }
                named.append(key)
            }
            return named
        }
        guard let given = args["source"], given != .null else { return [] }
        guard case .string(let key) = given else { throw .invalidArgument("source is a source's name, id or file") }
        return [key]
    }

    static func number(_ value: JSONValue) -> Double? {
        switch value {
        case .int(let number): Double(number)
        case .double(let number): number.isFinite ? number : nil
        default: nil
        }
    }

    // MARK: - The read tools

    /// `check_analysis`: the setup `args` resolve to, as an analysis tool
    /// would take them, and what can be known of it before the run.
    func checkAnalysis(_ args: [String: JSONValue]) async throws -> CheckAnalysisTool.Output {
        let catalog = analyses.runner.catalog
        guard case .string(let id)? = args["analysis"], let descriptor = catalog[id] else {
            throw ToolFailureReason.invalidArgument("analysis is one of \(catalog.all.map(\.id).joined(separator: ", ")): list_analyses says each")
        }
        var given = args
        given["analysis"] = nil
        let (setup, taken) = await withRunValues(try analysisSetup(descriptor, given), args: given)
        let viewer = analysisWorkspace
        var problems: [String] = []
        do {
            _ = try analyses.runner.call(for: AnalysisRequest(
                analysis: id, inputs: setup.sources.map { AnalysisInput(identity: $0.identity, name: $0.url.lastPathComponent) },
                band: setup.band, parameters: setup.parameters, parametersUnit: setup.spectralParametersUnit))
        } catch {
            problems.append(error.english)
        }
        problems += setup.refusals.map(\.text)
        var blockedBy: String?, why: String?
        // As the call itself goes: a run needs an open project (plan 67 D3), then the compute image.
        if projectSession.projects.open == nil {
            (blockedBy, why) = ("noProject", await noProjectSaid(setup))
        } else if case .blocked(let block) = await analyses.runner.availability(of: descriptor) {
            (blockedBy, why) = (block.code, block.english)
        }
        // Ready only when the call would run: what it refuses comes first (QA 2026-11-14: "ready" beside
        // "components must be from 1 to 3"), then what blocks it.
        let availability = !problems.isEmpty ? "refused" : blockedBy == nil ? "ready" : "blocked"
        var output = CheckAnalysisTool.Output(
            analysis: id,
            sources: setup.sources.map { .init(id: $0.id.uuidString, title: $0.said, identity: $0.identity, facts: $0.facts) },
            band: setup.band, availability: availability, blockedBy: blockedBy, why: why,
            problems: problems, cautions: AnalysisTools.cautions(setup, in: viewer),
            call: AnalysisToolCall(tool: id, arguments: setup.toolArguments(in: viewer)))
        // A band given high to low is taken low first, and that is said (QA 2026-11-14: it was turned round unsaid).
        if case .array(let edges)? = given["band"], edges.count == 2, let a = Self.number(edges[0]), let b = Self.number(edges[1]), a > b {
            output.note = "band was given high to low, [\(NumberText.said(a)), \(NumberText.said(b))]: taken low first, as `call` has it."
        }
        // What an earlier run of the source gives, for what was not given (plan 68 T5): in `call` too, as the tool takes it.
        if !taken.isEmpty { output.fromRuns = taken.map { .init(parameter: $0.parameter, value: $0.value, run: $0.run) } }
        return output
    }

    func analysisListing() async -> AnalysisTools.Listing {
        let runner = analyses.runner
        var entries: [AnalysisTools.Entry] = []
        for descriptor in runner.catalog.all {
            entries.append(AnalysisTools.entry(descriptor, await runner.availability(of: descriptor)))
        }
        let kept: String
        if let open = projectSession.projects.open {
            kept = "In the project “\(open.entry.name)” (\(open.entry.place == .storage ? "your CANFAR storage" : "this Mac")): runs/<id>/run.json."
        } else {
            kept = "No project is open, and a run needs one: it is kept there, and none is made for it. open_project opens one; create_project with addOpen true makes one of what is open."
        }
        return AnalysisTools.Listing(analyses: entries, runsKept: kept)
    }

    func analysisRunsListing() -> ListAnalysisRunsTool.Output {
        guard let open = projectSession.projects.open else {
            return .init(project: nil, runs: [], note: "No project is open: runs are kept in one (open_project; create_project with addOpen true).")
        }
        let runs = open.project.runs.map { entry in
            ListAnalysisRunsTool.Entry(id: entry.id, analysis: entry.analysis, version: entry.version, engine: entry.engine,
                                       finishedAt: entry.finishedAt.formatted(.iso8601), sources: entry.sources,
                                       reusable: entry.cacheKey != nil, record: entry.failure == nil ? entry.record : "",
                                       summary: AnalysisRunsSection.told(entry, in: analysisWorkspace),
                                       failed: entry.failure?.text, call: failedCall(entry), by: entry.by?.rawValue)
        }
        return .init(project: open.entry.name, runs: runs,
                     note: runs.isEmpty ? "No run yet in this project." : "\(runs.count) run(s), oldest first.")
    }

    /// A failed run's request as the analysis tool would be called to ask it again.
    func failedCall(_ entry: SpecProject.Run) -> AnalysisToolCall? {
        guard let request = entry.request, let descriptor = analyses.runner.catalog[entry.analysis] else { return nil }
        // In the unit shown, as a tool takes them (plan 68 D2).
        let kept = (request.band?.unit ?? request.parametersUnit).flatMap { SpectralUnit.parse($0) ?? SpectralUnit.unit(withID: $0) }
        var arguments = AnalysisSetup.inShownUnit(AnalysisRunLoading.changed(request.parameters, of: descriptor), of: descriptor,
                                                  from: kept, viewer: analysisWorkspace)
        if descriptor.inputs.data == .spectrum, descriptor.inputs.count.upperBound == 1 {
            if let source = entry.sources.first { arguments["source"] = .string(source) }
        } else {
            arguments["sources"] = .array(entry.sources.map { .string($0) })
        }
        if let band = request.band { arguments["band"] = AnalysisSetup.toolBand(band, in: analysisWorkspace) }
        return AnalysisToolCall(tool: entry.analysis, arguments: arguments,
                                unit: AnalysisToolCall.unit(of: arguments, descriptor, in: analysisWorkspace))
    }

    func analysisRun(_ args: GetAnalysisRunTool.Args) async throws -> AnalysisTools.Run {
        let store = projectSession.projects
        guard store.open != nil else {
            throw ToolFailureReason.notOpen("No project is open: runs are read from the open one (list_projects).")
        }
        guard let run = await store.run(id: args.id) else {
            throw ToolFailureReason.invalidArgument("No run \(args.id) in the open project: list_analysis_runs lists them.")
        }
        let record = store.open?.project.runs.first { $0.id == args.id }?.record
        guard let descriptor = analyses.runner.catalog[run.analysis] else {
            return AnalysisTools.Run(run, withSeries: args.series == true, record: record)
        }
        let viewer = analysisWorkspace
        let setup = AnalysisRunLoading.setup(run, of: descriptor, in: viewer)
        return AnalysisTools.Run(run, withSeries: args.series == true, record: record,
                                 call: AnalysisRunLoading.toolCall(run, of: descriptor, in: viewer),
                                 remedies: { AnalysisRemedies.calls($0, for: setup, in: viewer) })
    }
}

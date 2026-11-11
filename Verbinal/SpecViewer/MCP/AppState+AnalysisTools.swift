// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CryptoKit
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
                    let made = ran.madeProject.map { " " + Analyses.said(made: $0) } ?? ""
                    return AutoAppliedAck.Extra(id: ran.outcome.run.id, note: AnalysisTools.sentence(ran.outcome) + made)
                } catch let failure as AnalysisFailure {
                    throw ProposalApplyError.backendError(failure.english)
                } catch let problem as Problem {
                    throw ProposalApplyError.backendError(problem.message)
                }
            },
            activity: activity)]
    }

    /// Every analysis an assistant runs comes through here: the panel shows
    /// it under way and says whose it is, as it does the person's own.
    private func runForAssistant(_ request: AnalysisToolRequest) async throws -> Analyses.Ran {
        if agentsService.followAgentActivity { specViewer.detailPane = .analyses }
        return try await analyses.inspector.run(forAssistant: request.request.analysis) { [analyses] in
            try await analyses.run(request.request, rerun: request.rerun)
        }
    }

    // MARK: - A call, resolved

    /// `args` as a request of `descriptor`: its source (`source`, else the
    /// one selected) with its file's checksum, its band (`band` in the unit
    /// shown, else the band selected), its parameters — checked against the
    /// descriptor, and refused when the analysis cannot run now.
    func prepareAnalysis(_ descriptor: AnalysisDescriptor, _ args: [String: JSONValue]) async throws -> AnalysisToolRequest {
        let viewer = specViewer
        let chosen = try analysisSources(descriptor, args)
        let unit = viewer.shownSpectralUnit
        var band: AnalysisBand?
        if let given = args["band"] {
            guard case .array(let edges) = given, edges.count == 2, let a = Self.number(edges[0]), let b = Self.number(edges[1]),
                  let unit else {
                throw ToolFailureReason.invalidArgument("band is [from, to] in the spectral unit Spec Viewer shows.")
            }
            band = AnalysisBand(lower: min(a, b), upper: max(a, b), unit: UnitText.machine(unit.label))
        } else if descriptor.inputs.band != .none, let selected = viewer.display.band, let unit {
            band = AnalysisBand(lower: selected.lowerBound, upper: selected.upperBound, unit: UnitText.machine(unit.label))
        }
        var parameters = args
        for name in ["source", "sources", "band", "rerun"] { parameters[name] = nil }
        var inputs: [AnalysisInput] = []
        for source in chosen {
            inputs.append(AnalysisInput(identity: source.identity, name: source.url.lastPathComponent, choice: source.choice,
                                        checksum: await Self.checksum(of: source.url)))
        }
        let request = AnalysisToolRequest(analysis: descriptor.id, inputs: inputs, band: band, parameters: parameters,
                                          rerun: args["rerun"] == .bool(true))
        let runner = analyses.runner
        do {
            _ = try runner.call(for: request.request)
        } catch {
            throw ToolFailureReason.invalidArgument(error.english)
        }
        if case .blocked(let block) = await runner.availability(of: descriptor) {
            throw block == .signedOut ? ToolFailureReason.authRequired : ToolFailureReason.invalidArgument(block.english)
        }
        return request
    }

    /// A source open in Spec Viewer, of any kind, as a run takes it.
    struct OpenSource: Identifiable, Equatable {
        let id: UUID
        let identity: String
        let url: URL
        let title: String
        /// A spectrum's choice shown.
        let choice: String?
        /// What tells it from others of its kind: the list's line under its title.
        let detail: String
    }

    /// The sources of `kind` open in Spec Viewer, in the list's order.
    static func openSources(of kind: AnalysisDescriptor.DataKind, in viewer: SpecViewerModel) -> [OpenSource] {
        switch kind {
        case .spectrum: viewer.sources.map {
            OpenSource(id: $0.id, identity: $0.identity, url: $0.url, title: $0.title, choice: $0.chosen, detail: $0.listDetail)
        }
        case .image: viewer.images.map {
            OpenSource(id: $0.id, identity: $0.identity, url: $0.url, title: $0.title, choice: nil, detail: $0.listDetail)
        }
        case .photometry: viewer.photometry.map {
            OpenSource(id: $0.id, identity: $0.identity, url: $0.url, title: $0.title, choice: nil, detail: $0.listDetail)
        }
        }
    }

    /// The sources a run takes (plan 55 2.10): those `sources` names (or
    /// `source`), else the one spectrum selected for an analysis of one,
    /// else those open of its kind, as many as it takes.
    func analysisSources(_ descriptor: AnalysisDescriptor, _ args: [String: JSONValue]) throws -> [OpenSource] {
        let inputs = descriptor.inputs
        let kind = inputs.data
        let open = Self.openSources(of: kind, in: specViewer)
        var named: [String] = []
        if case .array(let items)? = args["sources"] {
            named = items.compactMap { if case .string(let key) = $0 { key } else { nil } }
        } else if case .string(let key)? = args["source"] {
            named = [key]
        }
        let chosen: [OpenSource]
        if !named.isEmpty {
            chosen = try named.map { key in
                let k = key.trimmingCharacters(in: .whitespaces)
                guard let found = open.first(where: { $0.id.uuidString == k || ($0.id.uuidString.lowercased().hasPrefix(k.lowercased()) && k.count >= 4) })
                    ?? open.first(where: { $0.identity == k })
                    ?? open.first(where: { $0.title.caseInsensitiveCompare(k) == .orderedSame || $0.url.lastPathComponent == k }) else {
                    throw ToolFailureReason.invalidArgument("No \(kind.said.one) “\(key)” is open in Spec Viewer: get_spec_view lists them.")
                }
                return found
            }
        } else if kind == .spectrum, inputs.count.upperBound == 1 {
            guard let selected = specViewer.selected, let shown = open.first(where: { $0.id == selected.id }) else {
                throw ToolFailureReason.notOpen("No spectrum is open in Spec Viewer: open_spectrum opens one.")
            }
            chosen = [shown]
        } else {
            chosen = Array(open.prefix(inputs.count.upperBound))
        }
        guard inputs.count.contains(chosen.count) else {
            let count = inputs.count
            let needed = count.lowerBound == count.upperBound ? "\(count.lowerBound)" : "from \(count.lowerBound) to \(count.upperBound)"
            let said = count.upperBound == 1 ? kind.said.one : kind.said.several
            throw ToolFailureReason.invalidArgument("\(descriptor.title) takes \(needed) \(said); \(chosen.count) \(named.isEmpty ? "open in Spec Viewer" : "named"). open_spectrum opens more.")
        }
        return chosen
    }

    static func number(_ value: JSONValue) -> Double? {
        switch value {
        case .int(let number): Double(number)
        case .double(let number): number
        default: nil
        }
    }

    /// The SHA-256 of a source's file, read off the main actor: what makes
    /// an earlier run with the same data reusable.
    static func checksum(of url: URL) async -> String? {
        await Task.detached(priority: .utility) {
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
            return "sha256:" + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }.value
    }

    // MARK: - The read tools

    func analysisListing() async -> AnalysisTools.Listing {
        let runner = analyses.runner
        var entries: [AnalysisTools.Entry] = []
        for descriptor in runner.catalog.all {
            entries.append(AnalysisTools.entry(descriptor, await runner.availability(of: descriptor)))
        }
        let kept: String
        if let open = specViewer.projects.open {
            kept = "In the project “\(open.entry.name)” (\(open.entry.place == .storage ? "your CANFAR storage" : "this Mac")): runs/<id>/run.json."
        } else {
            kept = "No project is open: a run on CANFAR makes one named after its spectrum's target (in the person's storage when they have it) and opens it, so its runs are kept there. open_spec_project or create_spec_project first chooses another."
        }
        return AnalysisTools.Listing(analyses: entries, runsKept: kept)
    }

    func analysisRunsListing() -> ListAnalysisRunsTool.Output {
        guard let open = specViewer.projects.open else {
            return .init(project: nil, runs: [], note: "No project is open: runs are kept in one (open_spec_project, create_spec_project).")
        }
        let iso = ISO8601DateFormatter()
        let runs = open.project.runs.map {
            ListAnalysisRunsTool.Entry(id: $0.id, analysis: $0.analysis, version: $0.version, engine: $0.engine,
                                       finishedAt: iso.string(from: $0.finishedAt), sources: $0.sources,
                                       reusable: $0.cacheKey != nil, record: $0.record)
        }
        return .init(project: open.entry.name, runs: runs,
                     note: runs.isEmpty ? "No run yet in this project." : "\(runs.count) run(s), oldest first.")
    }

    func analysisRun(_ args: GetAnalysisRunTool.Args) async throws -> AnalysisTools.Run {
        let store = specViewer.projects
        guard store.open != nil else {
            throw ToolFailureReason.notOpen("No project is open: runs are read from the open one (list_spec_projects).")
        }
        guard let run = await store.run(id: args.id) else {
            throw ToolFailureReason.invalidArgument("No run \(args.id) in the open project: list_analysis_runs lists them.")
        }
        let record = store.open?.project.runs.first { $0.id == args.id }?.record
        return AnalysisTools.Run(run, withSeries: args.series == true, record: record)
    }
}

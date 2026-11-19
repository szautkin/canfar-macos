// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Remote Analysis's view tools (plan 69 D3): its workspace is its own, so
/// an assistant steers it with tools of its own — twins of Spec Viewer's,
/// over the one implementation each, which takes a screen. Its panes are its
/// own: these tools check, steer and say them beside the one view.
enum AnalysisViewTools {
    /// What `set_analysis_view` says of its panes (plan 69 D3).
    static let panesSaid = "`panel` what Remote Analysis's side pane shows — \"spectrum\" (the source and its marks), \"analyses\" (the Inspector) or \"project\" (the project open: its title, notes and where it is kept), and `analysesPart` which of its parts: \"analysis\" (the analyses, the chosen one's form, Run at its foot), \"result\" (the result on show) or \"runs\" (the project's runs)."

    static let panesSchema = #"""
    "panel": { "type": "string", "enum": ["spectrum", "analyses", "project"] },
    "analysesPart": { "type": "string", "enum": ["analysis", "result", "runs"] },
    """#

    /// `set_analysis_view`'s arguments: the one view's, and its panes.
    struct SetArgs: Decodable, Sendable {
        let view: SpecViewerTools.SetArgs
        let panel: String?
        let analysesPart: String?

        private enum Keys: String, CodingKey { case panel, analysesPart }

        init(from decoder: any Decoder) throws {
            view = try SpecViewerTools.SetArgs(from: decoder)
            let panes = try decoder.container(keyedBy: Keys.self)
            panel = try panes.decodeIfPresent(String.self, forKey: .panel)
            analysesPart = try panes.decodeIfPresent(String.self, forKey: .analysesPart)
        }
    }

    static let getView = AIToolDefinition.withStaticSchema(
        name: "get_analysis_view",
        description: "What Remote Analysis shows: as get_spec_view says of Spec Viewer, of the project's sources — the images, photometry and spectra open, the one selected, the display (units, range, band, smoothing, `tool`, the Marks filter, the line lists) and `marks` — and its panes: `panel` (spectrum, analyses or project) and `analysesPart` (analysis, result or runs). Runs work on what it shows: its selected source and its band. Read-only.",
        schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)

    static let setView = AIToolDefinition.withStaticSchema(
        name: "set_analysis_view",
        description: "Steer Remote Analysis as the person does — every control over and on its plot, as set_spec_view steers Spec Viewer, on the project's sources: `source`, `choice`, `spectralUnit`, `fluxUnit`, `range`, `fit`, `fluxRange`, `autoFlux`, `band` (what a run takes), `clearBand`, `showUncertainty`, `smooth`, `zoom`, `tool`, `markFilter`, `clearMarkFilter`, `stepMark`, `velocityFrom`, `redshift`, `lineLists`, `lineMedium` — and its panes: \(panesSaid) `reveal` brings the person's window to it. All or nothing: a value it does not have changes nothing. Answers the view. Live-applied; no proposal.",
        schema: SpecViewerTools.setSchema(more: panesSchema))

    static let getImage = AIToolDefinition.withStaticSchema(
        name: "get_analysis_image",
        description: "See what Remote Analysis shows: a picture of the selected spectrum, as get_spec_image draws Spec Viewer's — and, while the Analyses pane shows, as on screen, the result on show, named in the legend with its sources and run. The caption says the result too. Change the view with set_analysis_view. Capped to stay under the client's response limit.",
        schema: ViewerImageArgs.schema)

    static let setFacts = AIToolDefinition.withStaticSchema(
        name: "set_analysis_source_facts",
        description: "Say of a Remote Analysis source what its file does not say, or says otherwise — as its Source pane's menus do, and as set_spectrum_facts says it of Spec Viewer's: `medium`, `spectralUnit`, `frame`, `magnitudes`, each given back to the file's with \"file\". What you say is yours, the assistant's, shown with the robot; it is kept with the project and sent with every run on the source, part of its cache key — what a remedy that asks for a fact calls. Answers the view. Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            \#(SpecViewerTools.sourceSchema),
            \#(SetSpectrumFactsTool.factsSchema)
          },
          "additionalProperties": false
        }
        """#)

    static let getSpectrum = AIToolDefinition.withStaticSchema(
        name: "get_analysis_spectrum",
        description: "A Remote Analysis source's values, as get_spectrum gives Spec Viewer's: binned to at most `maxPoints` (default 500, up to 5000) over `range` [low, high] of its spectral axis or all of it, segment by segment while `maxPoints` allows (else one list along the axis, `merged: true`), each bin the mean of its measured points with the mean's σ; `units` \"display\" (the default: the units shown, for the selected source) or \"file\". For numbers to reason with — measurements come from the analyses, which work on the data itself. Never smoothed. Read-only.",
        schema: GetSpectrumTool.schema)

    static let annotate = AIToolDefinition.withStaticSchema(
        name: "annotate_analysis_spectrum",
        description: "Mark a spectrum in Remote Analysis, as annotate_spectrum marks Spec Viewer's: a `line` at a feature (\"Hα\"), a `band` over a stretch of the axis (x to `to`: a line's window, a continuum window), or a `callout` / `text` label at a place and `flux`, `x` (and `to`) in `unit` (the unit shown when omitted). The mark is kept with the file, as a wavelength: it shows wherever the file is open. Shown as an assistant's. Change its words or look, pick it out, remove or clear marks with the shared mark tools, `viewer: \"spec\"` and `target` its file (get_analysis_view's sources). Live-applied; no proposal.",
        schema: SpecMarkTools.annotateSchema)

    static let listMarks = AIToolDefinition.withStaticSchema(
        name: "list_analysis_spectrum_annotations",
        description: "The marks on a Remote Analysis source in order along its axis, as list_spectrum_annotations lists Spec Viewer's — each with its id, words, place (a band's two ends) in `unit` (the unit shown when omitted) and whose it is; `total` counts them all. `query`, `kind`, `author` look for some, as the Marks list's search does; `allSources` also looks in the project's other sources (`elsewhere`). Steer what the person sees with set_analysis_view's `markFilter` and `stepMark`. Read-only.",
        schema: GetSpecMarksTool.schema)

    static let export = AIToolDefinition.withStaticSchema(
        name: "export_analysis_spectrum",
        description: "Export Remote Analysis's selected source (select another with set_analysis_view `source`) as its Export sheet does, to the person's Downloads, as export_spectrum exports Spec Viewer's: `what` \"figure\" (the plot as drawn, on an annotated plate in the style last chosen in an Export sheet; `format` png or pdf, `scale` 1–4, `marks`, `dark`, `annotate`) or \"data\" (`format` ecsv or csv, in the units shown or the file's with `units: \"file\"`); `region` \"whole\", \"view\", \"band\", \"mark\" (around `mark`, by id) or \"range\" (`range` in the unit shown). Proposal-gated; once applied, the answer's `file` is the path it wrote.",
        schema: ExportSpectrumTool.schema)
}

/// What `get_analysis_view` and `set_analysis_view` answer: the one view's
/// answer, and Remote Analysis's panes beside it (plan 69 D3).
struct AnalysisViewSnapshot: Encodable, Sendable {
    let view: SpecViewSnapshot
    /// What the side pane shows: "spectrum" (the source, its marks), "analyses" (the Inspector) or "project".
    let panel: String
    /// The Analyses pane's part: "analysis", "result" or "runs" (plan 59 3.1).
    let analysesPart: String

    private enum Keys: String, CodingKey { case panel, analysesPart }

    func encode(to encoder: any Encoder) throws {
        try view.encode(to: encoder)
        var panes = encoder.container(keyedBy: Keys.self)
        try panes.encode(panel, forKey: .panel)
        try panes.encode(analysesPart, forKey: .analysesPart)
    }
}

extension AppState {
    /// Remote Analysis, as its tools steer it: its workspace.
    var analysisScreen: WorkspaceScreen {
        WorkspaceScreen(workspace: remoteAnalysis.workspace, mode: .remoteAnalysis, nothingOpen: "No spectrum is open in Remote Analysis: add_to_project adds one to the project open, open_project opens a project, create_project starts one")
    }

    /// What Remote Analysis shows, its panes beside the one view.
    func analysisSnapshot() -> AnalysisViewSnapshot {
        AnalysisViewSnapshot(view: snapshot(of: analysisScreen), panel: remoteAnalysis.detailPane.rawValue,
                             analysesPart: analyses.inspector.part.rawValue)
    }

    func makeAnalysisViewTools() -> [any AITool] {
        [makeGetView(AnalysisViewTools.getView) { $0.analysisSnapshot() },
         makeSetView(AnalysisViewTools.setView, { $0.analysisScreen }, view: { $0.view },
                     more: { state, args, change in state.steerPanes(args, into: &change) },
                     answer: { state, _ in state.analysisSnapshot() }),
         ViewerImageTool(definition: AnalysisViewTools.getImage) { [weak self] maxSide in
             guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
             return try await MainActor.run { try self.picture(of: self.analysisScreen, maxSide: maxSide, overlay: self.resultOverlay) }
         },
         makeSetFacts(AnalysisViewTools.setFacts) { $0.analysisScreen },
         makeGetSpectrum(AnalysisViewTools.getSpectrum) { $0.analysisScreen },
         makeAnnotate(AnalysisViewTools.annotate) { $0.analysisScreen },
         makeListMarks(AnalysisViewTools.listMarks) { $0.analysisScreen },
         ExportSpectrumTool(definition: AnalysisViewTools.export, screen: RemoteAnalysisModel.names.screen)]
    }

    /// What Remote Analysis's view proposals do once the person allows them.
    func makeAnalysisViewAppliers(activity: AgentActivityStore) -> [any ProposalApplier] {
        [makeExportApplier(kind: AnalysisViewTools.export.name, activity: activity) { $0.analysisScreen }]
    }

    /// The side pane and the Analyses part `args` asks for, checked before
    /// anything changes, applied with the rest and put back with it; why
    /// not, or nil.
    private func steerPanes(_ args: AnalysisViewTools.SetArgs, into change: inout ScreenChange) -> String? {
        let tile = remoteAnalysis, inspector = analyses.inspector
        if let text = args.panel {
            guard let panel = RemoteAnalysisModel.DetailPane(rawValue: text) else { return "panel is spectrum, analyses or project" }
            if panel == .project, projectSession.projects.open == nil { return "No project is open: the project panel shows the one open" }
            change.apply.append { tile.detailPane = panel }
        }
        if let text = args.analysesPart {
            guard let part = AnalysisInspectorModel.Part(rawValue: text) else { return "analysesPart is analysis, result or runs" }
            change.apply.append { inspector.part = part }
        }
        let before = (pane: tile.detailPane, part: inspector.part)
        change.putBack = {
            tile.detailPane = before.pane
            inspector.part = before.part
        }
        return nil
    }
}

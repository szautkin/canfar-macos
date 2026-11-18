// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Remote Analysis's view tools (plan 69 D3): its workspace is its own, so
/// an assistant steers it with tools of its own — twins of Spec Viewer's,
/// over the one implementation each, which takes a screen.
enum AnalysisViewTools {
    /// What `set_analysis_view` says of its panes (plan 69 D3).
    static let panesSaid = "`panel` what Remote Analysis's side pane shows — \"spectrum\" (the source and its marks), \"analyses\" (the Inspector) or \"project\" (the project open: its title, notes and where it is kept), and `analysesPart` which of its parts: \"analysis\" (the analyses, the chosen one's form, Run at its foot), \"result\" (the result on show) or \"runs\" (the project's runs)."

    static let panesSchema = #"""
    "panel": { "type": "string", "enum": ["spectrum", "analyses", "project"] },
    "analysesPart": { "type": "string", "enum": ["analysis", "result", "runs"] },
    """#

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
}

extension AppState {
    func makeAnalysisViewTools() -> [any AITool] {
        [makeGetView(AnalysisViewTools.getView) { $0.analysisScreen },
         makeSetView(AnalysisViewTools.setView) { $0.analysisScreen },
         ViewerImageTool(definition: AnalysisViewTools.getImage) { [weak self] maxSide in
             guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
             return try await MainActor.run { try self.picture(of: self.analysisScreen, maxSide: maxSide) }
         },
         makeSetFacts(AnalysisViewTools.setFacts) { $0.analysisScreen }]
    }
}

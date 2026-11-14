// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Spec Viewer's tools (plan 55 tier 1.6): whatever the person can do in it,
/// an assistant can — open, read, steer and close — each change live and
/// answered with the view it left.
enum SpecViewerTools {
    struct OpenArgs: Decodable, Sendable {
        let path: String?
        let downloaded_observation_id: String?
        /// One of the record's files on this Mac by name — its `_x1d` beside
        /// the `_flt` that is its main file (plan 55 1.5).
        let file: String?
        /// "fits": the FITS Viewer's table on show (its Open in Spec Viewer);
        /// "cube": the Cube Viewer's spectrum probe (its Send to Spec Viewer).
        let fromViewer: String?
        /// With `fromViewer: "cube"`: a circle or box mark, whose mean spectrum is sent.
        let mark: String?
        let choice: String?
        /// What the file does not say, said as it opens (plan 59 M4), as set_spectrum_facts takes it.
        let medium: String?
        let spectralUnit: String?
        let frame: String?
        let magnitudes: String?
        /// While a project is open, what opens goes into it: only when the
        /// call says so (plan 67 4b decision 3).
        let addToProject: Bool?
        /// A run of the open project, by its id: its product that is a spectrum (plan 66 piece 0).
        var run: String? = nil
        /// Which of the run's products, by its name (`table`) or its file's; the one spectrum product when absent.
        var product: String? = nil

        var facts: SetSpectrumFactsTool.Facts {
            SetSpectrumFactsTool.Facts(medium: medium, spectralUnit: spectralUnit, frame: frame, magnitudes: magnitudes)
        }
    }

    struct SetArgs: Decodable, Sendable {
        let source: String?
        let choice: String?
        let spectralUnit: String?
        let fluxUnit: String?
        let range: [Double]?
        let fit: Bool?
        let fluxRange: [Double]?
        let autoFlux: Bool?
        let band: [Double]?
        let clearBand: Bool?
        let showUncertainty: Bool?
        /// What the plot draws smoothed (plan 66 P3), by `SpectrumSmoothing.id`.
        var smooth: String? = nil
        let zoom: String?
        let tool: String?
        let panel: String?
        /// The Analyses pane's part (plan 59 3.1): analysis, result or runs.
        let analysesPart: String?
        let markFilter: MarkFilterArgs?
        let clearMarkFilter: Bool?
        let stepMark: String?
        /// A line mark, by its id or label: the axis in km/s from it (plan 65).
        var velocityFrom: String? = nil
        let redshift: Double?
        let lineLists: [String]?
        let lineMedium: String?
        let reveal: Bool?
    }

    struct MarkFilterArgs: Decodable, Sendable { let text: String?; let kind: String?; let author: String? }

    static let markFilterSchema = #""markFilter": { "type": "object", "properties": { "text": { "type": "string", "description": "Words of a label or a place (\"Hα\", \"Ha\", \"656\")." }, "kind": { "type": "string", "enum": ["all", "lines", "bands", "labels"] }, "author": { "type": "string", "enum": ["anyone", "mine", "assistant"] } }, "additionalProperties": false }"#

    struct SourceArgs: Decodable, Sendable {
        let source: String?
    }

    struct SpectrumArgs: Decodable, Sendable {
        let source: String?
        let range: [Double]?
        let maxPoints: Int?
        /// "display" (the default) or "file".
        let units: String?
    }

    struct SpectrumOutput: Encodable, Sendable {
        let source: String
        let title: String
        let spectralUnit: String
        let fluxUnit: String
        /// Points in the spectrum (or the range asked), before binning.
        let points: Int
        /// One array per segment (an echelle order) — or, when `merged`, one
        /// array along the axis; each bin the mean of `points` measured
        /// points, σ the mean's, √Σσ²/n.
        let segments: [[Spectrum1D.Bin]]
        let binned: Bool
        /// Fewer bins were asked for than there are segments in range: they
        /// were binned across the segments, by place on the axis (plan 61 T5).
        let merged: Bool
    }

    /// How every tool names a source (plan 59 0.2): `SourceKey`'s one rule.
    static let sourceKeyRule = "its id (or its start, 4 characters or more), a spectrum's 0-based index, its identity, or its title or file name in any case — a key two sources share is refused, naming both"
    static let sourceSchema = #""source": { "type": "string", "description": "A source — \#(sourceKeyRule); omit for the one selected." }"#

    static func open(_ perform: @escaping @Sendable (OpenArgs) async -> Result<SpecViewSnapshot, ToolFailureReason>) -> LiveViewTool<OpenArgs, SpecViewSnapshot> {
        LiveViewTool(definition: .withStaticSchema(
            name: "open_spectrum",
            description: "Open a spectrum in Spec Viewer AND bring the person's window to it. Give `path` (an absolute local path, e.g. from list_local_folder), `downloaded_observation_id` (a Research record: its main file, or `file`, any of its files on this Mac by name — list_downloaded_observations `files` — as Research's Open In does), or `fromViewer`: \"fits\" opens the FITS Viewer's table on show (its Open in Spec Viewer button), \"cube\" sends the Cube Viewer's spectrum probe on the cube's spectral axis (its Send to Spec Viewer), or with `mark` (a circle's or box's id, list_cube_annotations) the mean spectrum of the spaxels inside it, blanked ones left out, in the cube's unit (the mark's Send Its Spectrum to Spec Viewer; a cube held in memory only). Reads FITS tables (HST _x1d, JWST x1d, SDSS), images of rows (CFHT ESPaDOnS), separate flux, wavelength and blaze images (CFHT SPIRou `e` files: each fibre divided by its blaze, the default, and as extracted), 1D images with a wavelength WCS, cubes of one pointing along a spectral axis (JCMT ACSIS: frequency as written, σ from VARIANCE), and CSV or ECSV tables — also an image (a FITS file with a 2D image, not a spectrum: its header's facts) or a photometry table (a band column, flux densities or AB magnitudes: an SED), each a source of the analyses, listed apart in `images` and `photometry` (plan 55 2.10); a file with several spectra (an ESPaDOnS product's four) opens on the first — `choice` picks another by id or name. `run` (a run of the open project, list_analysis_runs) opens the product it kept that is a spectrum — Stack epochs' stack and each epoch, Normalize continuum's normalized spectrum, the spectrum and its continuum — as the person's Open in Spec Viewer does, `product` naming one by its name or file when the run kept several; it says the run that made it (`madeBy`). A file already open is selected, not opened again. While a project is open (list_projects `open`), Spec Viewer shows its members only: a file not in it yet opens only with `addToProject: true`, which adds it — say so to the person; the bar names you as who added it. `medium`, `spectralUnit`, `frame` and `magnitudes` say what the file does not, as set_spectrum_facts does, once it is open. Answers the view, with what was read, every assumption made (a unit the file did not say) and whose each fact is. Live-applied; no proposal.",
            schema: #"""
            {
              "type": "object",
              "properties": {
                "path": { "type": "string", "minLength": 1, "description": "Absolute path of a local file." },
                "downloaded_observation_id": { "type": "string", "description": "A Research record's id (or its start), publisher id, or observation id." },
                "file": { "type": "string", "minLength": 1, "description": "With downloaded_observation_id: which of its files on this Mac, by name (e.g. \"ofhjnq010_x1d.fits\"); its main file when absent." },
                "fromViewer": { "type": "string", "enum": ["fits", "cube"], "description": "The FITS Viewer's table on show, or the Cube Viewer's spectrum probe." },
                "mark": { "type": "string", "description": "With fromViewer \"cube\": a circle or box mark's id; its region's mean spectrum is sent." },
                "choice": { "type": "string", "description": "Which of the file's spectra to show, by id or name (e.g. \"UnNormalized\")." },
                "addToProject": { "type": "boolean", "description": "With a project open: add the file to it. Without it, a file not in the project is refused." },
                "run": { "type": "string", "description": "A run of the open project, by its id: opens its product that is a spectrum." },
                "product": { "type": "string", "description": "With `run`: which product, by its name (\"table\") or its file's." },
                \#(SetSpectrumFactsTool.factsSchema)
              },
              "additionalProperties": false
            }
            """#), perform: perform)
    }

    static func get(_ snapshot: @escaping @Sendable () async -> SpecViewSnapshot) -> GetSpecViewTool {
        GetSpecViewTool(snapshot: snapshot)
    }

    static func set(_ perform: @escaping @Sendable (SetArgs) async -> Result<SpecViewSnapshot, ToolFailureReason>) -> LiveViewTool<SetArgs, SpecViewSnapshot> {
        LiveViewTool(definition: .withStaticSchema(
            name: "set_spec_view",
            description: "Steer Spec Viewer as the person does — every control over and on its plot. All optional: `source` selects a source; `choice` shows another of its spectra; `spectralUnit` (Å, nm, µm, cm-1, GHz, MHz, keV… or \"file\") and `fluxUnit` (Jy, mJy, erg s⁻¹ cm⁻² Å⁻¹, AB mag… — one the flux converts to — or \"file\") change only what is shown, never the data; `range` [low, high] shows that stretch of the spectral axis in the shown unit, `fit` all of it; `fluxRange` [low, high] fixes the flux shown, `autoFlux` gives it back; `band` [low, high] selects a band (the ⌘-drag), `clearBand` clears it; `showUncertainty` the ±1σ band; `smooth` what the plot draws smoothed, for the eye — \"none\", \"hanning\" (¼ ½ ¼), \"boxcar3\", \"boxcar5\" or \"boxcar9\" (channels), \"gaussian2\", \"gaussian3\", \"gaussian5\" or \"gaussian10\" (FWHM in channels): the cursor's σ is the smoothed one's, and runs, the data exported and get_spectrum take the spectrum as read; `zoom` \"in\" or \"out\" around the middle of the view (the toolbar's magnifiers, ⌘+ and ⌘−); `tool` what a drag on the plot does for the person — \"move\", \"band\" (Select Band) or \"line\" (Mark Line); `panel` what the side pane shows — \"spectrum\" (the source and its marks), \"analyses\" (the Inspector) or \"project\" (the project open: its title, notes and where it is kept), and `analysesPart` which of its parts: \"analysis\" (the analyses, the chosen one's form, Run at its foot), \"result\" (the result on show) or \"runs\" (the project's runs); `markFilter` the Marks list's search the person sees — `text` (words of a label or a place), `kind`, `author` — and the plot shows the rest faint, `clearMarkFilter` clears it; `stepMark` \"next\" or \"previous\" picks out the next mark the filter lets through along the axis and brings it into view (the list's ‹ ›); `lineLists` the line lists laid over the spectrum by id (list_line_lists; [] hides them), `redshift` the z they are drawn at, `lineMedium` \"air\", \"vacuum\" or \"file\" (the spectrum's, else vacuum). `reveal` brings the window to Spec Viewer. Answers the view, with the marks' count. Live-applied; no proposal.",
            schema: #"""
            {
              "type": "object",
              "properties": {
                \#(sourceSchema),
                "choice": { "type": "string" },
                "spectralUnit": { "type": "string", "description": "A unit's label (nm, Å, GHz…), \"file\", or a velocity axis by its words — \"km/s radio LSRK\" — of those get_spec_view's velocityAxes offers: from the rest the file names, in a convention and a frame. A run's band and a mark keep the spectrum's own unit." },
                "fluxUnit": { "type": "string" },
                "range": { "type": "array", "items": { "type": "number" }, "minItems": 2, "maxItems": 2 },
                "fit": { "type": "boolean" },
                "fluxRange": { "type": "array", "items": { "type": "number" }, "minItems": 2, "maxItems": 2 },
                "autoFlux": { "type": "boolean" },
                "band": { "type": "array", "items": { "type": "number" }, "minItems": 2, "maxItems": 2 },
                "clearBand": { "type": "boolean" },
                "showUncertainty": { "type": "boolean" },
                "smooth": { "type": "string", "enum": ["none", "hanning", "boxcar3", "boxcar5", "boxcar9", "gaussian2", "gaussian3", "gaussian5", "gaussian10"] },
                "zoom": { "type": "string", "enum": ["in", "out"] },
                "tool": { "type": "string", "enum": ["move", "band", "line"] },
                "panel": { "type": "string", "enum": ["spectrum", "analyses", "project"] },
                "analysesPart": { "type": "string", "enum": ["analysis", "result", "runs"] },
                \#(markFilterSchema),
                "clearMarkFilter": { "type": "boolean" },
                "stepMark": { "type": "string", "enum": ["next", "previous"] },
                "velocityFrom": { "type": "string", "description": "A line mark of the source, by its id or label: shows the axis in km/s from it — the rest of a spectrum whose file names none, in its own medium. velocityAxes then offers its conventions and frames." },
                "redshift": { "type": "number", "minimum": -0.5, "maximum": 15 },
                "lineLists": { "type": "array", "items": { "type": "string" } },
                "lineMedium": { "type": "string", "enum": ["air", "vacuum", "file"] },
                "reveal": { "type": "boolean" }
              },
              "additionalProperties": false
            }
            """#), perform: perform)
    }

    static func close(_ perform: @escaping @Sendable (SourceArgs) async -> Result<SpecViewSnapshot, ToolFailureReason>) -> LiveViewTool<SourceArgs, SpecViewSnapshot> {
        LiveViewTool(definition: .withStaticSchema(
            name: "close_spectrum",
            description: "Close a source in Spec Viewer — a spectrum, an image or photometry — as its Close menu item does. Answers the view. Live-applied; no proposal.",
            schema: #"""
            {
              "type": "object",
              "properties": { \#(sourceSchema) },
              "additionalProperties": false
            }
            """#), perform: perform)
    }
}

/// `get_spec_view`: what Spec Viewer shows.
struct GetSpecViewTool: JSONReadTool {
    typealias Args = EmptyArgs
    let definition = AIToolDefinition.withStaticSchema(
        name: "get_spec_view",
        description: "What Spec Viewer shows: whether it is on screen, the images open (`images`: each one's header facts — size, object, filter, time, exposure, centre, pixel scale) and the photometry tables (`photometry`: each band's point and σ), `selected` and `selectedKind` (spectrum, image or photometry), the spectra open (`sources`, each with its choices, how it was read, its units, size, range, air or vacuum, a velocity correction already applied, and every assumption made), the one selected, and the display — units, the range and flux range shown, the band selected, the ±1σ band, the smoothing the plot is drawn with (`smoothing`, `smoothed`), what a drag on the plot does (`tool`), the Marks list's filter, and the line lists drawn (`lineLists`, `redshift`, `lineMedium`) — and `marks`: the selected source's count, how many the filter lets through, and the one picked out. Read-only.",
        schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)
    let snapshot: @Sendable () async -> SpecViewSnapshot
    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> SpecViewSnapshot { await snapshot() }
}

/// `get_spectrum`: a source's values, binned.
struct GetSpectrumTool: JSONReadTool {
    typealias Args = SpecViewerTools.SpectrumArgs
    typealias Output = SpecViewerTools.SpectrumOutput
    let definition = AIToolDefinition.withStaticSchema(
        name: "get_spectrum",
        description: "A Spec Viewer source's values, binned to at most `maxPoints` (default 500, up to 5000) — never more — over `range` [low, high] of its spectral axis or all of it: segment by segment (one per echelle order) while `maxPoints` is at least the number of segments in range, else one list across them by place on the axis, said by `merged: true`. Each bin is the mean of its measured points, with the mean's σ. `units`: \"display\" (the default: the units shown, for the selected source) or \"file\". For numbers to reason with — measurements come from the analyses, which work on the data itself. Never smoothed: the plot's smoothing is the view's (get_spec_view's `smoothing`). Read-only.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            \#(SpecViewerTools.sourceSchema),
            "range": { "type": "array", "items": { "type": "number" }, "minItems": 2, "maxItems": 2 },
            "maxPoints": { "type": "integer", "minimum": 1, "maximum": 5000 },
            "units": { "type": "string", "enum": ["display", "file"] }
          },
          "additionalProperties": false
        }
        """#)
    let read: @Sendable (Args) async throws -> Output
    func handle(_ args: Args, context: AIToolContext) async throws -> Output { try await read(args) }
}

/// `list_line_lists`: the lists Spec Viewer lays over a spectrum.
struct ListLineListsTool: JSONReadTool {
    typealias Args = EmptyArgs
    struct Line: Encodable, Sendable { let name: String; let vacuumAngstrom: Double; let airAngstrom: Double; let kind: String }
    struct List: Encodable, Sendable {
        let id: String
        let title: String
        let summary: String
        let source: String
        let shown: Bool
        let lines: [Line]
    }
    struct Output: Encodable, Sendable { let lists: [List] }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_line_lists",
        description: "The line lists Spec Viewer lays over a spectrum (its Lines menu): each with its id, title, what it is for, where its wavelengths come from, whether it is shown, and its lines — name, rest wavelength in vacuum and in air (Å), emission or absorption. Show them with set_spec_view `lineLists` at a `redshift`; keep one as a mark with annotate_spectrum. Read-only.",
        schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)
    let shown: @Sendable () async -> [String]

    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output {
        let on = await shown()
        return Output(lists: SpectralLineLists.all.map { list in
            List(id: list.id, title: list.title, summary: list.summary, source: list.source, shown: on.contains(list.id),
                 lines: list.lines.map {
                     Line(name: $0.name, vacuumAngstrom: $0.vacuum * 1e10,
                          airAngstrom: (AirVacuum.air(fromVacuum: $0.vacuum) * 1e10 * 1000).rounded() / 1000, kind: $0.kind.rawValue)
                 })
        })
    }
}

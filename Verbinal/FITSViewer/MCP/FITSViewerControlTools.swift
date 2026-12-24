// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// FITS-viewer control tools — read the active tab's render state, adjust
/// stretch/colormap/zoom, jump to sky coordinates, probe pixels, and manage
/// sky bookmarks. Capability closures are injected by the app at wiring
/// time; the tools themselves stay UI-framework-free.

// MARK: - get_fits_view

/// Read the active FITS-viewer tab's full render/view state.
struct GetFITSViewTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable, DocumentStateReporting {
        /// Deprecated (plan 38, the person's decision 2026-10-13): kept for
        /// instructions written before `state`; to be deleted.
        let isOpen: Bool
        /// The active tab's document: `empty`, `opening`, `failed` or `open`.
        var state: String?
        /// Why it failed, when `state` is `failed`.
        var problem: String?
        let filePath: String?
        /// Where it came from, as every device knows it — `vos:<path>` for
        /// the person's storage, `caom:` for a Research record — as
        /// get_spec_view gives it; nil for a file only this Mac has (QA 79, 79-T-1).
        var identity: String?
        let hduIndex: Int?
        let imageWidth: Int?
        let imageHeight: Int?
        let stretch: String?
        let colormap: String?
        let minCut: Double?
        let maxCut: Double?
        let zoom: Double?
        let rotationRadians: Double?
        let crosshair: Crosshair?
        let openTabPaths: [String]
        let activeTabIndex: Int?
        /// "spectrum" or "table" when the tab shows a table rather than an
        /// image — `get_fits_spectrum` reads it; absent for an image.
        var shows: String?
        /// Select Area is armed: the person's next drag draws a box.
        /// Deprecated (plan 38, the person's decision 2026-10-13): kept for
        /// instructions written before `canvasTool`; to be deleted.
        var selectingArea: Bool?
        /// What a drag on the image does: `pan`, `selectArea` or `draw`
        /// (plan 38) — one at a time.
        var canvasTool: String?
        /// Nothing open: the tools that open an image (plan 74 A-B4).
        var next: String?

        static let nothingOpen = "Nothing is open in FITS Viewer: open_fits_file opens a downloaded observation's image, open_local_file a file on this Mac, open_vospace_file one in storage"

        /// `isOpen: false`. Tabs whose load failed still list their paths,
        /// so `openTabPaths` stays index-aligned with `activeTabIndex`.
        static func notOpen(openTabPaths: [String] = [], activeTabIndex: Int? = nil) -> Output {
            Output(isOpen: false, filePath: nil, hduIndex: nil, imageWidth: nil, imageHeight: nil,
                   stretch: nil, colormap: nil, minCut: nil, maxCut: nil, zoom: nil,
                   rotationRadians: nil, crosshair: nil, openTabPaths: openTabPaths, activeTabIndex: activeTabIndex)
        }

        /// `x`/`y` are the 0-based FITS array indices of the pixel under
        /// the crosshair — the convention `probe_fits_pixel` takes.
        struct Crosshair: Encodable, Sendable {
            let x: Int
            let y: Int
            let raDeg: Double?
            let decDeg: Double?
            let value: String
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_fits_view",
        description: "Read the active FITS-viewer tab's full render/view state: file path, HDU, image dimensions in pixels, stretch, colormap, cut levels (in pixel values), zoom factor, rotation (radians), crosshair position (0-based FITS array pixel, same convention as probe_fits_pixel, + RA/Dec in degrees when a WCS is present), and the list of open tabs. `openTabPaths` has one entry per tab, index-aligned with `activeTabIndex` and set_fits_view `tabIndex`. `state` is the active tab's document — `empty`, `opening`, `failed` (with `problem`) or `open`; `shows` is \"spectrum\" or \"table\" when it shows a table rather than an image (read it with get_fits_spectrum). `canvasTool` says what a drag on the image does: `pan`, `selectArea` or `draw` (one at a time). Deprecated, to be deleted: `isOpen` — read `state`; `selectingArea` — read `canvasTool`.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    let snapshot: @Sendable () async -> Output

    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output {
        await snapshot()
    }
}

// MARK: - set_fits_view

/// Adjust the active FITS-viewer tab's render parameters. Live-applied,
/// no proposal — the user sees the effect immediately.
struct SetFITSViewTool: AITool {
    static let verbClass: VerbClass = .viewState
    static let agentSafe: Bool = true

    struct Args: Decodable, Sendable {
        let stretch: String?
        let colormap: String?
        let minCut: Double?
        let maxCut: Double?
        let zoom: Double?
        let fitToWindow: Bool?
        let northUp: Bool?
        let tabIndex: Int?
        var selectArea: Bool?
    }

    struct Output: Encodable, Sendable {
        let applied: Bool
        let message: String?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "set_fits_view",
        description: "Adjust the active FITS-viewer tab's render state. All fields are optional; provide only what should change. Cut levels are pixel values, zoom is a magnification factor (1 = 100%). Pass `tabIndex` to switch the active tab before applying. `selectArea` arms Select Area for the person, as its toolbar button does: their next drag on the image draws a box and opens Export Figure on it (false puts it down). To export a box yourself, use export_fits_figure with `region: box`. Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "stretch":     { "type": "string", "enum": ["linear", "log", "sqrt", "squared", "asinh"], "description": "Intensity stretch function." },
            "colormap":    { "type": "string", "enum": ["grayscale", "inverted", "heat", "cool", "viridis", "inferno", "magma", "plasma"], "description": "Colormap name." },
            "minCut":      { "type": "number", "description": "Lower cut level, as a pixel value." },
            "maxCut":      { "type": "number", "description": "Upper cut level, as a pixel value." },
            "zoom":        { "type": "number", "exclusiveMinimum": 0, "description": "Magnification factor (1 = 100%)." },
            "fitToWindow": { "type": "boolean", "description": "Fit the image to the window (overrides zoom)." },
            "northUp":     { "type": "boolean", "description": "Rotate the view so north is up (requires a WCS solution)." },
            "tabIndex":    { "type": "integer", "minimum": 0, "description": "Switch to this open tab (0-based) before applying." },
            "selectArea":  { "type": "boolean", "description": "Arm (true) or put down (false) Select Area for the person." }
          },
          "additionalProperties": false
        }
        """#
    )

    /// Returns an error message on failure, or nil when applied cleanly.
    let apply: @Sendable (Args) async -> String?

    func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
        let args: Args
        do {
            args = try decodedArguments(Args.self, from: arguments)
        } catch {
            return .failed(.invalidArgument(ArgumentProblem.said(error)))
        }
        if let message = await apply(args) {
            return .failed(.invalidArgument(message))
        }
        do {
            let bytes = try JSONEncoder().encode(Output(applied: true, message: nil))
            return .data(bytes)
        } catch {
            return .failed(.backendError(errorWords(error)))
        }
    }
}

// MARK: - fits_goto_coordinate

/// Center the active FITS view on a sky coordinate and place the
/// crosshair there. Requires an open image with a WCS solution.
struct FITSGotoCoordinateTool: AITool {
    static let verbClass: VerbClass = .viewState
    static let agentSafe: Bool = true

    struct Args: Decodable, Sendable {
        let raDeg: Double
        let decDeg: Double
    }

    struct Output: Encodable, Sendable {
        let applied: Bool
        let onImage: Bool
        let message: String?
        /// 0-based FITS pixel the position maps to, when it has one.
        var pixelX: Double? = nil
        var pixelY: Double? = nil
    }

    /// What the viewer's Go To came to, as the tool reports it.
    enum Result: Sendable {
        case centred
        case offImage(x: Double, y: Double, whereItFalls: String)
        case unplaceable
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "fits_goto_coordinate",
        description: "Center the active FITS view on (RA, Dec) in degrees and place the crosshair there — the viewer's Go To, with the same answer. Requires an open image with a WCS solution. Off the image the view does not move and the reply says `onImage: false`, where the position falls (e.g. \"320 px left of the image\") and its pixel. Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "required": ["raDeg", "decDeg"],
          "properties": {
            "raDeg":  { "type": "number", "minimum": 0,   "exclusiveMaximum": 360 },
            "decDeg": { "type": "number", "minimum": -90, "maximum": 90 }
          },
          "additionalProperties": false
        }
        """#
    )

    /// nil = no image with a WCS is open.
    let goTo: @Sendable (Double, Double) async -> Result?

    /// Why this is no position on the sky. The schema's ranges are not
    /// enforced for numbers.
    static func positionProblem(raDeg: Double, decDeg: Double) -> String? {
        if !(raDeg >= 0 && raDeg < 360) { return "raDeg must be in 0..<360" }
        if !(decDeg >= -90 && decDeg <= 90) { return "decDeg must be in -90...90" }
        return nil
    }

    func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
        let args: Args
        do {
            args = try JSONDecoder().decode(Args.self, from: arguments)
        } catch {
            return .failed(.invalidArgument(ArgumentProblem.said(error)))
        }
        if let problem = Self.positionProblem(raDeg: args.raDeg, decDeg: args.decDeg) {
            return .failed(.invalidArgument(problem))
        }
        guard let result = await goTo(args.raDeg, args.decDeg) else {
            return .failed(.notOpen("No FITS image with a WCS solution is open"))
        }
        let position = String(format: "(%.4f, %.4f)", args.raDeg, args.decDeg)
        let body: Output
        switch result {
        case .centred:
            body = Output(applied: true, onImage: true, message: nil)
        case .offImage(let x, let y, let whereItFalls):
            body = Output(applied: false, onImage: false,
                          message: "\(position) falls \(whereItFalls); view not moved.",
                          pixelX: x, pixelY: y)
        case .unplaceable:
            body = Output(applied: false, onImage: false,
                          message: "\(position) has no pixel on this image (the far side of its projection); view not moved.")
        }
        do {
            return .data(try JSONEncoder().encode(body))
        } catch {
            return .failed(.backendError(errorWords(error)))
        }
    }
}

// MARK: - probe_fits_pixel

/// Read one pixel of the active FITS image: its value plus the RA/Dec it
/// maps to when a WCS is present.
struct ProbeFITSPixelTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        let x: Int
        let y: Int
    }

    struct Output: Encodable, Sendable {
        let x: Int
        let y: Int
        let value: Double?
        let raDeg: Double?
        let decDeg: Double?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "probe_fits_pixel",
        description: "Read one pixel of the active FITS image by 0-based FITS array coordinate (same convention as astropy all_pix2world origin=0). x is the column, y is the stored image row (y=0 is the first row in the file, not the top of the displayed canvas). Returns the pixel value (nil for blank/NaN) and RA/Dec in degrees when a WCS solution is present. Out-of-bounds coordinates fail.",
        schema: #"""
        {
          "type": "object",
          "required": ["x", "y"],
          "properties": {
            "x": { "type": "integer", "minimum": 0, "description": "0-based FITS array column (NAXIS1)." },
            "y": { "type": "integer", "minimum": 0, "description": "0-based FITS array row (NAXIS2); y=0 is the first stored row." }
          },
          "additionalProperties": false
        }
        """#
    )

    /// The wiring closure throws `ToolFailureReason.notOpen`
    /// when no FITS image is open; `handle` forwards it as-is so the
    /// agent gets the typed failure.
    let probe: @Sendable (Int, Int) async throws -> Output

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        try await probe(args.x, args.y)
    }
}

// MARK: - list_fits_bookmarks

/// List the user's saved sky bookmarks.
struct ListFITSBookmarksTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable {
        let entries: [Entry]
    }

    struct Entry: Encodable, Sendable {
        let id: String
        let label: String
        let raDeg: Double
        let decDeg: Double
        let sourceFilePath: String
        let savedAtISO: String
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_fits_bookmarks",
        description: "List saved sky bookmarks (id, label, RA/Dec in degrees, source FITS file path, savedAt). Use the id with `delete_fits_bookmark` and the coordinates with `fits_goto_coordinate`.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    let snapshot: @Sendable () async -> [Entry]

    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output {
        Output(entries: await snapshot())
    }
}

// MARK: - save_fits_bookmark

/// Save a labelled sky bookmark at a coordinate.
struct SaveFITSBookmarkTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite

    struct Args: Decodable, Sendable {
        let label: String
        let raDeg: Double
        let decDeg: Double
    }

    /// Encoded as the proposal payload; the applier reads it back.
    struct Payload: Codable, Sendable {
        let label: String
        let raDeg: Double
        let decDeg: Double
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "save_fits_bookmark",
        description: "Save a labelled sky bookmark at (RA, Dec) in degrees (RA 0-360, Dec -90 to 90). Returns the new bookmark's `id`.",
        schema: #"""
        {
          "type": "object",
          "required": ["label", "raDeg", "decDeg"],
          "properties": {
            "label":  { "type": "string", "minLength": 1 },
            "raDeg":  { "type": "number", "minimum": 0,   "exclusiveMaximum": 360 },
            "decDeg": { "type": "number", "minimum": -90, "maximum": 90 }
          },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        guard !args.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolFailureReason.invalidArgument("label is empty")
        }
        if let problem = FITSGotoCoordinateTool.positionProblem(raDeg: args.raDeg, decDeg: args.decDeg) {
            throw ToolFailureReason.invalidArgument(problem)
        }
        return try ProposalPlan.encoding(
            kind: "save_fits_bookmark",
            summary: String(
                format: "Save sky bookmark '%@' at (%.4f, %.4f)",
                args.label, args.raDeg, args.decDeg
            ),
            payload: Payload(label: args.label, raDeg: args.raDeg, decDeg: args.decDeg)
        )
    }
}

// MARK: - delete_fits_bookmark (destructive)

struct DeleteFITSBookmarkTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive

    struct Args: Decodable, Sendable {
        let id: String
    }

    struct Payload: Codable, Sendable {
        let id: String
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "delete_fits_bookmark",
        description: "Permanently delete a saved sky bookmark by id.",
        schema: #"""
        {
          "type": "object",
          "required": ["id"],
          "properties": { "id": { "type": "string", "description": "UUID string of the bookmark." } },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        guard UUID(uuidString: args.id) != nil else {
            throw ToolFailureReason.invalidArgument("id is not a UUID")
        }
        return try ProposalPlan.encoding(
            kind: "delete_fits_bookmark",
            summary: "Delete sky bookmark \(args.id)",
            payload: Payload(id: args.id)
        )
    }
}

// MARK: - list_open_tabs

/// List the viewer documents currently open: FITS and Cube viewer tabs.
struct ListOpenTabsTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable {
        let fitsTabs: [Tab]
        let activeFITSTabIndex: Int?
        let cubeOpen: Bool
        let cubeFileName: String?
        let cubeTabs: [Tab]
        let activeCubeTabIndex: Int?

        struct Tab: Encodable, Sendable {
            let index: Int
            let path: String
            /// Where it came from, as get_fits_view's `identity`.
            var identity: String?
            let isActive: Bool
            /// As the tab shows it: empty, opening, failed or open.
            let state: String
            /// Why it failed, as the tab says it.
            var problem: String?
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_open_tabs",
        description: "List open viewer documents: FITS and Cube Viewer tabs (0-based index, path, `identity` — `vos:<path>` for a file from the person's storage, `caom:` for a Research record's — active flag, and `state`: `empty`, `opening`, `failed` with its `problem`, or `open`), plus active document summaries.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    let snapshot: @Sendable () async -> Output

    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output {
        await snapshot()
    }
}


// MARK: - Appliers

/// Concrete handler that runs when the user clicks Apply on a
/// `save_fits_bookmark` proposal in the strip (or immediately when
/// auto-apply is on).
struct SaveFITSBookmarkApplier: ProposalApplier, ResultReportingApplier {
    let kind = "save_fits_bookmark"
    /// Saves the bookmark and gives its id.
    let save: @Sendable (String, Double, Double, AgentAttribution) async -> UUID?
    let activity: AgentActivityStore

    /// The new bookmark's id, for delete_fits_bookmark and the rest (QA L14).
    func applyReturningResult(_ proposal: PendingProposal) async throws -> Data {
        let payload = try JSONDecoder().decode(SaveFITSBookmarkTool.Payload.self, from: proposal.payload)
        guard let id = await save(payload.label, payload.raDeg, payload.decDeg, AgentAttribution.from(proposal: proposal)) else {
            throw ToolFailureReason.backendError("App state unavailable")
        }
        await MainActor.run { activity.append(.applied(proposal: proposal, kind: kind)) }
        return try JSONEncoder().encode(AutoAppliedAck.Extra(id: id.uuidString))
    }
}

struct DeleteFITSBookmarkApplier: ProposalApplier {
    let kind = "delete_fits_bookmark"
    let delete: @Sendable (String) async throws -> Void
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        let payload = try JSONDecoder().decode(DeleteFITSBookmarkTool.Payload.self, from: proposal.payload)
        try await delete(payload.id)
        await MainActor.run { activity.append(.applied(proposal: proposal, kind: kind)) }
    }
}

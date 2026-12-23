// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Marks on a spectrum, for assistants (plan 55 tier 1.4): placed and
/// listed in a unit the spectrum is shown in, kept as wavelengths with the
/// file. Changing words or look, picking out, removing, clearing and
/// exporting are the shared mark tools, with `viewer: "spec"`.
enum SpecMarkTools {
    struct AnnotateArgs: Decodable, Sendable {
        let kind: String?
        let x: Double
        let to: Double?
        let unit: String?
        let flux: Double?
        let text: String?
        let colour: String?
        let source: String?
    }

    struct ListArgs: Decodable, Sendable {
        let source: String?
        let unit: String?
        let query: String?
        let kind: String?
        let author: String?
        let allSources: Bool?
    }

    struct Placed: Encodable, Sendable {
        let id: String
        let kind: String
        let text: String
        /// A line's or label's place, or a band's two ends, in `unit`.
        let at: [Double]
        let unit: String
        /// A label's flux, in the file's own flux unit.
        let flux: Double?
        let author: String
    }

    struct Change: Encodable, Sendable { let applied: Bool; let file: String; let mark: Placed }
    /// A source's marks along its axis; `total` before the filter.
    struct Found: Encodable, Sendable { let source: String; let title: String; let file: String; let total: Int; let marks: [Placed] }
    struct Listing: Encodable, Sendable {
        let file: String
        let unit: String
        let total: Int
        let marks: [Placed]
        /// With `allSources`: what the filter finds in the other sources open.
        let elsewhere: [Found]?
    }

    /// `annotate_spectrum`'s schema, which its twin shares (plan 69 D3).
    static let annotateSchema = #"""
        {
          "type": "object",
          "required": ["x"],
          "properties": {
            "kind": { "type": "string", "enum": ["line", "band", "callout", "text"], "description": "Default line." },
            "x": { "type": "number" },
            "to": { "type": "number", "description": "A band's other end." },
            "unit": { "type": "string" },
            "flux": { "type": "number" },
            "text": { "type": "string" },
            "colour": { "type": "string", "description": "#rrggbb." },
            \#(SpecViewerTools.sourceSchema)
          },
          "additionalProperties": false
        }
        """#

    static let annotateDefinition = AIToolDefinition.withStaticSchema(
        name: "annotate_spectrum",
        description: "Mark a spectrum in Spec Viewer: a `line` at a feature (\"Hα\"), a `band` over a stretch of the axis (x to `to`: a line's window, a continuum window), or a `callout` / `text` label at a place and `flux`. `x` (and `to`) are in `unit` — the unit shown when omitted, else any spectral unit (Å, nm, µm, GHz, cm-1…); the mark is kept as a wavelength with the file, so it stays on its feature whatever unit is shown next. A label's `flux` is in the file's own flux unit. Shown as an assistant's. Change its words or look, pick it out, remove or clear marks with the shared mark tools and `viewer: \"spec\"`. Live-applied; no proposal.",
        schema: annotateSchema)

    static func placed(_ mark: Mark, unit: SpectralUnit) -> Placed? {
        guard let span = SpectralMarks.span(of: mark, in: unit) else { return nil }
        let at = mark.kind == .band ? [span.lowerBound, span.upperBound] : [span.lowerBound]
        return Placed(id: mark.id, kind: mark.kind.rawValue, text: mark.text, at: at, unit: unit.label,
                      flux: mark.kind == .callout || mark.kind == .text ? mark.anchor.y : nil, author: mark.author.rawValue)
    }
}

extension AppState {
    func makeSpecMarkTools() -> [any AITool] {
        [makeAnnotate(SpecMarkTools.annotateDefinition) { $0.specScreen }, makeListMarks(GetSpecMarksTool.specDefinition) { $0.specScreen }]
    }

    /// Marks a spectrum of `screen`'s workspace (plan 69: twins, one implementation).
    func makeAnnotate(_ definition: AIToolDefinition, _ screen: @escaping @MainActor (AppState) -> WorkspaceScreen)
        -> LiveViewTool<SpecMarkTools.AnnotateArgs, SpecMarkTools.Change> {
        LiveViewTool(definition: definition) { [weak self] args in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            return await MainActor.run { self.annotateSpectrum(args, on: screen(self), tool: definition.name) }
        }
    }

    private func annotateSpectrum(_ args: SpecMarkTools.AnnotateArgs, on screen: WorkspaceScreen, tool: String)
        -> Result<SpecMarkTools.Change, ToolFailureReason> {
        let model = screen.workspace
        // The source marked is selected only once its mark is kept: a refusal changes nothing.
        let source: SpecSource
        if let key = args.source {
            do { source = try model.spectrum(named: key) } catch { return .failure(error) }
        } else if let selected = model.selected {
            source = selected
        } else {
            return .failure(.notOpen(screen.nothingOpen))
        }
        guard let shown = Self.shownUnit(of: source, in: model) else { return .failure(.notOpen(screen.nothingOpen)) }
        let target = MarkStore.Target(file: source.url, hdu: nil)
        let unit: SpectralUnit
        if let text = args.unit {
            guard let named = Self.spectralUnit(named: text) else {
                return .failure(.invalidArgument("“\(text)” is no spectral unit"))
            }
            unit = named
        } else {
            unit = shown
        }
        guard let kind = Mark.Kind.parse(args.kind ?? "line"), [.line, .band, .callout, .text].contains(kind) else {
            return .failure(.invalidArgument("kind is line, band, callout or text on a spectrum"))
        }
        let id = marks.newID(on: target)
        let text = args.text ?? ""
        var made: Mark?
        switch kind {
        case .band:
            guard let to = args.to, to != args.x else { return .failure(.invalidArgument("a band needs `to`, its other end")) }
            made = SpectralMarks.band(min(args.x, to)...max(args.x, to), unit: unit, text: text, author: .agent, id: id)
        case .line:
            made = SpectralMarks.line(at: args.x, unit: unit, text: text, author: .agent, id: id)
        default:
            guard let flux = args.flux else { return .failure(.invalidArgument("a \(kind.rawValue) needs `flux`, where it sits")) }
            made = SpectralMarks.label(at: args.x, flux: flux, unit: unit, text: text, author: .agent, id: id, callout: kind == .callout)
        }
        guard var mark = made else { return .failure(.invalidArgument("\(args.x) \(unit.label) is no place on a spectrum")) }
        if let colour = args.colour {
            guard let hex = Mark.Style.normalisedColour(colour) else { return .failure(.invalidArgument("colour is #rrggbb")) }
            var style = Mark.Style.agentDefault
            style.colour = hex
            mark.style = style
        }
        // Before it is kept: a mark told of as failed must not be on the file.
        guard let placed = SpecMarkTools.placed(mark, unit: shown) else { return .failure(.backendError("the mark has no place")) }
        do { try marks.add(mark, to: target) } catch {
            return .failure(.invalidArgument(error.message))
        }
        if args.source != nil { model.selectedID = source.id }
        logSpec(tool, "Marked \(text.isEmpty ? kind.rawValue : text)")
        return .success(.init(applied: true, file: target.file, mark: placed))
    }

    /// The unit `source` is shown in, or would be once selected: a velocity
    /// is of one spectrum's rest, and stays only on a spectrum it is of.
    private static func shownUnit(of source: SpecSource, in model: SpecViewerModel) -> SpectralUnit? {
        if source.id == model.selected?.id { return model.shownSpectralUnit }
        guard let spectrum = source.spectrum else { return nil }
        if let unit = model.display.spectralUnit,
           unit.dimension != .velocity || SpectralUnit.velocityChoices(for: spectrum).contains(unit) { return unit }
        return spectrum.spectralUnit
    }

    /// The marks of a source of `screen`'s workspace (plan 69: twins, one implementation).
    func makeListMarks(_ definition: AIToolDefinition, _ screen: @escaping @MainActor (AppState) -> WorkspaceScreen) -> GetSpecMarksTool {
        GetSpecMarksTool(definition: definition) { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            return try await MainActor.run { try self.listSpectrumAnnotations(args, on: screen(self)) }
        }
    }

    private func listSpectrumAnnotations(_ args: SpecMarkTools.ListArgs, on screen: WorkspaceScreen) throws -> SpecMarkTools.Listing {
        let model = screen.workspace
        let source = try args.source.map { key throws(ToolFailureReason) in try model.spectrum(named: key) } ?? model.selected
        guard let source else { throw ToolFailureReason.notOpen(screen.nothingOpen) }
        var unit = (source.id == model.selected?.id ? model.shownSpectralUnit : source.spectrum?.spectralUnit) ?? .angstroms
        if let text = args.unit {
            guard let named = Self.spectralUnit(named: text) else {
                throw ToolFailureReason.invalidArgument("“\(text)” is no spectral unit")
            }
            unit = named
        }
        let filter = try Self.markFilter(text: args.query, kind: args.kind, author: args.author).get()
        func found(_ source: SpecSource, in unit: SpectralUnit) -> SpecMarkTools.Found {
            let target = MarkStore.Target(file: source.url, hdu: nil)
            let list = SpecMarkList(marks: marks.marks(on: target), filter: filter, unit: unit)
            return .init(source: source.id.uuidString, title: source.title, file: target.file, total: list.all.count,
                         marks: list.shown.compactMap { SpecMarkTools.placed($0, unit: unit) })
        }
        let here = found(source, in: unit)
        // A velocity is of the source listed: another's marks are placed in its own unit, which each says.
        let elsewhere = args.allSources == true
            ? model.sources.filter { MarkStore.Target(file: $0.url, hdu: nil).key != MarkStore.Target(file: source.url, hdu: nil).key }
                .map { found($0, in: unit.dimension == .velocity ? $0.spectrum?.spectralUnit ?? .angstroms : unit) }
                .filter { !$0.marks.isEmpty }
            : nil
        return .init(file: here.file, unit: unit.label, total: here.total, marks: here.marks, elsewhere: elsewhere)
    }
}

/// `list_spectrum_annotations`.
struct GetSpecMarksTool: JSONReadTool {
    typealias Args = SpecMarkTools.ListArgs
    typealias Output = SpecMarkTools.Listing
    /// `list_spectrum_annotations`'s, or its twin `list_analysis_spectrum_annotations`'s (plan 69 D3).
    var definition = Self.specDefinition
    let read: @Sendable (Args) async throws -> Output
    func handle(_ args: Args, context: AIToolContext) async throws -> Output { try await read(args) }

    static let schema = #"""
        {
          "type": "object",
          "properties": {
            \#(SpecViewerTools.sourceSchema),
            "unit": { "type": "string" },
            "query": { "type": "string" },
            "kind": { "type": "string", "enum": ["all", "lines", "bands", "labels"] },
            "author": { "type": "string", "enum": ["anyone", "mine", "assistant"] },
            "allSources": { "type": "boolean" }
          },
          "additionalProperties": false
        }
        """#

    static let specDefinition = AIToolDefinition.withStaticSchema(
        name: "list_spectrum_annotations",
        description: "The marks on a Spec Viewer source in order along its axis — lines, bands and labels, each with its id, words, place (a band's two ends) in `unit` (the unit shown when omitted), and whose it is; `total` counts them all. Look for some, as the Marks list's search does: `query` (words of a label or a place — \"Hα\", \"Ha\" and \"H alpha\" all find Hα, \"656\" what is at 656 nm), `kind` (lines, bands, labels), `author` (mine: the person's; assistant). `allSources` also looks in the other sources open (`elsewhere`). Steer what the person sees with set_spec_view's `markFilter` and `stepMark`. Read-only.",
        schema: schema)
}

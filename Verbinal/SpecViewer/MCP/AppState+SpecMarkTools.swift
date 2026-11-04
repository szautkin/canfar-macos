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

    static func placed(_ mark: Mark, unit: SpectralUnit) -> Placed? {
        guard let span = SpectralMarks.span(of: mark, in: unit) else { return nil }
        let at = mark.kind == .band ? [span.lowerBound, span.upperBound] : [span.lowerBound]
        return Placed(id: mark.id, kind: mark.kind.rawValue, text: mark.text, at: at, unit: unit.label,
                      flux: mark.kind == .callout || mark.kind == .text ? mark.anchor.y : nil, author: mark.author.rawValue)
    }
}

extension AppState {
    func makeSpecMarkTools() -> [any AITool] { [makeAnnotateSpectrumTool(), makeListSpectrumAnnotationsTool()] }

    func makeAnnotateSpectrumTool() -> LiveViewTool<SpecMarkTools.AnnotateArgs, SpecMarkTools.Change> {
        LiveViewTool(definition: .withStaticSchema(
            name: "annotate_spectrum",
            description: "Mark a spectrum in Spec Viewer: a `line` at a feature (\"Hα\"), a `band` over a stretch of the axis (x to `to`: a line's window, a continuum window), or a `callout` / `text` label at a place and `flux`. `x` (and `to`) are in `unit` — the unit shown when omitted, else any spectral unit (Å, nm, µm, GHz, cm-1…); the mark is kept as a wavelength with the file, so it stays on its feature whatever unit is shown next. A label's `flux` is in the file's own flux unit. Shown as an assistant's. Change its words or look, pick it out, remove or clear marks with the shared mark tools and `viewer: \"spec\"`. Live-applied; no proposal.",
            schema: #"""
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
                "source": { "type": "string", "description": "A source's id, title or file name; omit for the one selected." }
              },
              "additionalProperties": false
            }
            """#)) { [weak self] args in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            return await MainActor.run { self.annotateSpectrum(args) }
        }
    }

    private func annotateSpectrum(_ args: SpecMarkTools.AnnotateArgs) -> Result<SpecMarkTools.Change, ToolFailureReason> {
        if let key = args.source {
            guard let source = Self.source(key, in: specViewer) else {
                return .failure(.unknownTarget("No source “\(key)” is open in Spec Viewer"))
            }
            specViewer.selectedID = source.id
        }
        guard let target = specViewer.markTarget, let shown = specViewer.shownSpectralUnit else {
            return .failure(.targetNotResolved("No spectrum is open in Spec Viewer"))
        }
        let unit: SpectralUnit
        if let text = args.unit {
            guard let named = SpectralUnit.all.first(where: { $0.label == text }) ?? SpectralUnit.parse(text) else {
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
            mark.style = Mark.Style(colour: hex, fontSize: 11, bold: false, stroke: 1)
        }
        do { try marks.add(mark, to: target) } catch {
            return .failure(.invalidArgument(error.message))
        }
        agentsService.activityStore.append(.live(kind: "annotate_spectrum", summary: "Marked \(text.isEmpty ? kind.rawValue : text)",
                                                 origin: .external(clientID: "annotate_spectrum")))
        guard let placed = SpecMarkTools.placed(mark, unit: shown) else { return .failure(.backendError("the mark has no place")) }
        return .success(.init(applied: true, file: target.file, mark: placed))
    }

    func makeListSpectrumAnnotationsTool() -> GetSpecMarksTool {
        GetSpecMarksTool { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            return try await MainActor.run { try self.listSpectrumAnnotations(args) }
        }
    }

    private func listSpectrumAnnotations(_ args: SpecMarkTools.ListArgs) throws -> SpecMarkTools.Listing {
        let model = specViewer
        let source = try args.source.map { key in
            guard let found = Self.source(key, in: model) else { throw ToolFailureReason.unknownTarget("No source “\(key)” is open in Spec Viewer") }
            return found
        } ?? model.selected
        guard let source else { throw ToolFailureReason.targetNotResolved("No spectrum is open in Spec Viewer") }
        var unit = (source.id == model.selected?.id ? model.shownSpectralUnit : source.spectrum?.spectralUnit) ?? .angstroms
        if let text = args.unit {
            guard let named = SpectralUnit.all.first(where: { $0.label == text }) ?? SpectralUnit.parse(text) else {
                throw ToolFailureReason.invalidArgument("“\(text)” is no spectral unit")
            }
            unit = named
        }
        var filter = SpecMarkFilter()
        filter.text = args.query ?? ""
        guard let kind = SpecMarkFilter.Kind(rawValue: args.kind ?? "all") else { throw ToolFailureReason.invalidArgument("kind is all, lines, bands or labels") }
        guard let author = SpecMarkFilter.Author(rawValue: args.author ?? "anyone") else { throw ToolFailureReason.invalidArgument("author is anyone, mine or assistant") }
        filter.kind = kind
        filter.author = author
        func found(_ source: SpecSource) -> SpecMarkTools.Found {
            let target = MarkStore.Target(file: source.url, hdu: nil)
            let list = SpecMarkList(marks: marks.marks(on: target), filter: filter, unit: unit)
            return .init(source: source.id.uuidString, title: source.title, file: target.file, total: list.all.count,
                         marks: list.shown.compactMap { SpecMarkTools.placed($0, unit: unit) })
        }
        let here = found(source)
        let elsewhere = args.allSources == true
            ? model.sources.filter { $0.url != source.url }.map(found).filter { !$0.marks.isEmpty } : nil
        return .init(file: here.file, unit: unit.label, total: here.total, marks: here.marks, elsewhere: elsewhere)
    }
}

/// `list_spectrum_annotations`.
struct GetSpecMarksTool: JSONReadTool {
    typealias Args = SpecMarkTools.ListArgs
    typealias Output = SpecMarkTools.Listing
    let definition = AIToolDefinition.withStaticSchema(
        name: "list_spectrum_annotations",
        description: "The marks on a Spec Viewer source in order along its axis — lines, bands and labels, each with its id, words, place (a band's two ends) in `unit` (the unit shown when omitted), and whose it is; `total` counts them all. Look for some, as the Marks list's search does: `query` (words of a label or a place — \"Hα\", \"Ha\" and \"H alpha\" all find Hα, \"656\" what is at 656 nm), `kind` (lines, bands, labels), `author` (mine: the person's; assistant). `allSources` also looks in the other sources open (`elsewhere`). Steer what the person sees with set_spec_view's `markFilter` and `stepMark`. Read-only.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "source": { "type": "string", "description": "A source's id (or its start), title, file name, or 0-based index; omit for the one selected." },
            "unit": { "type": "string" },
            "query": { "type": "string" },
            "kind": { "type": "string", "enum": ["all", "lines", "bands", "labels"] },
            "author": { "type": "string", "enum": ["anyone", "mine", "assistant"] },
            "allSources": { "type": "boolean" }
          },
          "additionalProperties": false
        }
        """#)
    let read: @Sendable (Args) async throws -> Output
    func handle(_ args: Args, context: AIToolContext) async throws -> Output { try await read(args) }
}

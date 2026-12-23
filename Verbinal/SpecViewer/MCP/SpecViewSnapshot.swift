// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What Spec Viewer shows, as an assistant reads it (plan 55 tier 1.6) —
/// the answer of `get_spec_view`, and of every change to the view.
struct SpecViewSnapshot: Encodable, Sendable, DocumentStateReporting {
    struct Source: Encodable, Sendable {
        let id: String
        let title: String
        let file: String
        /// `vos:`, `caom:`, or the path: what marks and projects know it by.
        let identity: String
        let choices: [Choice]
        let chosen: String
        let reader: String
        let detail: String
        let spectralUnit: String
        let fluxUnit: String
        /// The flux unit as the file wrote it.
        let fluxUnitAsWritten: String?
        let points: Int
        let segments: Int
        let range: [Double]?
        let hasUncertainty: Bool
        /// "vacuum", "air" or "unknown".
        let wavelengths: String
        let object: String?
        let instrument: String?
        let dateObs: String?
        let resolvingPower: Double?
        /// A velocity correction the file's pipeline already applied — do not apply it again.
        let alreadyCorrected: String?
        /// What the file did not say, and what was taken.
        let assumptions: [String]
        /// Each fact and whose it is — read, taken, said or overridden (plan
        /// 59 M4); set_spectrum_facts says one.
        let facts: [SourceFacts.Shown]
        /// The run that made it, when it is a run's product (plan 66 piece 0).
        var madeBy: String?
    }

    struct Choice: Encodable, Sendable { let id: String; let name: String }

    struct Display: Encodable, Sendable {
        let spectralUnit: String?
        let fluxUnit: String?
        /// What the plot shows of the spectral axis, in its unit; null: all of it.
        let range: [Double]?
        /// The flux shown; null: chosen from what is in view.
        let fluxRange: [Double]?
        let band: [Double]?
        let showUncertainty: Bool
        /// What the plot draws smoothed, by set_spec_view's `smooth` (plan 66 P3); and
        /// said, "Hanning-smoothed", when it is.
        var smoothing = "none"
        var smoothed: String?
        /// What a drag on the plot does: "move", "band" or "line".
        let tool: String
        let markFilter: MarkFilter
        /// The line lists drawn, by id; the z they are drawn at; air or vacuum.
        let lineLists: [String]
        let redshift: Double
        let lineMedium: String
        /// The velocity axis shown (plan 64): its convention, frame, rest and,
        /// for a frame other than the file's, what was added to the file's velocities.
        var velocityAxis: VelocityAxis?
        /// The velocity axes the selected spectrum can be shown on, by the
        /// words set_spec_view's `spectralUnit` takes: "km/s radio LSRK".
        var velocityAxes: [String] = []
    }

    struct VelocityAxis: Encodable, Sendable, Equatable {
        let convention: String
        let frame: String
        let rest: String
        let offsetKms: Double

        init?(_ unit: SpectralUnit?) {
            guard let v = unit?.velocity, v.rest.isFinite, v.rest > 0 else { return nil }
            let c = PhysicalConstants.codata2018.speedOfLight
            convention = v.convention.rawValue
            frame = v.frame
            rest = v.convention == .radio ? String(format: "%.10g GHz", c / v.rest / 1e9) : String(format: "%.10g nm", v.rest * 1e9)
            offsetKms = v.offset / 1000
        }
    }

    /// A velocity axis by the words a tool names it with: "km/s radio LSRK".
    static func velocityName(_ unit: SpectralUnit) -> String {
        guard let v = unit.velocity else { return unit.label }
        return "km/s \(v.convention.rawValue) \(v.frame)"
    }

    /// Each axis's name: the words are the first one's (the file's rest); another
    /// of the same convention and frame — a marked line's — is named by its id.
    static func velocityNames(_ units: [SpectralUnit]) -> [String] {
        var taken: Set<String> = []
        return units.map { taken.insert(velocityName($0)).inserted ? velocityName($0) : $0.id }
    }

    struct MarkFilter: Encodable, Sendable { let text: String; let kind: String; let author: String; let active: Bool }

    /// The selected source's marks: how many, how many the filter lets
    /// through, and the one picked out.
    struct Marks: Encodable, Sendable { let total: Int; let shown: Int; let selected: String? }

    /// The Spec Viewer is the screen on show.
    let onScreen: Bool
    var state: String?
    var problem: String?
    /// Nothing open — no spectrum, image or table: the tools that open one (plan 74 A-B4).
    var next: String?
    let sources: [Source]
    /// The images open (plan 55 2.10): sources of the photometry analyses.
    let images: [Image]
    /// The photometry tables open: SEDs' flux points.
    let photometry: [Photometry]
    /// The id of what is selected, of any kind, and which kind.
    let selected: String?
    let selectedKind: String?

    struct Image: Encodable, Sendable {
        let id: String
        let file: String
        let identity: String
        let title: String
        let facts: FITSImageFacts
    }

    struct Photometry: Encodable, Sendable {
        struct Point: Encodable, Sendable { let band: String?; let spectral: Double; let flux: Double; let sigma: Double? }
        let id: String
        let file: String
        let identity: String
        let spectralUnit: String
        let fluxUnit: String
        let detail: String
        let assumptions: [String]
        /// What was said of it: its magnitudes' system.
        let facts: SourceFacts
        /// Who said each fact: `person` or `assistant`.
        let factsBy: [String: String]
        let points: [Point]
        /// How many the table holds, when `points` lists only the first of them.
        var pointCount: Int?
    }
    /// A table's points listed in an answer, which every view tool carries.
    static let listedPoints = 500
    var display: Display
    let marks: Marks?

    @MainActor
    init(_ model: SpecViewerModel, onScreen: Bool, marks actions: SpecMarkActions? = nil, nothingOpen: String? = nil) {
        self.onScreen = onScreen
        sources = model.sources.map(Self.source)
        images = model.images.map {
            Image(id: $0.id.uuidString, file: $0.url.path, identity: $0.identity, title: $0.title, facts: $0.facts)
        }
        photometry = model.photometry.map { table in
            let points = table.table.points
            return Photometry(id: table.id.uuidString, file: table.url.path, identity: table.identity,
                       spectralUnit: table.table.spectralUnit.label, fluxUnit: table.table.fluxUnit.label,
                       detail: table.table.detail, assumptions: table.table.assumptions, facts: table.facts,
                       factsBy: Dictionary(uniqueKeysWithValues: table.factsBy.map { ($0.key.rawValue, $0.value.rawValue) }),
                       points: points.prefix(Self.listedPoints).map { Photometry.Point(band: $0.band, spectral: $0.spectral, flux: $0.flux, sigma: $0.sigma) },
                       pointCount: points.count > Self.listedPoints ? points.count : nil)
        }
        if let image = model.selectedImage {
            (selected, selectedKind) = (image.id.uuidString, "image")
        } else if let table = model.selectedPhotometry {
            (selected, selectedKind) = (table.id.uuidString, "photometry")
        } else {
            (selected, selectedKind) = (model.selected?.id.uuidString, model.selected == nil ? nil : "spectrum")
        }
        let d = model.display
        display = Display(spectralUnit: model.shownSpectralUnit?.label, fluxUnit: model.shownFluxUnit?.label,
                          range: d.xRange.map { [$0.lowerBound, $0.upperBound] },
                          fluxRange: d.yRange.map { [$0.lowerBound, $0.upperBound] },
                          band: d.band.map { [$0.lowerBound, $0.upperBound] }, showUncertainty: d.showUncertainty,
                          tool: model.plotTool.rawValue,
                          markFilter: MarkFilter(text: d.markFilter.text, kind: d.markFilter.kind.rawValue,
                                                 author: d.markFilter.author.rawValue, active: d.markFilter.isActive),
                          lineLists: d.lineLists, redshift: d.redshift,
                          lineMedium: SpecLineOverlay.medium(chosen: d.lineMedium, file: model.selected?.spectrum?.medium).rawValue)
        display.velocityAxis = VelocityAxis(model.shownSpectralUnit)
        display.smoothing = d.smoothing.id
        display.smoothed = d.smoothing.said
        display.velocityAxes = Self.velocityNames(model.velocityChoices)
        marks = actions.map { a in
            let list = a.list
            return Marks(total: list.all.count, shown: list.shown.count, selected: a.selected)
        }
        state = model.document.state.stateName
        problem = model.document.state.problem?.message
        if model.sources.isEmpty, model.images.isEmpty, model.photometry.isEmpty { next = nothingOpen }
    }

    private static func source(_ s: SpecSource) -> Source {
        let spectrum = s.spectrum
        let o = spectrum?.observation
        var source = Source(
            id: s.id.uuidString, title: s.title, file: s.url.path, identity: s.identity,
            choices: s.choices.map { Choice(id: $0.id, name: $0.name) }, chosen: s.chosen,
            reader: spectrum?.provenance.reader ?? "", detail: spectrum?.provenance.detail ?? "",
            spectralUnit: spectrum?.spectralUnit.label ?? "", fluxUnit: spectrum?.fluxUnit.label ?? "",
            fluxUnitAsWritten: spectrum?.fluxUnitText,
            points: spectrum?.pointCount ?? 0, segments: spectrum?.segments.count ?? 0,
            range: spectrum?.spectralRange.map { [$0.lowerBound, $0.upperBound] },
            hasUncertainty: spectrum?.hasUncertainty ?? false,
            wavelengths: spectrum?.medium.rawValue ?? "unknown",
            object: o?.object, instrument: o?.instrument, dateObs: o?.dateObs, resolvingPower: o?.resolvingPower,
            alreadyCorrected: o?.frameCorrection?.said(),
            assumptions: spectrum?.provenance.assumptions ?? [], facts: s.shownFacts)
        source.madeBy = spectrum?.provenance.run?.said
        return source
    }
}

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
    }

    /// The Spec Viewer is the screen on show.
    let onScreen: Bool
    var state: String?
    var problem: String?
    let sources: [Source]
    let selected: String?
    let display: Display

    @MainActor
    init(_ model: SpecViewerModel, onScreen: Bool) {
        self.onScreen = onScreen
        sources = model.sources.map(Self.source)
        selected = model.selected?.id.uuidString
        let d = model.display
        display = Display(spectralUnit: model.shownSpectralUnit?.label, fluxUnit: model.shownFluxUnit?.label,
                          range: d.xRange.map { [$0.lowerBound, $0.upperBound] },
                          fluxRange: d.yRange.map { [$0.lowerBound, $0.upperBound] },
                          band: d.band.map { [$0.lowerBound, $0.upperBound] }, showUncertainty: d.showUncertainty)
        state = model.document.state.stateName
        problem = model.document.state.problem?.message
    }

    private static func source(_ s: SpecSource) -> Source {
        let spectrum = s.spectrum
        let o = spectrum?.observation
        return Source(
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
            alreadyCorrected: o?.frameCorrection.map { "\($0.frame) \(($0.velocity / 1000).formatted(.number.precision(.fractionLength(3)))) km/s" },
            assumptions: spectrum?.provenance.assumptions ?? [])
    }
}

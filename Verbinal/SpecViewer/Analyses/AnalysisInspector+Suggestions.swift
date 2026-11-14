// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// What the form suggests: a line's starting centres from the band's
/// strongest peaks, following the band, the spectrum and the count.
extension AnalysisInspector {
    /// What a suggestion depends on: the analysis, the spectrum, the band,
    /// the unit shown, and the count it follows.
    struct SuggestionKey: Hashable {
        let analysis: String
        let source: UUID?
        let band: [Double]?
        let unit: String?
        let counts: [Int?]
    }

    static func suggestionKey(_ descriptor: AnalysisDescriptor, _ viewer: SpecViewerModel,
                              _ model: AnalysisInspectorModel) -> SuggestionKey {
        let counts: [Int?] = descriptor.parameters.compactMap { parameter in
            guard case .bandPeaks(let countFrom?)? = parameter.suggested, let counting = descriptor.parameter(countFrom) else { return nil }
            return AnalysisParameterField.integer(model.value(of: counting, in: descriptor.id))
        }
        return SuggestionKey(analysis: descriptor.id, source: viewer.selected?.id,
                             band: viewer.display.band.map { [$0.lowerBound, $0.upperBound] },
                             unit: viewer.shownSpectralUnit?.label, counts: counts)
    }

    /// Fills each parameter its descriptor says can be suggested — a line's
    /// starting centres from the band's strongest peaks, by the recipe's
    /// own rule — in the unit shown; the person's own values stay.
    static func suggest(_ descriptor: AnalysisDescriptor, _ viewer: SpecViewerModel, _ model: AnalysisInspectorModel) {
        for parameter in descriptor.parameters {
            guard case .bandPeaks(let countFrom)? = parameter.suggested else { continue }
            let count = countFrom.flatMap { descriptor.parameter($0) }
                .flatMap { AnalysisParameterField.integer(model.value(of: $0, in: descriptor.id)) } ?? 1
            model.suggest(peaks(viewer, count: count).map { .array($0.map { .double($0) }) }, for: parameter, in: descriptor.id)
        }
    }

    /// The band's strongest departures, in the unit runs are set up in; nil
    /// without a spectrum and a band.
    static func peaks(_ viewer: SpecViewerModel, count: Int) -> [Double]? {
        // In the unit runs are set up in: the band's, which a velocity axis leaves to the spectrum's own (plan 64).
        guard let spectrum = viewer.selected?.spectrum, let band = viewer.selectedBand, let unit = viewer.runSpectralUnit,
              let range = try? CanfarEngine.range(of: band, in: spectrum.spectralUnit) else { return nil }
        let found = spectrum.strongestDepartures(in: range, count: count).compactMap {
            SpectralUnit.convert($0, from: spectrum.spectralUnit, to: unit)
        }
        return found.isEmpty ? nil : found
    }
}

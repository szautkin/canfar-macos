// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Something drawn over the spectrum (plan 59 2.7, U4, A8): a series, a
/// tinted stretch of the axis, or both, with a key entry — in the units
/// shown. The plot draws it and knows nothing of what made it (plan 69):
/// a result on show is one, made where the analyses are.
struct SpecPlotOverlay: Equatable, Sendable {
    /// The key's words: "Fit line profile: model".
    let label: String
    /// The series, in the spectral and flux units shown.
    let x: [Double]
    let y: [Double]
    /// The stretch tinted, in the spectral unit shown; nil for none.
    let band: ClosedRange<Double>?
    /// What it is, for a figure's legend (plan 61 T2): every trace on a
    /// plate named.
    let said: String

    /// Whether any of it is in `range` of the axis (all of it when nil):
    /// its key says nothing of what is out of sight (plan 61 T2).
    func isInView(_ range: ClosedRange<Double>?) -> Bool {
        guard let range else { return !x.isEmpty || band != nil }
        if let band, band.overlaps(range) { return true }
        // The line between two points crosses a view that holds neither.
        return x.contains { range.contains($0) }
            || zip(x, x.dropFirst()).contains { min($0, $1) <= range.upperBound && max($0, $1) >= range.lowerBound }
    }
}

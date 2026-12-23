// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// How Spec's views write a spectrum's numbers and its observation, so the
/// Source pane, the marks, the plot and a figure read the same.
enum SpecWords {
    /// A place on the spectral axis: "6562.8", ungrouped.
    static let place = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...7)).grouping(.never)
    /// A rest frequency or wavelength, which names a line: two digits more.
    static let rest = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...9)).grouping(.never)

    /// "CFHT · ESPaDOnS", either alone, or nil when the file says neither.
    static func instrument(_ telescope: String?, _ instrument: String?) -> String? {
        let words = [telescope, instrument].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return words.isEmpty ? nil : words
    }

    /// R as a whole number; nil for a header's value that is none (negative,
    /// not finite, or past any integer, which `Int(_:)` traps on).
    static func resolvingPower(_ r: Double?) -> Int? {
        r.flatMap { $0 >= 1 ? Int(exactly: $0.rounded(.towardZero)) : nil }
    }
}

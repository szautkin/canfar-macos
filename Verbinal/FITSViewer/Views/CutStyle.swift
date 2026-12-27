// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// How the FITS Viewer's Min and Max fields write a cut: seven digits, which
/// is all a pixel's value has, and in scientific form when it is very small or
/// very large. The plain number style stops at six decimals: a cut of 1.5e-18,
/// as an image in physical flux units has, was written 0 (QA 100, 100-4).
struct CutStyle: ParseableFormatStyle {
    var locale = Locale.autoupdatingCurrent

    /// The width of a field that holds the longest it writes, "-1.234568E-18": 80 points of words, and
    /// the 22 around them that macOS 15's field asks for (macOS 27's asks for 12).
    static let fieldWidth: CGFloat = 104

    private var plain: FloatingPointFormatStyle<Float> {
        .number.locale(locale).precision(.significantDigits(1...7))
    }

    func format(_ value: Float) -> String {
        let size = abs(value)
        return value.formatted(size == 0 || (0.001..<10_000_000).contains(size) ? plain : plain.notation(.scientific))
    }

    /// Reads both forms.
    var parseStrategy: FloatingPointParseStrategy<FloatingPointFormatStyle<Float>> { plain.parseStrategy }

    /// Whether the field writes `a` and `b` alike: gone through, or typed
    /// again as it was, a field changes nothing.
    func writesAlike(_ a: Float, _ b: Float) -> Bool { format(a) == format(b) }
}

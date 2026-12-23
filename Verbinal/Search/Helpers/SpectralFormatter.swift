// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// The units and their conversion are VerbinalKit's (`SpectralUnit`,
// `SpectralConverter`), shared with the cube and Spec viewers (plan 55
// tier 0.2). Search converts with the CADC web client's constants
// (`PhysicalConstants.ccda`), so a cell reads as it does there.

/// Formatter that converts TAP's metres-stored wavelength into a chosen
/// spectral unit and renders as `"value label"` (e.g. `"500.0 nm"`).
///
/// Two or three significant decimals for everyday values; four significant
/// digits, in scientific form (`%.4g`), below 0.001 and from a million up.
struct SpectralFormatter: ColumnFormatter {
    let unit: SpectralUnit

    func format(_ raw: String) -> String {
        guard let metres = finiteDouble(raw) else { return raw }
        guard let value = SpectralConverter.convert(metres: metres, to: unit, constants: .ccda) else {
            return raw
        }
        return "\(Self.formatValue(value)) \(unit.label)"
    }

    private static func formatValue(_ v: Double) -> String {
        // Choose a pretty format:
        //  • |v| ≥ 1e6   → 4 significant digits (5.996e+14 Hz, not 15 digits)
        //  • |v| ≥ 100   → one decimal (enough for "100.0 nm" style)
        //  • 1 ≤ |v| < 100 → two decimals
        //  • 0.001 ≤ |v| < 1 → three decimals
        //  • else → 4 significant digits in scientific form
        let mag = abs(v)
        if mag == 0 { return "0" }
        if mag >= 1e6 { return String(format: "%.4g", v) }
        if mag >= 100 { return String(format: "%.1f", v) }
        if mag >= 1 { return String(format: "%.2f", v) }
        if mag >= 0.001 { return String(format: "%.3f", v) }
        return String(format: "%.4g", v)
    }
}

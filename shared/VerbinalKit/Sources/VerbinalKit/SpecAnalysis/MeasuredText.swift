// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A measured value as the person reads it (plan 59 2.3, A7): rounded to its
/// σ at two figures — "3.77 ± 0.12", never "3.77166 ± 0.120801", which
/// claims digits it does not have — and its unit as the app writes units.
/// Copy Values, exports and tools keep every digit.
public enum MeasuredText {
    /// `value` ± `sigma`, each to the decimal σ holds at two figures. Without
    /// a σ, six figures (a redshift, five decimals); with σ 0, as it is, "± 0".
    /// Very large or very small, a power of ten is taken out: "(3.10 ± 0.20) × 10⁻¹⁵".
    public static func said(_ value: Double, sigma: Double?, redshift: Bool = false) -> String {
        guard value.isFinite else { return "\(value)" }
        guard let sigma, sigma.isFinite, sigma > 0 else {
            let shown = redshift ? String(format: "%.5f", value) : figures(value)
            return sigma == 0 ? shown + " ± 0" : shown
        }
        // σ far below what a `Double` holds of the value: each is said on its own.
        if sigma < abs(value) * 1e-15 {
            return "\(redshift ? String(format: "%.5f", value) : figures(value)) ± \(said(uncertainty: sigma))"
        }
        // The larger of the two sets the power of ten: 0.00005 ± 0.5 is not × 10⁻⁵.
        var magnitude = exponent(max(abs(value), sigma), figures: 2)
        if !redshift, magnitude != 0, magnitude >= 6 || magnitude <= -4 || 1 - exponent(sigma, figures: 2) > 10 {
            var (v, s) = rounded(scaled(value, by: magnitude), scaled(sigma, by: magnitude))
            // Rounded up to the next power of ten.
            if abs(Double(v) ?? 0) >= 10 || (Double(s) ?? 0) >= 10 {
                magnitude += 1
                (v, s) = rounded(scaled(value, by: magnitude), scaled(sigma, by: magnitude))
            }
            return "(\(v) ± \(s)) × 10\(superscript(magnitude))"
        }
        let (v, s) = rounded(value, sigma)
        return "\(v) ± \(s)"
    }

    /// `value` and `sigma` to the decimal at which σ, as rounded, has two figures.
    static func rounded(_ value: Double, _ sigma: Double) -> (String, String) {
        let places = 1 - exponent(sigma, figures: 2)
        if places >= 0 {
            return (String(format: "%.\(places)f", value), String(format: "%.\(places)f", sigma))
        }
        let step = pow(10, Double(-places))
        return (String(format: "%.0f", (value / step).rounded() * step), String(format: "%.0f", (sigma / step).rounded() * step))
    }

    /// The power of ten of `value` once rounded to `figures`: 0.0996 at two is 0.10's. Not for 0.
    private static func exponent(_ value: Double, figures: Int) -> Int {
        let text = String(format: "%.\(figures - 1)e", value)
        return text.split(separator: "e").last.flatMap { Int($0) } ?? 0
    }

    /// `value` ÷ 10^`exponent`, in two steps: 10⁻³²⁴ alone is 0.
    private static func scaled(_ value: Double, by exponent: Int) -> Double {
        value / pow(10, Double(exponent / 2)) / pow(10, Double(exponent - exponent / 2))
    }

    /// A value that is itself a σ — the errors' own σ, the scatter between
    /// stretches — at two figures, as every σ is said; × 10ⁿ for the very
    /// large or small. "2.41264e-05" was its six figures (seen live, 2026-11-12).
    public static func said(uncertainty value: Double) -> String {
        guard value.isFinite, value != 0 else { return value == 0 ? "0" : "\(value)" }
        let magnitude = exponent(value, figures: 2)
        if magnitude >= 6 || magnitude <= -4 {
            let mantissa = scaled(value, by: magnitude)
            return "\(rounded(mantissa, abs(mantissa)).0) × 10\(superscript(magnitude))"
        }
        return rounded(value, abs(value)).0
    }

    /// Six figures, without a trailing exponent where one is not needed, and
    /// × 10ⁿ, as with a σ, for the very large or small — never e-notation.
    static func figures(_ value: Double) -> String {
        guard value != 0 else { return "0" }
        let magnitude = exponent(value, figures: 6)
        guard magnitude >= 6 || magnitude <= -4 else { return String(format: "%.6g", value) }
        let mantissa = String(format: "%.6g", scaled(value, by: magnitude))
        return "\(mantissa) × 10\(superscript(magnitude))"
    }

    static func superscript(_ exponent: Int) -> String {
        let digits: [Character: Character] = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶",
                                              "7": "⁷", "8": "⁸", "9": "⁹", "-": "⁻"]
        return String(String(exponent).map { digits[$0] ?? $0 })
    }

    /// A unit as the app writes units: "Å", "km/s", "erg s⁻¹ cm⁻²" — astropy's
    /// text when it is none Verbinal names.
    public static func unit(_ text: String?) -> String {
        guard let text, !text.isEmpty else { return "" }
        if text.replacingOccurrences(of: " ", with: "") == "km/s" { return "km/s" }
        if let spectral = SpectralUnit.parse(text) ?? SpectralUnit.velocity(id: text) { return spectral.label }
        if let flux = FluxUnit.parse(text), flux.kind != .other, flux.kind != .relative,
           let named = FluxUnit.displayUnits.first(where: { $0 == flux }) {
            return named.label
        }
        return text
    }
}

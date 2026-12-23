// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A unit as FITS and VO files write it, read into its size in SI and its
/// powers of the base units: "erg/s/cm**2/Angstrom", "1E-17 erg/cm^2/s/Ang",
/// "W m-2 um-1", "erg / (cm2 s Angstrom)", "MJy/sr", "km/s".
///
/// What a unit measures is told by its dimensions, not by a list of
/// spellings: a flux density per wavelength is kg m⁻¹ s⁻³ however it is
/// written (plan 55, tier 0.2). Spectral and flux units both read through it.
public struct PhysicalUnit: Sendable, Equatable {
    /// Powers of kg, m, s; radians (a steradian is rad²); photons; counts.
    public struct Dimensions: Sendable, Hashable {
        public var kg = 0, m = 0, s = 0, rad = 0, photon = 0, count = 0, kelvin = 0

        public init(kg: Int = 0, m: Int = 0, s: Int = 0, rad: Int = 0, photon: Int = 0, count: Int = 0, kelvin: Int = 0) {
            self.kg = kg; self.m = m; self.s = s; self.rad = rad; self.photon = photon; self.count = count; self.kelvin = kelvin
        }

        static func + (a: Dimensions, b: Dimensions) -> Dimensions {
            Dimensions(kg: a.kg + b.kg, m: a.m + b.m, s: a.s + b.s, rad: a.rad + b.rad,
                       photon: a.photon + b.photon, count: a.count + b.count, kelvin: a.kelvin + b.kelvin)
        }

        static func * (a: Dimensions, power: Int) -> Dimensions {
            Dimensions(kg: a.kg * power, m: a.m * power, s: a.s * power, rad: a.rad * power,
                       photon: a.photon * power, count: a.count * power, kelvin: a.kelvin * power)
        }

        public static let none = Dimensions()
        public static let length = Dimensions(m: 1)
        public static let frequency = Dimensions(s: -1)
        public static let energy = Dimensions(kg: 1, m: 2, s: -2)
        public static let wavenumber = Dimensions(m: -1)
        public static let velocity = Dimensions(m: 1, s: -1)
        /// A brightness or antenna temperature, K: a radio spectrum's intensity (plan 61).
        public static let temperature = Dimensions(kelvin: 1)
        /// W m⁻² Hz⁻¹ — Fν.
        public static let fluxPerFrequency = Dimensions(kg: 1, s: -2)
        /// W m⁻² m⁻¹ — Fλ.
        public static let fluxPerWavelength = Dimensions(kg: 1, m: -1, s: -3)
        /// W m⁻² — νFν, λFλ, a line's flux.
        public static let flux = Dimensions(kg: 1, s: -3)
        /// photons s⁻¹ m⁻² m⁻¹.
        public static let photonsPerWavelength = Dimensions(m: -3, s: -1, photon: 1)
    }

    /// What one of this unit is, in SI.
    public var scale: Double
    public var dimensions: Dimensions
    /// A magnitude ("mag", "ABmag"): a logarithm, not a power of units.
    public var magnitude: MagnitudeSystem?
    /// Said to be relative ("normalized", "relative"): dimensionless by intent.
    public var isRelative = false

    public enum MagnitudeSystem: String, Sendable, Equatable { case ab, unknown }

    public init(scale: Double, dimensions: Dimensions, magnitude: MagnitudeSystem? = nil, isRelative: Bool = false) {
        self.scale = scale
        self.dimensions = dimensions
        self.magnitude = magnitude
        self.isRelative = isRelative
    }

    /// The same quantity per steradian, or not: the radians taken away.
    public var withoutSolidAngle: Dimensions { var d = dimensions; d.rad = 0; return d }
    /// A steradian is rad².
    public var isPerSolidAngle: Bool { dimensions.rad == -2 }

    // MARK: - Reading

    /// The unit `text` names; nil when a part of it is no unit known here.
    /// An empty string is dimensionless.
    public static func parse(_ text: String) -> PhysicalUnit? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return PhysicalUnit(scale: 1, dimensions: .none) }
        let lower = trimmed.lowercased()
        if relativeWords.contains(lower) { return PhysicalUnit(scale: 1, dimensions: .none, isRelative: true) }
        switch lower.replacingOccurrences(of: " ", with: "") {
        case "abmag", "mag(ab)", "magab", "ab": return PhysicalUnit(scale: 1, dimensions: .none, magnitude: .ab)
        case "mag", "mags", "magnitude": return PhysicalUnit(scale: 1, dimensions: .none, magnitude: .unknown)
        default: break
        }
        var reader = Reader(Array(trimmed))
        return reader.unit()
    }

    static let relativeWords: Set<String> = [
        "relative", "normalized", "normalised", "norm", "arbitrary", "arbitrary units", "a.u.", "au",
        "dimensionless", "unitless", "none", "1", "relative flux", "normalized flux",
    ]

    // MARK: - Base units

    struct Base { let scale: Double; let dimensions: Dimensions; let prefixable: Bool }

    private static let arcsecond = Double.pi / 648_000

    /// Exact spellings first; then an SI prefix on one that takes it.
    static let bases: [String: Base] = [
        "m": Base(scale: 1, dimensions: .length, prefixable: true),
        "micron": Base(scale: 1e-6, dimensions: .length, prefixable: false),
        "microns": Base(scale: 1e-6, dimensions: .length, prefixable: false),
        "Angstrom": Base(scale: 1e-10, dimensions: .length, prefixable: false),
        "Angstroms": Base(scale: 1e-10, dimensions: .length, prefixable: false),
        "angstrom": Base(scale: 1e-10, dimensions: .length, prefixable: false),
        "angstroms": Base(scale: 1e-10, dimensions: .length, prefixable: false),
        "ANGSTROM": Base(scale: 1e-10, dimensions: .length, prefixable: false),
        "ANGSTROMS": Base(scale: 1e-10, dimensions: .length, prefixable: false),
        "Ang": Base(scale: 1e-10, dimensions: .length, prefixable: false),
        "AA": Base(scale: 1e-10, dimensions: .length, prefixable: false),
        "A": Base(scale: 1e-10, dimensions: .length, prefixable: false),
        "Å": Base(scale: 1e-10, dimensions: .length, prefixable: false),
        "s": Base(scale: 1, dimensions: Dimensions(s: 1), prefixable: true),
        "sec": Base(scale: 1, dimensions: Dimensions(s: 1), prefixable: false),
        "second": Base(scale: 1, dimensions: Dimensions(s: 1), prefixable: false),
        "Hz": Base(scale: 1, dimensions: .frequency, prefixable: true),
        "g": Base(scale: 1e-3, dimensions: Dimensions(kg: 1), prefixable: true),
        "erg": Base(scale: 1e-7, dimensions: .energy, prefixable: false),
        "ergs": Base(scale: 1e-7, dimensions: .energy, prefixable: false),
        "J": Base(scale: 1, dimensions: .energy, prefixable: true),
        "W": Base(scale: 1, dimensions: Dimensions(kg: 1, m: 2, s: -3), prefixable: true),
        "eV": Base(scale: PhysicalConstants.codata2018.electronVolt, dimensions: .energy, prefixable: true),
        "Jy": Base(scale: 1e-26, dimensions: .fluxPerFrequency, prefixable: true),
        "K": Base(scale: 1, dimensions: .temperature, prefixable: true),
        "sr": Base(scale: 1, dimensions: Dimensions(rad: 2), prefixable: false),
        "rad": Base(scale: 1, dimensions: Dimensions(rad: 1), prefixable: false),
        "deg": Base(scale: Double.pi / 180, dimensions: Dimensions(rad: 1), prefixable: false),
        "arcmin": Base(scale: Double.pi / 10_800, dimensions: Dimensions(rad: 1), prefixable: false),
        "arcsec": Base(scale: arcsecond, dimensions: Dimensions(rad: 1), prefixable: false),
        "ph": Base(scale: 1, dimensions: Dimensions(photon: 1), prefixable: false),
        "photon": Base(scale: 1, dimensions: Dimensions(photon: 1), prefixable: false),
        "photons": Base(scale: 1, dimensions: Dimensions(photon: 1), prefixable: false),
        "ct": Base(scale: 1, dimensions: Dimensions(count: 1), prefixable: false),
        "count": Base(scale: 1, dimensions: Dimensions(count: 1), prefixable: false),
        "counts": Base(scale: 1, dimensions: Dimensions(count: 1), prefixable: false),
        "Counts": Base(scale: 1, dimensions: Dimensions(count: 1), prefixable: false),
        "DN": Base(scale: 1, dimensions: Dimensions(count: 1), prefixable: false),
        "adu": Base(scale: 1, dimensions: Dimensions(count: 1), prefixable: false),
        "ADU": Base(scale: 1, dimensions: Dimensions(count: 1), prefixable: false),
        "electron": Base(scale: 1, dimensions: Dimensions(count: 1), prefixable: false),
        "electrons": Base(scale: 1, dimensions: Dimensions(count: 1), prefixable: false),
    ]

    static let prefixes: [(String, Double)] = [
        ("da", 1e1), ("Y", 1e24), ("Z", 1e21), ("E", 1e18), ("P", 1e15), ("T", 1e12), ("G", 1e9), ("M", 1e6),
        ("k", 1e3), ("h", 1e2), ("d", 1e-1), ("c", 1e-2), ("m", 1e-3), ("u", 1e-6), ("µ", 1e-6), ("μ", 1e-6),
        ("n", 1e-9), ("p", 1e-12), ("f", 1e-15),
    ]

    static func base(named name: String) -> Base? {
        if let exact = bases[name] { return exact }
        for (prefix, factor) in prefixes where name.hasPrefix(prefix) && name.count > prefix.count {
            let rest = String(name.dropFirst(prefix.count))
            if let base = bases[rest], base.prefixable {
                return Base(scale: base.scale * factor, dimensions: base.dimensions, prefixable: false)
            }
        }
        return nil
    }

    // MARK: - The reader

    /// unit := scale? product ; product := factor (sep factor)* ;
    /// sep := "/" (inverts the next factor) | "*" | "." | " " ;
    /// factor := "(" product ")" | name exponent? ; exponent := ("**" | "^")? signed-int, or "(signed-int)".
    private struct Reader {
        let chars: [Character]
        var at = 0
        /// Parentheses open: a file's text must not recurse without end.
        var depth = 0
        /// Powers beyond these are no unit, and their sums must not overflow.
        static let largestPower = 100, largestDimension = 1000, deepest = 32

        static func inBounds(_ d: Dimensions) -> Bool {
            [d.kg, d.m, d.s, d.rad, d.photon, d.count, d.kelvin].allSatisfy { abs($0) <= largestDimension }
        }

        init(_ chars: [Character]) { self.chars = chars }

        var done: Bool { at >= chars.count }
        var current: Character? { done ? nil : chars[at] }

        mutating func skipSpaces() { while let c = current, c == " " { at += 1 } }

        mutating func unit() -> PhysicalUnit? {
            skipSpaces()
            let leading = leadingScale()
            let scale = leading ?? 1
            skipSpaces()
            func sized(_ scale: Double, _ dimensions: Dimensions) -> PhysicalUnit? {
                scale.isFinite && scale > 0 ? PhysicalUnit(scale: scale, dimensions: dimensions) : nil
            }
            if done { return sized(scale, .none) }
            // "1e-17 * erg/…": the size may be joined to the unit by a product sign.
            if leading != nil, current == "*" || current == "." { at += 1 }
            guard let product = product(), done else { return nil }
            return sized(scale * product.scale, product.dimensions)
        }

        /// "1E-17", "1e-17", "10**-17", "10^-17", "1.5", leading the unit.
        mutating func leadingScale() -> Double? {
            let start = at
            if matches("10**") || matches("10^") {
                at += matches("10**") ? 4 : 3
                if let power = power() { return pow(10, Double(power)) }
                at = start
                return nil
            }
            var text = ""
            while let c = current, c.isNumber || c == "." || c == "+" || c == "-" || ((c == "e" || c == "E") && !text.isEmpty) {
                if (c == "+" || c == "-"), let last = text.last, last != "e", last != "E" { break }
                text.append(c)
                at += 1
            }
            guard !text.isEmpty, let value = Double(text), value > 0 else { at = start; return nil }
            return value
        }

        func matches(_ text: String) -> Bool {
            let needle = Array(text)
            guard at + needle.count <= chars.count else { return false }
            return Array(chars[at..<at + needle.count]) == needle
        }

        mutating func product() -> (scale: Double, dimensions: Dimensions)? {
            var scale = 1.0, dimensions = Dimensions.none
            var invertNext = false
            // After an operator a factor must follow: "erg/s/" is no unit.
            var dangling = false
            var factors = 0
            while true {
                skipSpaces()
                guard let c = current else { break }
                if c == ")" { break }
                if c == "/" || c == "*" || c == "." {
                    guard !dangling, factors > 0 || c == "/" else { return nil }
                    invertNext = c == "/"
                    dangling = true
                    at += 1
                    continue
                }
                guard let factor = factor() else { return nil }
                let power = invertNext ? -1 : 1
                scale *= pow(factor.scale, Double(power))
                dimensions = dimensions + factor.dimensions * power
                guard Self.inBounds(dimensions) else { return nil }
                invertNext = false
                dangling = false
                factors += 1
            }
            return dangling || factors == 0 ? nil : (scale, dimensions)
        }

        mutating func factor() -> (scale: Double, dimensions: Dimensions)? {
            if current == "(" {
                at += 1
                depth += 1
                guard depth <= Self.deepest, let inner = product(), current == ")" else { return nil }
                depth -= 1
                at += 1
                guard let power = exponent() else { return nil }
                return (pow(inner.scale, Double(power)), inner.dimensions * power)
            }
            var name = ""
            while let c = current, c.isLetter || c == "µ" || c == "μ" || c == "Å" {
                name.append(c)
                at += 1
            }
            guard !name.isEmpty, let base = PhysicalUnit.base(named: name) else { return nil }
            guard let power = exponent() else { return nil }
            return (pow(base.scale, Double(power)), base.dimensions * power)
        }

        /// The factor's power, 1 when none is written; nil for a "^" or "**" with no whole number after it.
        mutating func exponent() -> Int? {
            if matches("**") { at += 2 } else if current == "^" { at += 1 } else {
                // "(2)" is a power; any other bracket starts the next factor.
                if let value = power() { return abs(value) <= Self.largestPower ? value : nil }
                return 1
            }
            return power().flatMap { abs($0) <= Self.largestPower ? $0 : nil }
        }

        /// "-17" or "(-17)"; nil, and nothing taken, for anything else.
        mutating func power() -> Int? {
            let start = at
            if current == "(" {
                at += 1
                if let value = signedInt(), current == ")" { at += 1; return value }
                at = start
                return nil
            }
            return signedInt()
        }

        mutating func signedInt() -> Int? {
            let start = at
            var text = ""
            if let c = current, c == "+" || c == "-" { text.append(c); at += 1 }
            while let c = current, c.isNumber { text.append(c); at += 1 }
            guard let value = Int(text) else { at = start; return nil }
            return value
        }
    }
}

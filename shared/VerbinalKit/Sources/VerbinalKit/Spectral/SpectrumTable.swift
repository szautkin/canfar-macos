// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A spectrum written as a table (plan 55 tier 1.4: Spec Viewer's export,
/// whole or a stretch of it): CSV with each column's unit in its name, or
/// astropy's ECSV with the units and what is known of the spectrum in its
/// header. Units are written as astropy and FITS read them, and the text
/// reader reads them back.
public enum SpectrumTable {
    public enum Format: String, CaseIterable, Codable, Sendable { case csv, ecsv }

    /// The points of `spectrum` whose place is in `range` (in its spectral
    /// unit; nil: all), as `format`. `meta` goes into an ECSV header.
    /// `maxRows`: only the first of them, for a look at what would be written.
    public static func text(_ spectrum: Spectrum1D, over range: ClosedRange<Double>? = nil, format: Format,
                            meta: [(String, String)] = [], maxRows: Int? = nil) -> String {
        let axis = spectralName(spectrum.spectralUnit.dimension)
        let spectral = spectrum.spectralUnit.machine
        let flux = spectrum.fluxUnit.machine
        // A unit Verbinal does not know is none here; the file's text goes beside it.
        let velocity = velocityMeta(spectrum.spectralUnit)
        // A flux astropy has no unit for — K, or a relative one with its own word ("normalized") — goes
        // in words beside its column, and is read back by them (plan 65).
        let worded = spectrum.fluxUnit.kind == .other || (spectrum.fluxUnit.kind == .relative && spectrum.fluxUnit.label != FluxUnit.relative.label)
        let meta = meta + (worded ? [("flux_unit_text", spectrum.fluxUnitText ?? spectrum.fluxUnit.label)] : [])
            + velocity
        let sigma = spectrum.hasUncertainty
        let orders = spectrum.segments.count > 1
        var out = ""
        switch format {
        case .csv:
            // A velocity's reference goes as comments: CSV keeps no meta (plan 65).
            for (key, value) in velocity { out += "# \(key): \(value)\n" }
            var names = ["\(axis) [\(spectral)]", flux.isEmpty ? "flux [relative]" : "flux [\(flux)]"]
            if sigma { names.append(flux.isEmpty ? "uncertainty" : "uncertainty [\(flux)]") }
            if orders { names.append("segment") }
            out += names.joined(separator: ",") + "\n"
        case .ecsv:
            out = "# %ECSV 1.0\n# ---\n# datatype:\n"
            out += column(axis, unit: spectral)
            out += column("flux", unit: flux)
            if sigma { out += column("uncertainty", unit: flux) }
            if orders { out += column("segment", unit: "", datatype: "int64") }
            if !meta.isEmpty {
                out += "# meta:\n"
                for (key, value) in meta { out += "#   \(key): \(yaml(value))\n" }
            }
            out += "# schema: astropy-2.0\n"
            out += ([axis, "flux"] + (sigma ? ["uncertainty"] : []) + (orders ? ["segment"] : [])).joined(separator: " ") + "\n"
        }
        let separator = format == .csv ? "," : " "
        var left = maxRows ?? .max
        out.reserveCapacity(out.utf8.count + min(spectrum.pointCount, left) * (sigma ? 64 : 44))
        for (index, segment) in spectrum.segments.enumerated() {
            for i in segment.indices(in: range) {
                guard left > 0 else { return out }
                left -= 1
                out += number(segment.spectral[i])
                out += separator
                out += number(segment.flux[i])
                if sigma {
                    out += separator
                    out += number(segment.uncertainty?[i] ?? .nan)
                }
                if orders {
                    out += separator
                    out += String(index + 1)
                }
                out += "\n"
            }
        }
        return out
    }

    /// What a velocity axis is from, so a table written on it is placed again
    /// (plan 65): the rest (vacuum, metres), convention, frame and offset (m/s).
    static func velocityMeta(_ unit: SpectralUnit) -> [(String, String)] {
        guard let v = unit.velocity else { return [] }
        return [("velocity_rest_m", String(v.rest)), ("velocity_convention", v.convention.rawValue),
                ("velocity_frame", v.frame), ("velocity_offset_m_s", String(v.offset))]
    }

    /// The velocity axis `meta` says, its keys as `velocityMeta` writes them; nil without them.
    static func velocityUnit(_ meta: [String: String]) -> SpectralUnit? {
        guard let rest = meta["velocity_rest_m"].flatMap(Double.init), rest > 0, rest.isFinite,
              let convention = meta["velocity_convention"].flatMap(VelocityConvention.init(rawValue:)),
              let frame = meta["velocity_frame"], !frame.isEmpty,
              let offset = meta["velocity_offset_m_s"].flatMap(Double.init), offset.isFinite else { return nil }
        return .velocity(.init(rest: rest, convention: convention, offset: offset, frame: frame))
    }

    /// One column of an ECSV header, its unit as both writers write it:
    /// none when it has none, quoted when YAML needs it.
    static func column(_ name: String, unit: String, datatype: String = "float64") -> String {
        unit.isEmpty ? "# - {name: \(name), datatype: \(datatype)}\n"
            : "# - {name: \(name), unit: \(yaml(unit)), datatype: \(datatype)}\n"
    }

    /// How many points `text` would write.
    public static func count(_ spectrum: Spectrum1D, over range: ClosedRange<Double>?) -> Int {
        spectrum.segments.reduce(0) { $0 + $1.indices(in: range).count }
    }

    static func spectralName(_ dimension: SpectralDimension) -> String {
        switch dimension {
        case .wavelength: "wavelength"
        case .frequency: "frequency"
        case .energy: "energy"
        case .wavenumber: "wavenumber"
        case .velocity: "velocity"
        }
    }

    /// Round-trips a Double; NaN as astropy writes it.
    static func number(_ value: Double) -> String { value.isFinite ? "\(value)" : "nan" }

    /// A YAML scalar, quoted when it needs to be: when it would not read back
    /// as this text. A control character is escaped, so no value leaves its
    /// comment line. A number stays a number.
    static func yaml(_ value: String) -> String {
        let plain = value.allSatisfy { $0.isLetter || $0.isNumber || " ._-/+()".contains($0) }
            && !value.isEmpty && !value.hasPrefix(" ") && !value.hasSuffix(" ")
        if plain && !readsOtherwise(value) { return value }
        var quoted = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": quoted += "\\\\"
            case "\"": quoted += "\\\""
            case "\n": quoted += "\\n"
            case "\r": quoted += "\\r"
            case "\t": quoted += "\\t"
            default:
                let breaks = CharacterSet.controlCharacters.contains(scalar) && scalar.value < 0x2000
                    || scalar == "\u{2028}" || scalar == "\u{2029}"
                quoted.unicodeScalars.append(breaks ? " " : scalar)
            }
        }
        return quoted + "\""
    }

    /// Whether YAML reads a plain `value` as something else: a word it keeps,
    /// a list's dash, a document's mark, a number led by zero (octal), a date.
    private static func readsOtherwise(_ value: String) -> Bool {
        ["true", "false", "null", "yes", "no", "on", "off"].contains(value.lowercased())
            || value == "-" || value.hasPrefix("- ") || value == "---" || value == "..."
            || value.range(of: #"^([+-]?0[0-9_]+|[0-9]{4}-[0-9]{2}-[0-9]{2})$"#, options: .regularExpression) != nil
    }
}

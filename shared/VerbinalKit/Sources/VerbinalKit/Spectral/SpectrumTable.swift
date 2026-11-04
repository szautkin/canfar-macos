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
    public static func text(_ spectrum: Spectrum1D, over range: ClosedRange<Double>? = nil, format: Format,
                            meta: [(String, String)] = []) -> String {
        let axis = spectralName(spectrum.spectralUnit.dimension)
        let spectral = UnitText.machine(spectrum.spectralUnit.label)
        let flux = spectrum.fluxUnit.kind == .relative ? "" : UnitText.machine(spectrum.fluxUnit.label)
        let sigma = spectrum.hasUncertainty
        let orders = spectrum.segments.count > 1
        var out = ""
        switch format {
        case .csv:
            var names = ["\(axis) [\(spectral)]", flux.isEmpty ? "flux [relative]" : "flux [\(flux)]"]
            if sigma { names.append(flux.isEmpty ? "uncertainty" : "uncertainty [\(flux)]") }
            if orders { names.append("segment") }
            out = names.joined(separator: ",") + "\n"
        case .ecsv:
            out = "# %ECSV 1.0\n# ---\n# datatype:\n"
            out += "# - {name: \(axis), unit: \(spectral), datatype: float64}\n"
            out += flux.isEmpty ? "# - {name: flux, datatype: float64}\n" : "# - {name: flux, unit: \(flux), datatype: float64}\n"
            if sigma { out += flux.isEmpty ? "# - {name: uncertainty, datatype: float64}\n" : "# - {name: uncertainty, unit: \(flux), datatype: float64}\n" }
            if orders { out += "# - {name: segment, datatype: int64}\n" }
            if !meta.isEmpty {
                out += "# meta:\n"
                for (key, value) in meta { out += "#   \(key): \(yaml(value))\n" }
            }
            out += "# schema: astropy-2.0\n"
            out += ([axis, "flux"] + (sigma ? ["uncertainty"] : []) + (orders ? ["segment"] : [])).joined(separator: " ") + "\n"
        }
        let separator = format == .csv ? "," : " "
        for (index, segment) in spectrum.segments.enumerated() {
            for i in 0..<segment.count where range?.contains(segment.spectral[i]) ?? true {
                var row = [number(segment.spectral[i]), number(segment.flux[i])]
                if sigma { row.append(number(segment.uncertainty?[i] ?? .nan)) }
                if orders { row.append(String(index + 1)) }
                out += row.joined(separator: separator) + "\n"
            }
        }
        return out
    }

    /// How many points `text` would write.
    public static func count(_ spectrum: Spectrum1D, over range: ClosedRange<Double>?) -> Int {
        guard let range else { return spectrum.pointCount }
        return spectrum.segments.reduce(0) { $0 + $1.spectral.filter(range.contains).count }
    }

    static func spectralName(_ dimension: SpectralDimension) -> String {
        switch dimension {
        case .wavelength: "wavelength"
        case .frequency: "frequency"
        case .energy: "energy"
        case .wavenumber: "wavenumber"
        }
    }

    /// Round-trips a Double; NaN as astropy writes it.
    static func number(_ value: Double) -> String { value.isFinite ? "\(value)" : "nan" }

    /// A YAML scalar, quoted when it needs to be.
    static func yaml(_ value: String) -> String {
        let plain = value.allSatisfy { $0.isLetter || $0.isNumber || " ._-/+()".contains($0) }
            && !value.isEmpty && !value.hasPrefix(" ") && !value.hasSuffix(" ")
        if plain { return value }
        return "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

/// Units as people read them, and as files and astropy do.
public enum UnitText {
    /// "Å" → "Angstrom", "μm" → "um", "erg s⁻¹ cm⁻² Å⁻¹" → "erg s-1 cm-2
    /// Angstrom-1", "AB mag" → "mag(AB)", "photons" → "ph". A label that is
    /// already plain is kept.
    public static func machine(_ label: String) -> String {
        switch label {
        case "AB mag": return "mag(AB)"
        default: break
        }
        var out = ""
        for c in label {
            switch c {
            case "Å": out += "Angstrom"
            case "μ", "µ": out += "u"
            case "⁻": out += "-"
            case "⁰": out += "0"
            case "¹": out += "1"
            case "²": out += "2"
            case "³": out += "3"
            case "⁴": out += "4"
            case "⁵": out += "5"
            case "⁶": out += "6"
            case "⁷": out += "7"
            case "⁸": out += "8"
            case "⁹": out += "9"
            default: out.append(c)
            }
        }
        return out.replacingOccurrences(of: "photons", with: "ph")
    }
}

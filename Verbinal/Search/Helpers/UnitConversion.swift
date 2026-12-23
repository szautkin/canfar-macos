// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

// MARK: - Physical Constants (CGS-compatible, from CADC adql-manager)

private let speedOfLight = 2.997925e8       // m/s
private let planckConstant = 6.6262e-27     // erg·s
private let ergPerEV = 1.602192e-12         // 1 eV in ergs

// MARK: - Spectral Unit Factors

private let wavelengthFactors: [String: Double] = [
    "m": 1, "cm": 1e-2, "mm": 1e-3, "um": 1e-6, "nm": 1e-9, "a": 1e-10,
]

private let frequencyFactors: [String: Double] = [
    "hz": 1, "khz": 1e3, "mhz": 1e6, "ghz": 1e9,
]

private let energyFactors: [String: Double] = [
    "ev": 1, "kev": 1e3, "mev": 1e6, "gev": 1e9,
]

// Ordered longest first for greedy match
private let spectralSuffixPattern = try! NSRegularExpression(
    pattern: "(?:GHz|MHz|kHz|GeV|MeV|keV|nm|um|mm|cm|Hz|eV|A|m)$",
    options: .caseInsensitive
)

// MARK: - Time Unit Factors

private let secondsFactors: [String: Double] = [
    "s": 1, "m": 60, "h": 3600, "d": 86400, "y": 31536000,
]

private let daysFactors: [String: Double] = [
    "s": 1.0 / 86400, "m": 1.0 / 1440, "h": 1.0 / 24, "d": 1, "y": 365,
]

private let timeSuffixPattern = try! NSRegularExpression(
    pattern: "[smhdy]$",
    options: .caseInsensitive
)

// MARK: - Suffixes

/// The number and the trailing unit `pattern` finds, lowercased.
private func splitSuffix(_ input: String, _ pattern: NSRegularExpression) -> (numeric: String, suffix: String?) {
    let trimmed = input.trimmingCharacters(in: .whitespaces)
    let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
    guard let match = pattern.firstMatch(in: trimmed, range: range),
          let matchRange = Range(match.range, in: trimmed) else { return (trimmed, nil) }
    let numeric = String(trimmed[..<matchRange.lowerBound]).trimmingCharacters(in: .whitespaces)
    return (numeric, String(trimmed[matchRange]).lowercased())
}

// MARK: - Spectral Normalization

/// Extract the trailing spectral unit suffix from a value string.
func extractSpectralSuffix(_ input: String) -> (numeric: String, suffix: String?) {
    splitSuffix(input, spectralSuffixPattern)
}

/// Convert a spectral value string (with optional unit suffix) to metres.
/// - Parameters:
///   - input: User input like "800nm", "5GeV", "300GHz", "0.2"
///   - inheritedSuffix: Optional suffix inherited from the other side of a range
/// - Returns: The value in metres
func normalizeToMetres(_ input: String, inheritedSuffix: String? = nil) throws -> Double {
    let (numeric, suffix) = extractSpectralSuffix(input)
    let unit = suffix ?? inheritedSuffix

    let cannotParse = SearchError.parseError("Cannot parse spectral value: \"\(input.trimmingCharacters(in: .whitespaces))\"")
    guard let value = Double(numeric), value.isFinite else { throw cannotParse }

    guard let unit else {
        // No unit — assume already in metres
        return value
    }

    // Wavelength → direct factor
    if let factor = wavelengthFactors[unit] {
        return value * factor
    }

    // c/ν and hc/E: nothing at or below zero is a frequency or an energy.
    if runsAgainstWavelength(unit), value <= 0 { throw cannotParse }

    // Frequency → c / freq_in_Hz
    if let factor = frequencyFactors[unit] {
        return speedOfLight / (value * factor)
    }

    // Energy → (h * c) / (eV_to_erg * E_in_eV)
    if let factor = energyFactors[unit] {
        return (planckConstant * speedOfLight) / (ergPerEV * value * factor)
    }

    throw SearchError.parseError("Unknown spectral unit: \"\(unit)\"")
}

/// Whether a number in this unit falls as the wavelength rises.
func runsAgainstWavelength(_ unit: String?) -> Bool {
    guard let unit else { return false }
    return frequencyFactors[unit] != nil || energyFactors[unit] != nil
}

// MARK: - Time Normalization

/// Extract the trailing time unit suffix from a value string.
func extractTimeSuffix(_ input: String) -> (numeric: String, suffix: String?) {
    splitSuffix(input, timeSuffixPattern)
}

/// The unit a time column is kept in.
enum TimeUnit: String {
    case seconds = "s"
    case days = "d"

    fileprivate var factors: [String: Double] {
        self == .seconds ? secondsFactors : daysFactors
    }
}

/// Normalize a time value to the canonical unit (seconds or days).
/// - Parameters:
///   - input: User input like "30", "1m", "2.5h"
///   - defaultUnit: The canonical unit
///   - inheritedSuffix: Optional suffix inherited from the other side of a range
/// - Returns: The value expressed in the canonical unit
func normalizeTimeValue(_ input: String, defaultUnit: TimeUnit, inheritedSuffix: String? = nil) throws -> Double {
    let (numeric, suffix) = extractTimeSuffix(input)
    let unit = suffix ?? inheritedSuffix ?? defaultUnit.rawValue

    guard let value = Double(numeric) else {
        throw SearchError.parseError("Cannot parse time value: \"\(input.trimmingCharacters(in: .whitespaces))\"")
    }

    guard let factor = defaultUnit.factors[unit] else {
        throw SearchError.parseError("Unknown time unit: \"\(unit)\"")
    }

    return value * factor
}

// MARK: - Pixel Scale Normalization

/// Normalize pixel scale value to degrees.
/// Pixel scale input may have a unit suffix (arcsec, arcmin, deg).
/// Default unit is arcseconds.
func normalizePixelScaleToDegrees(_ input: String) throws -> Double {
    let trimmed = input.trimmingCharacters(in: .whitespaces)

    for (unitSuffix, factor) in ADQL.pixelScaleFactors {
        if trimmed.lowercased().hasSuffix(unitSuffix) {
            let numeric = String(trimmed.dropLast(unitSuffix.count)).trimmingCharacters(in: .whitespaces)
            guard let value = Double(numeric) else {
                throw SearchError.parseError("Cannot parse pixel scale: \"\(trimmed)\"")
            }
            return (value * factor) / 3600.0
        }
    }

    // No suffix — assume arcseconds
    guard let value = Double(trimmed) else {
        throw SearchError.parseError("Cannot parse pixel scale: \"\(trimmed)\"")
    }
    return value / 3600.0
}

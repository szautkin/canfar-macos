// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Build ADQL WHERE clauses for spectral constraints.
///
/// Coverage (energy.bounds.samples): overlap semantics
/// Numeric fields (sampleSize, bounds.width, restwav): standard range with metre normalization
/// Resolving power: standard range, dimensionless (no unit normalization)
enum SpectralBuilder {

    static func buildWhere(
        coverage: String,
        sampling: String,
        resolvingPower: String,
        bandpassWidth: String,
        restFrameEnergy: String
    ) -> [String] {
        var clauses: [String] = []

        if let clause = buildCoverageClause(coverage) {
            clauses.append(clause)
        }

        if let clause = buildSpectralNumericClause(sampling, column: SpectralTAPColumns.sampleSize) {
            clauses.append(clause)
        }

        if let clause = buildSpectralNumericClause(bandpassWidth, column: SpectralTAPColumns.boundsWidth) {
            clauses.append(clause)
        }

        if let clause = buildSpectralNumericClause(restFrameEnergy, column: SpectralTAPColumns.restwav) {
            clauses.append(clause)
        }

        if let clause = buildDimensionlessClause(resolvingPower, column: SpectralTAPColumns.resolvingPower) {
            clauses.append(clause)
        }

        return clauses
    }

    // MARK: - Coverage (Overlap Semantics)

    /// The wavelengths a coverage entry asks for, in metres; nil at an
    /// open end. What the query searches and what a cutout starts from.
    static func coverageInterval(_ value: String) -> (min: Double?, max: Double?)? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let parsed = parseRangeRaw(trimmed) else { return nil }

        switch inWavelength(parsed) {
        case .range(let lowerRaw, let upperRaw):
            let inherited = extractSpectralSuffix(lowerRaw).suffix ?? extractSpectralSuffix(upperRaw).suffix
            guard let valA = try? normalizeToMetres(lowerRaw, inheritedSuffix: inherited),
                  let valB = try? normalizeToMetres(upperRaw, inheritedSuffix: inherited) else { return nil }
            return (min(valA, valB), max(valA, valB))
        case .lessThan(let bound), .lessThanEquals(let bound):
            guard let upper = try? normalizeToMetres(bound) else { return nil }
            return (nil, upper)
        case .greaterThan(let bound), .greaterThanEquals(let bound):
            guard let lower = try? normalizeToMetres(bound) else { return nil }
            return (lower, nil)
        case .equals(let text):
            guard let m = try? normalizeToMetres(text) else { return nil }
            return (m, m)
        }
    }

    private static func buildCoverageClause(_ value: String) -> String? {
        let lowerCol = SpectralTAPColumns.boundsLower
        let upperCol = SpectralTAPColumns.boundsUpper
        switch coverageInterval(value) {
        case (let lower?, let upper?)?: return "\(lowerCol) <= \(upper) AND \(lower) <= \(upperCol)"
        case (nil, let upper?)?: return "\(lowerCol) <= \(upper)"
        case (let lower?, nil)?: return "\(lower) <= \(upperCol)"
        default: return nil
        }
    }

    /// A one-sided bound typed as a frequency or an energy, turned to bound
    /// wavelength: above 5 keV is below the wavelength of 5 keV.
    private static func inWavelength(_ raw: ParsedRangeRaw) -> ParsedRangeRaw {
        func turns(_ bound: String) -> Bool { runsAgainstWavelength(extractSpectralSuffix(bound).suffix) }
        return switch raw {
        case .lessThan(let bound) where turns(bound): .greaterThan(bound)
        case .lessThanEquals(let bound) where turns(bound): .greaterThanEquals(bound)
        case .greaterThan(let bound) where turns(bound): .lessThan(bound)
        case .greaterThanEquals(let bound) where turns(bound): .lessThanEquals(bound)
        default: raw
        }
    }

    // MARK: - Spectral Numeric (Metre Normalization)

    private static func buildSpectralNumericClause(_ value: String, column: String) -> String? {
        guard let raw = parseRangeRaw(value) else { return nil }
        // A width or a sample size given in frequency is not turned: it is no
        // position on the spectrum.
        return numericRangeClause(column == SpectralTAPColumns.restwav ? inWavelength(raw) : raw, column: column,
                                  suffix: { extractSpectralSuffix($0).suffix }) { text, inherited in
            try normalizeToMetres(text, inheritedSuffix: inherited)
        }
    }

    // MARK: - Dimensionless (Resolving Power)

    private static func buildDimensionlessClause(_ value: String, column: String) -> String? {
        guard let raw = parseRangeRaw(value) else { return nil }
        return numericRangeClause(raw, column: column) { text, _ in
            guard let number = Double(text) else { throw SearchError.parseError("Cannot parse value: \"\(text)\"") }
            return number
        }
    }
}

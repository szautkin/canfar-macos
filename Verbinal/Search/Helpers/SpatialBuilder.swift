// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Build ADQL WHERE clauses for spatial constraints.
///
/// Three modes:
///   1. Name match (resolver=NONE or no coords): `lower(target_name) LIKE '%value%'`
///   2. Resolved target: `INTERSECTS(CIRCLE('ICRS', ra, dec, radius), position_bounds) = 1`
///   3. Coordinate range: `INTERSECTS(RANGE_S2D(...), position_bounds) = 1`
enum SpatialBuilder {

    struct Params {
        var target: String
        var resolver: ResolverValue
        var resolverCoords: (ra: String, dec: String)?
        var pixelScale: String
        /// The Radius field: degrees, or with a unit; empty for the default.
        var searchRadius: String = ""
    }

    /// The Radius field's radius in degrees; nil when it is empty or not one.
    static func radiusDegrees(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.range(of: #"^[0-9.eE+-]+\s*(arcmin|arcsec|deg|')?$"#, options: [.regularExpression, .caseInsensitive]) != nil
        else { return nil }
        let degrees = parseRadius(trimmed)
        return degrees > 0 ? degrees : nil
    }

    /// A position typed or pasted — "RA Dec", with a radius or not, or a
    /// range "raLo..raHi decLo..decHi" — searched as written: there is no name
    /// to resolve. The resolver was asked about "10.68 41.27 180deg" for 3 s,
    /// and its answer not used (handout 75, FIX-4f).
    static func isPosition(_ text: String) -> Bool {
        let target = text.trimmingCharacters(in: .whitespaces)
        return parseCoordinatePair(target) != nil || parseCoordRange(target) != nil
    }

    /// The cone a search looks in, degrees: a typed position (with its
    /// radius), or a resolved target at the default or given radius. Nil for
    /// a name match or a coordinate range. What the query searches and what
    /// a cutout of a result starts from.
    static func circle(_ params: Params) -> (ra: Double, dec: Double, radius: Double)? {
        let target = params.target.trimmingCharacters(in: .whitespaces)
        guard !target.isEmpty, parseCoordRange(target) == nil else { return nil }
        // The Radius field's, else 1′ — unless one is typed after the target.
        let fieldRadius = radiusDegrees(params.searchRadius) ?? ADQL.defaultSearchRadius
        // A pasted position is a cone search, whatever the resolver says.
        if let pair = parseCoordinatePair(target, defaultRadius: fieldRadius) { return pair }
        guard let coords = params.resolverCoords, let ra = Double(coords.ra), let dec = Double(coords.dec) else { return nil }
        // A radius after the target's name: "M31 0.5deg".
        return (ra, dec, nameAndRadius(target).radius ?? fieldRadius)
    }

    /// A target's name, and the radius typed after it, which carries its unit:
    /// "M101 0.2deg" is M101 at 0.2°; "NGC 1275" and "SN 2023ixf" are names.
    /// Any last word was read as a radius: "NGC 1275" as 1275°, "SN 2023ixf"
    /// as the default 1′ over the Radius field's (QA 76-S-1).
    static func nameAndRadius(_ target: String) -> (name: String, radius: Double?) {
        let trimmed = target.trimmingCharacters(in: .whitespaces)
        let parts = trimmed.split(whereSeparator: \.isWhitespace)
        guard parts.count > 1, let last = parts.last,
              last.range(of: #"^([0-9]*\.)?[0-9]+([eE][+-]?[0-9]+)?(deg|arcmin|arcsec|')$"#,
                         options: [.regularExpression, .caseInsensitive]) != nil
        else { return (trimmed, nil) }
        let degrees = parseRadius(String(last))
        guard degrees > 0 else { return (trimmed, nil) }
        return (parts.dropLast().joined(separator: " "), degrees)
    }

    static func buildWhere(_ params: Params) -> [String] {
        var clauses: [String] = []
        let targetTrimmed = params.target.trimmingCharacters(in: .whitespaces)

        if !targetTrimmed.isEmpty {
            // Check for coordinate range mode: "raLo..raHi decLo..decHi"
            if let range = parseCoordRange(targetTrimmed) {
                clauses.append(
                    "INTERSECTS( RANGE_S2D(\(range.raLo), \(range.raHi), \(range.decLo), \(range.decHi)), \(SpatialTAPColumns.positionBounds) ) = 1"
                )
            } else if let (ra, dec, radius) = circle(params) {
                clauses.append(
                    "INTERSECTS( CIRCLE('ICRS', \(ra), \(dec), \(radius)), \(SpatialTAPColumns.positionBounds) ) = 1"
                )
            } else {
                // Name match mode — plain text target name substring search
                let escaped = escapeSql(nameAndRadius(targetTrimmed).name.lowercased())
                clauses.append(
                    "lower(\(SpatialTAPColumns.targetName)) LIKE '%\(escaped)%'"
                )
            }
        }

        // Pixel scale
        let pixelTrimmed = params.pixelScale.trimmingCharacters(in: .whitespaces)
        if !pixelTrimmed.isEmpty, let clause = buildPixelScaleClause(pixelTrimmed) {
            clauses.append(clause)
        }

        return clauses
    }

    // MARK: - Private

    /// Parse a coordinate pair from the target field.
    /// Accepts: "RA DEC" or "RA DEC RADIUS" where RA/DEC are decimal degrees
    /// or colon sexagesimal (`00:42:44.3 +41:16:09`, as Copy Details, Simbad
    /// and DS9 write it) and RADIUS is an optional value with optional unit
    /// (deg/arcmin/arcsec). Returns nil if the input doesn't look like a
    /// coordinate pair (e.g. "M31").
    static func parseCoordinatePair(_ input: String, defaultRadius: Double = ADQL.defaultSearchRadius)
        -> (ra: Double, dec: Double, radius: Double)? {
        let parts = input.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        guard parts.count >= 2 else { return nil }

        guard let ra = Sexagesimal.rightAscension(parts[0]),
              let dec = Sexagesimal.declination(parts[1]) else { return nil }

        // Optional third token: search radius with optional unit
        var radius = defaultRadius
        if parts.count >= 3 {
            let parsed = parseRadius(parts[2])
            if parsed > 0 { radius = parsed }
        }

        return (ra, dec, radius)
    }

    private static func parseCoordRange(_ input: String) -> (raLo: Double, raHi: Double, decLo: Double, decHi: Double)? {
        let parts = input.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        guard parts.count == 2,
              parts[0].contains(".."), parts[1].contains("..") else { return nil }

        let raParts = parts[0].components(separatedBy: "..")
        let decParts = parts[1].components(separatedBy: "..")
        guard raParts.count == 2, decParts.count == 2 else { return nil }

        guard let raLo = Double(raParts[0]), let raHi = Double(raParts[1]),
              let decLo = Double(decParts[0]), let decHi = Double(decParts[1]) else { return nil }

        return (raLo, raHi, decLo, decHi)
    }

    /// Compiled once at module load. Fails at load rather than per call if the
    /// pattern is ever edited incorrectly.
    private static let radiusPattern: NSRegularExpression = {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(
            pattern: #"([0-9.eE+-]+)\s*(arcmin|arcsec|deg)?$"#,
            options: .caseInsensitive
        )
    }()

    private static func parseRadius(_ input: String) -> Double {
        var trimmed = input.trimmingCharacters(in: .whitespaces)
        trimmed = trimmed.replacingOccurrences(of: "'", with: "arcmin")

        let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        guard let match = radiusPattern.firstMatch(in: trimmed, range: nsRange),
              let valueRange = Range(match.range(at: 1), in: trimmed),
              let value = Double(trimmed[valueRange]) else {
            return ADQL.defaultSearchRadius
        }

        if match.range(at: 2).location != NSNotFound,
           let unitRange = Range(match.range(at: 2), in: trimmed) {
            let unit = String(trimmed[unitRange]).lowercased()
            if unit == "arcmin" { return value / 60 }
            if unit == "arcsec" { return value / 3600 }
        }
        // "deg" or no unit → already degrees
        return value
    }

    private static func buildPixelScaleClause(_ value: String) -> String? {
        let column = SpatialTAPColumns.sampleSize
        guard let raw = parseRangeRaw(value) else { return nil }

        switch raw.operand {
        case .range:
            guard let lowerRaw = raw.lowerRaw, let upperRaw = raw.upperRaw,
                  let lower = try? normalizePixelScaleToDegrees(lowerRaw),
                  let upper = try? normalizePixelScaleToDegrees(upperRaw) else { return nil }
            return "\(column) >= \(lower) AND \(column) <= \(upper)"
        case .lessThan:
            guard let upperRaw = raw.upperRaw, let upper = try? normalizePixelScaleToDegrees(upperRaw) else { return nil }
            return "\(column) < \(upper)"
        case .lessThanEquals:
            guard let upperRaw = raw.upperRaw, let upper = try? normalizePixelScaleToDegrees(upperRaw) else { return nil }
            return "\(column) <= \(upper)"
        case .greaterThan:
            guard let lowerRaw = raw.lowerRaw, let lower = try? normalizePixelScaleToDegrees(lowerRaw) else { return nil }
            return "\(column) > \(lower)"
        case .greaterThanEquals:
            guard let lowerRaw = raw.lowerRaw, let lower = try? normalizePixelScaleToDegrees(lowerRaw) else { return nil }
            return "\(column) >= \(lower)"
        case .equals:
            guard let valueRaw = raw.valueRaw, let val = try? normalizePixelScaleToDegrees(valueRaw) else { return nil }
            return "\(column) = \(val)"
        }
    }
}

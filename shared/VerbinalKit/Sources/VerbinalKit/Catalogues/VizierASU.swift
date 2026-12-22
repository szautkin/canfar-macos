// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A cone search through VizieR's own interface (ASU, `/viz-bin/asu-tsv`),
/// which every mirror serves where TAP is CDS's alone (plan 58 B3). The answer
/// has the shape of the TAP one: the catalogue's columns, nearest first, each
/// row's separation in `sep_arcsec`, computed by Verbinal from the same
/// position columns TAP's `DISTANCE` uses.
public enum VizierASU {
    /// What a cone asks for.
    public struct Cone: Sendable, Equatable {
        public var catalogue: String
        public var raDeg: Double
        public var decDeg: Double
        public var radiusDeg: Double
        public var raColumn: String
        public var decColumn: String
        /// The catalogue's columns; all of them when nil.
        public var columns: [String]?
        public var maxRec: Int

        public init(catalogue: String, raDeg: Double, decDeg: Double, radiusDeg: Double, raColumn: String, decColumn: String,
                    columns: [String]?, maxRec: Int) {
            self.catalogue = catalogue
            self.raDeg = raDeg
            self.decDeg = decDeg
            self.radiusDeg = radiusDeg
            self.raColumn = raColumn
            self.decColumn = decColumn
            self.columns = columns
            self.maxRec = maxRec
        }

        var chosen: [String]? {
            let names = (columns ?? []).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            return names.isEmpty ? nil : names
        }
    }

    /// Why an answer cannot be used, in VizieR's words where it gave them.
    public enum Refusal: Error, Equatable, LocalizedError {
        /// The mirror has no such catalogue or table: another may (D5).
        case noSuchCatalogue(String)
        /// The query is wrong: every mirror will say the same.
        case refused(String)
        /// The answer is not a table at all: the host is the problem.
        case unreadable(String)

        public var errorDescription: String? {
            switch self {
            case .noSuchCatalogue(let why), .refused(let why), .unreadable(let why): why
            }
        }
    }

    /// The request: `-source`, the cone in decimal degrees, the radius in
    /// arcseconds, the columns plus the position ones, nearest first.
    public static func url(base: String, cone: Cone) -> URL? {
        guard var components = URLComponents(string: (base.hasSuffix("/") ? String(base.dropLast()) : base) + "/asu-tsv") else {
            return nil
        }
        let sign = cone.decDeg < 0 ? "-" : "+"
        // The columns asked for and the position ones, or every column.
        let out = cone.chosen.map { chosen in
            URLQueryItem(name: "-out", value: (chosen + [cone.raColumn, cone.decColumn].filter { !chosen.contains($0) })
                .joined(separator: ","))
        } ?? URLQueryItem(name: "-out.all", value: nil)
        components.queryItems = [
            URLQueryItem(name: "-source", value: cone.catalogue),
            URLQueryItem(name: "-c", value: "\(cone.raDeg) \(sign)\(abs(cone.decDeg))"),
            URLQueryItem(name: "-c.eq", value: "J2000"),
            URLQueryItem(name: "-c.rs", value: String(cone.radiusDeg * 3600)),
            out,
            URLQueryItem(name: "-out.max", value: String(Swift.max(0, cone.maxRec))),
            URLQueryItem(name: "-sort", value: "_r"),
            URLQueryItem(name: "-oc.form", value: "d"),
        ]
        return components.url
    }

    /// The answer as TAP gives it: headers and rows, nearest first, with
    /// `sep_arcsec` last; only the columns asked for, when any were.
    public static func table(_ tsv: String, cone: Cone) throws -> (headers: [String], rows: [[String]]) {
        // One line per line, whether the server ends them in CRLF or LF: split on
        // both, CRLF would be an empty line after each, and the table ends at one.
        let lines = tsv.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            .map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
        let comments = lines.filter { $0.hasPrefix("#") }
        // A proxy's error page, or anything not VizieR's: the host's trouble.
        guard comments.contains(where: { $0.contains("VizieR") || $0.hasPrefix("#INFO") }) else {
            throw Refusal.unreadable("the answer is not VizieR's")
        }
        // VizieR says what went wrong as `#INFO	Error=…`; a column's own
        // description ("Mean error on RA") is no error.
        if let error = comments.first(where: { $0.hasPrefix("#INFO") && $0.contains("Error=") }) {
            let why = String(error[error.range(of: "Error=")!.upperBound...]).trimmingCharacters(in: .whitespaces)
            let lower = why.lowercased()
            if lower.contains("not found") || lower.contains("unknown") || lower.contains("no catalogue") || lower.contains("no table") {
                throw Refusal.noSuchCatalogue(why)
            }
            throw Refusal.refused(why)
        }
        guard cone.raDeg.isFinite, (-90...90).contains(cone.decDeg), cone.radiusDeg.isFinite, cone.radiusDeg >= 0 else {
            throw Refusal.refused("the cone's centre or radius is out of range")
        }
        // The first table: its names, then its units, then dashes, then rows.
        let body = lines.drop { $0.hasPrefix("#") || $0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let headerLine = body.first else {
            // Nothing in the cone still names its table; an answer that names
            // none was cut short, or is not a result: the next mirror is asked.
            guard comments.contains(where: { $0.hasPrefix("#Table") || $0.hasPrefix("#RESOURCE") }) else {
                throw Refusal.unreadable("the answer holds no table")
            }
            return (headers: (cone.chosen ?? []) + ["sep_arcsec"], rows: [])
        }
        let names = headerLine.components(separatedBy: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
        // Units, then dashes, stand between the names and the rows.
        let dashes = body.dropFirst(2).first?.trimmingCharacters(in: .whitespaces) ?? ""
        guard dashes.hasPrefix("-") else { throw Refusal.unreadable("the answer's table is cut short") }
        var rows: [[String]] = []
        for line in body.dropFirst(3) {
            if line.trimmingCharacters(in: .whitespaces).isEmpty || line.hasPrefix("#") { break }
            rows.append(line.components(separatedBy: "\t").map { $0.trimmingCharacters(in: .whitespaces) })
        }
        guard let raIndex = names.firstIndex(of: cone.raColumn), let decIndex = names.firstIndex(of: cone.decColumn) else {
            throw Refusal.refused("\(cone.catalogue) has no \(cone.raColumn) or \(cone.decColumn) column: pass raColumn and decColumn, or it holds no positions")
        }
        let unknown = (cone.chosen ?? []).filter { !names.contains($0) }
        guard unknown.isEmpty else {
            throw Refusal.refused("\(cone.catalogue) has no column \(unknown.joined(separator: ", "))")
        }
        let keep: [Int] = cone.chosen.map { chosen in chosen.compactMap { names.firstIndex(of: $0) } }
            ?? names.indices.filter { !names[$0].hasPrefix("_") }
        var measured: [(row: [String], sep: Double)] = []
        for row in rows where row.count == names.count {
            guard let ra = degrees(row[raIndex], hours: true), let dec = degrees(row[decIndex], hours: false) else { continue }
            let sep = separationArcsec(ra, dec, cone.raDeg, cone.decDeg)
            guard sep <= cone.radiusDeg * 3600 + 1e-6 else { continue }
            measured.append((keep.map { row[$0] }, sep))
        }
        measured.sort { $0.sep < $1.sep }
        let kept = measured.prefix(Swift.max(0, cone.maxRec)).map { $0.row + [format($0.sep)] }
        return (headers: keep.map { names[$0] } + ["sep_arcsec"], rows: Array(kept))
    }

    /// A position as VizieR writes it: decimal degrees, or sexagesimal
    /// (hours for right ascension).
    static func degrees(_ text: String, hours: Bool) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if let value = Double(trimmed) {
            return value.isFinite && (hours || (-90...90).contains(value)) ? value : nil
        }
        return hours ? Sexagesimal.rightAscension(trimmed) : Sexagesimal.declination(trimmed)
    }

    /// Great-circle separation in arcseconds, by the haversine formula, as
    /// ADQL's `DISTANCE` gives it.
    public static func separationArcsec(_ ra1: Double, _ dec1: Double, _ ra2: Double, _ dec2: Double) -> Double {
        SkyGeometry.distance(SkyPoint(ra: ra1, dec: dec1), SkyPoint(ra: ra2, dec: dec2)) * 3600
    }

    static func format(_ arcsec: Double) -> String { String(format: "%.4f", arcsec) }
}

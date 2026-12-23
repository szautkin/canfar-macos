// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A source's photometry: flux points, one per band — an SED's (plan 55
/// 2.10). Read from a CSV, whitespace or ECSV table with a column for the
/// band's wavelength or frequency, one for the flux density or the AB
/// magnitude, and, when there are, its σ and the band's name. AB magnitudes
/// are converted to jansky, and the answer says so; Vega magnitudes are
/// refused, since each band's zero point would have to be guessed.
public struct PhotometryTable: Sendable, Equatable {
    public struct Point: Sendable, Equatable {
        /// The band's name, as the table gives it: "2MASS J", "WISE W1".
        public var band: String?
        /// Where it is, in `spectralUnit`.
        public var spectral: Double
        /// Its flux density, in `fluxUnit`.
        public var flux: Double
        public var sigma: Double?

        public init(band: String?, spectral: Double, flux: Double, sigma: Double?) {
            self.band = band
            self.spectral = spectral
            self.flux = flux
            self.sigma = sigma
        }
    }

    /// In order along the spectral axis.
    public var points: [Point]
    public var spectralUnit: SpectralUnit
    public var fluxUnit: FluxUnit
    /// What was read from which column.
    public var detail: String
    /// What the table did not say and was taken to be.
    public var assumptions: [String]
    /// Whose word its magnitudes are AB on (plan 59 1.5): the table's (a
    /// column or unit that says AB), or the person's; nil for flux densities.
    public var magnitudes: SourceFacts.Origin?

    public init(points: [Point], spectralUnit: SpectralUnit, fluxUnit: FluxUnit, detail: String, assumptions: [String],
                magnitudes: SourceFacts.Origin? = nil) {
        self.points = points.sorted { $0.spectral < $1.spectral }
        self.spectralUnit = spectralUnit
        self.fluxUnit = fluxUnit
        self.detail = detail
        self.assumptions = assumptions
        self.magnitudes = magnitudes
    }

    /// Why a table could not be read as photometry.
    public enum Problem: Error, Equatable, Sendable {
        case noColumns
        case noSpectralUnit
        case vegaMagnitudes
        /// Magnitudes that do not say their system: refused until the person
        /// says they are AB (plan 59 A3), as `remedy` says.
        case magnitudeSystemUnknown
        case tooFewPoints(Int)

        /// What the person can say for it to open: AB, for magnitudes that
        /// do not say; nothing for the rest — Vega's zero points are per band.
        public var remedy: SourceFacts? {
            self == .magnitudeSystemUnknown ? SourceFacts(magnitudes: .ab) : nil
        }

        public var english: String {
            switch self {
            case .noColumns: "It names no column for the bands' wavelength or frequency and one for their flux or magnitude."
            case .noSpectralUnit: "It names no unit for the bands' wavelength or frequency."
            case .vegaMagnitudes: "Its magnitudes are not AB: each band's zero point would have to be guessed. Give flux densities or AB magnitudes."
            case .magnitudeSystemUnknown: "Its magnitudes do not say their system. Say they are AB (magnitudes: AB), or give flux densities: Vega magnitudes are not taken, as each band's zero point would have to be guessed."
            case .tooFewPoints(let count): "It holds \(count) point\(count == 1 ? "" : "s"); photometry needs at least 2."
            }
        }
    }

    static let bandNames = ["band", "filter", "passband", "bandpass", "name", "filter_name"]
    static let spectralNames = ["wavelength", "wave", "lambda", "lam", "wl", "effective_wavelength", "lambda_eff",
                                "freq", "frequency", "nu"]
    static let fluxNames = ["flux", "flux_density", "fnu", "f_nu", "flam", "f_lambda", "sed_flux", "fluxdensity"]
    static let magnitudeNames = ["mag", "magnitude", "abmag", "ab_mag", "mag_ab", "ab"]
    /// Magnitude columns whose name says AB.
    static let abNames = ["abmag", "ab_mag", "mag_ab", "ab"]
    static let vegaNames = ["vegamag", "vega_mag", "mag_vega"]
    /// An error column's names: of the values' own kind, else one that says neither.
    static let fluxErrorNames = ["flux_err", "flux_error", "e_flux", "sed_eflux"]
    static let magnitudeErrorNames = ["mag_err", "e_mag", "magerr"]
    static let errorNames = ["error", "err", "sigma", "uncertainty", "unc"]
    private static let columnNames = Set(bandNames + spectralNames + fluxNames + magnitudeNames + vegaNames
                                         + errorNames + fluxErrorNames + magnitudeErrorNames)

    /// Whether `text` is laid out as photometry rather than a spectrum: it
    /// names a band column, or magnitudes.
    public static func looksLikePhotometry(_ text: String) -> Bool {
        guard let header = header(of: text) else { return false }
        let names = header.map(TextSpectrumReader.bareName)
        return names.contains { bandNames.contains($0) || magnitudeNames.contains($0) || vegaNames.contains($0) }
    }

    /// The table in `text`, with what the person said of it (`said`): its
    /// magnitudes' system, when the table does not say it.
    public static func read(text: String, said: SourceFacts = SourceFacts()) throws(Problem) -> PhotometryTable {
        var ecsvUnits: [String: String] = [:]
        var header: [String]?
        var rows: [[String]] = []
        let isECSV = text.hasPrefix("# %ECSV")
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#") {
                if isECSV, let (column, unit) = TextSpectrumReader.ecsvUnit(line) { ecsvUnits[column] = unit }
                continue
            }
            let fields = fieldsOf(line)
            if header == nil, fields.contains(where: { Double($0) == nil && !$0.isEmpty }),
               fields.contains(where: { Self.isColumnName($0) }) {
                header = fields
            } else {
                rows.append(fields)
            }
        }
        guard let header else { throw .noColumns }
        let names = header.map(TextSpectrumReader.bareName)
        func index(_ candidates: [String]) -> Int? { names.indices.first { candidates.contains(names[$0]) } }
        if index(vegaNames) != nil { throw .vegaMagnitudes }
        guard let spectralIndex = index(spectralNames) else { throw .noColumns }
        let magnitudeIndex = index(magnitudeNames)
        guard let valueIndex = index(fluxNames) ?? magnitudeIndex else { throw .noColumns }
        let isMagnitude = index(fluxNames) == nil
        let errorIndex = index(isMagnitude ? magnitudeErrorNames : fluxErrorNames) ?? index(errorNames)
        let bandIndex = index(bandNames)

        var assumptions: [String] = []
        let spectralName = header[spectralIndex]
        guard let spectralUnit = (ecsvUnits[spectralName] ?? TextSpectrumReader.unitInName(spectralName)).flatMap(SpectralUnit.parse)
        else { throw .noSpectralUnit }
        let valueName = header[valueIndex]
        let fluxUnit: FluxUnit
        var magnitudes: SourceFacts.Origin?
        if isMagnitude {
            let unitText = ecsvUnits[valueName] ?? TextSpectrumReader.unitInName(valueName)
            if [valueName, unitText ?? ""].contains(where: { $0.lowercased().contains("vega") }) { throw .vegaMagnitudes }
            // AB by its name or its unit; else only by the person's word.
            let unit = unitText.flatMap(PhysicalUnit.parse)
            if unit?.magnitude == .ab || abNames.contains(TextSpectrumReader.bareName(valueName)) {
                magnitudes = .read
            } else if said.magnitudes == .ab {
                magnitudes = .said
            } else {
                throw .magnitudeSystemUnknown
            }
            fluxUnit = .jansky
            assumptions.append("AB magnitudes converted to Jy (3631 Jy × 10^(−0.4 m))")
        } else if let unit = (ecsvUnits[valueName] ?? TextSpectrumReader.unitInName(valueName)).flatMap(FluxUnit.parse) {
            fluxUnit = unit
        } else {
            fluxUnit = .relative
            assumptions.append("the table names no flux unit: shown as relative")
        }

        var points: [Point] = []
        for row in rows where row.count == header.count {
            guard let spectral = Double(row[spectralIndex]), let value = Double(row[valueIndex]),
                  spectral.isFinite, value.isFinite, spectral > 0 else { continue }
            var error = errorIndex.flatMap { Double(row[$0]) }.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            var flux = value
            if isMagnitude {
                flux = 3631 * pow(10, -0.4 * value)
                // A "no value" magnitude (-999) is no flux, and neither is its σ.
                error = error.map { flux * 0.4 * log(10) * $0 }.flatMap { $0.isFinite ? $0 : nil }
                guard flux.isFinite else { continue }
            }
            let band = bandIndex.map { unquoted(row[$0]) }
            points.append(Point(band: band?.isEmpty == false ? band : nil, spectral: spectral, flux: flux, sigma: error))
        }
        guard points.count >= 2 else { throw .tooFewPoints(points.count) }
        let detail = "\(valueName) against \(spectralName)" + (errorIndex.map { ", σ from \(header[$0])" } ?? "")
            + (bandIndex.map { ", bands from \(header[$0])" } ?? "")
        return PhotometryTable(points: points, spectralUnit: spectralUnit, fluxUnit: fluxUnit,
                               detail: detail, assumptions: assumptions, magnitudes: magnitudes)
    }

    /// As it is sent to a run: ECSV with its units and `meta`.
    public func ecsv(meta: [(String, String)] = []) -> String {
        let axis = SpectrumTable.spectralName(spectralUnit.dimension)
        var out = "# %ECSV 1.0\n# ---\n# datatype:\n"
        out += SpectrumTable.column("band", unit: "", datatype: "string")
        out += SpectrumTable.column(axis, unit: spectralUnit.machine)
        out += SpectrumTable.column("flux", unit: fluxUnit.machine)
        out += SpectrumTable.column("uncertainty", unit: fluxUnit.machine)
        if !meta.isEmpty {
            out += "# meta:\n" + meta.map { "#   \($0.0): \(SpectrumTable.yaml($0.1))\n" }.joined()
        }
        out += "# schema: astropy-2.0\nband \(axis) flux uncertainty\n"
        for point in points {
            let band = (point.band ?? "").replacingOccurrences(of: "\"", with: "\"\"")
            out += "\"\(band)\" \(SpectrumTable.number(point.spectral)) \(SpectrumTable.number(point.flux)) "
                + "\(point.sigma.map(SpectrumTable.number) ?? "nan")\n"
        }
        return out
    }

    // MARK: - Reading

    private static func header(of text: String) -> [String]? {
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let fields = fieldsOf(line)
            return fields.contains(where: isColumnName) ? fields : nil
        }
        return nil
    }

    private static func isColumnName(_ field: String) -> Bool {
        columnNames.contains(TextSpectrumReader.bareName(field))
    }

    /// A band's name without the single quotes around it; one of its own stays (g').
    private static func unquoted(_ field: String) -> String {
        let text = field.trimmingCharacters(in: .whitespaces)
        guard text.count >= 2, text.hasPrefix("'"), text.hasSuffix("'") else { return text }
        return String(text.dropFirst().dropLast())
    }

    /// Fields, a quoted one kept whole ("2MASS J"), its doubled quotes one.
    static func fieldsOf(_ line: String) -> [String] {
        var outside = "", quoted = false
        for character in line {
            if character == "\"" { quoted.toggle() } else if !quoted { outside.append(character) }
        }
        let separator: Character? = outside.contains(",") ? "," : outside.contains("\t") ? "\t" : nil
        let characters = Array(line)
        var fields: [String] = []
        var current = ""
        var wasQuoted = false
        quoted = false
        var at = 0
        func end() {
            // Between separators an empty field is a field; between spaces only "" is.
            if separator != nil || wasQuoted || !current.isEmpty { fields.append(current.trimmingCharacters(in: .whitespaces)) }
            current = ""
            wasQuoted = false
        }
        while at < characters.count {
            let character = characters[at]
            if character == "\"" {
                if quoted, at + 1 < characters.count, characters[at + 1] == "\"" {
                    current.append(character)
                    at += 1
                } else {
                    quoted.toggle()
                    wasQuoted = true
                }
            } else if !quoted, separator.map({ character == $0 }) ?? character.isWhitespace {
                end()
            } else {
                current.append(character)
            }
            at += 1
        }
        end()
        return fields
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A spectrum written as text: CSV, whitespace columns, or astropy's ECSV.
///
/// - Columns are found by name (wavelength/wave/lambda/freq…, flux/intensity…,
///   error/err/sigma/uncertainty, or ivar); without names, the first three
///   are the axis, the flux and its error.
/// - Units come from ECSV's header (`# - {name: wave, unit: Angstrom}`), or
///   from the name itself (`wavelength [nm]`, `flux (Jy)`); else assumed and said.
/// - Lines starting with `#` are comments; a row that is not numbers ends nothing, it is skipped.
struct TextSpectrumReader {
    static let maxBytes = 64 * 1024 * 1024
    let name = "Text"

    static let spectralNames = ["wavelength", "wave", "lambda", "wavelen", "wl", "freq", "frequency", "wavenumber", "energy", "loglam",
                                "velocity"]
    static let fluxNames = ["flux", "intensity", "flam", "fnu", "f_lambda", "f_nu", "spec", "counts", "specific_intensity"]
    static let errorNames = ["error", "err", "flux_err", "flux_error", "sigma", "uncertainty", "unc", "e_flux", "ivar"]

    /// A text table as read: its rows of numbers, its columns' names when it
    /// has them, ECSV's units, and what it says of itself.
    struct Table {
        var rows: [[Double]]
        var names: [String]?
        var units: [String: String]
        /// What the file says of itself, as Verbinal writes it — ECSV's meta,
        /// CSV's comments: a velocity axis's reference, the observation (plan
        /// 65) — and as astropy writes a run's product's (plan 66 piece 0).
        var meta: [String: String]
        var isECSV: Bool

        var width: Int { rows.first?.count ?? 0 }
        func column(_ i: Int) -> [Double] { rows.map { $0[i] } }
        func index(of name: String) -> Int? { names?.firstIndex(of: name) }
    }

    /// The first spectrum of the file: the one a run made it for, or the only one.
    func read(text: String) -> SpectrumChoice? { readAll(text: text).first }

    /// The spectra of the file: each one a run's product holds, its analysis
    /// naming them, the one the run was for first; else the one its columns'
    /// names find.
    func readAll(text: String) -> [SpectrumChoice] {
        guard let table = Self.table(text) else { return [] }
        if let made = productSpectra(table), !made.isEmpty { return made }
        return found(table).map { [$0] } ?? []
    }

    static func table(_ text: String) -> Table? {
        var units: [String: String] = [:]
        var meta: [String: String] = [:]
        var header: [String]?
        var rows: [[Double]] = []
        let isECSV = text.hasPrefix("# %ECSV")
        var section: String?
        /// The column a block-style `datatype` entry is naming.
        var blockColumn: String?
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#") {
                var entry: String? = line
                if isECSV {
                    if let opened = Self.ecsvSection(line) { section = opened; continue }
                    if let (column, unit) = Self.ecsvUnit(line) { units[column] = unit }
                    if section == "datatype", let (key, value) = Self.metaEntry(Self.omapItem(line) ?? line) {
                        if key == "name" { blockColumn = value }
                        if key == "unit", let blockColumn, !value.isEmpty, value != "''" { units[blockColumn] = value }
                    }
                    // astropy's meta, an ordered map: `# - {run: 2026…}`, `# - sources: [a, b]`.
                    entry = section == "meta" ? Self.omapItem(line) ?? line : nil
                }
                if let entry, let (key, value) = Self.metaEntry(entry), meta[key] == nil { meta[key] = value }
                continue
            }
            let fields = Self.fields(line)
            let numbers = fields.map { Self.number($0.trimmingCharacters(in: .whitespaces)) }
            if numbers.allSatisfy({ $0 != nil }), numbers.count >= 2 {
                rows.append(numbers.map { $0! })
            } else if header == nil, rows.isEmpty {
                header = fields.map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            }
        }
        guard let width = rows.first?.count, width >= 2 else { return nil }
        rows = rows.filter { $0.count == width }
        return Table(rows: rows, names: header?.count == width ? header : nil, units: units, meta: meta, isECSV: isECSV)
    }

    /// A field as a number; a flag's True and False as 1 and 0 (Normalize
    /// continuum's `continuum_point`): a row of them is no header.
    static func number(_ field: String) -> Double? {
        switch field {
        case "True", "true": 1
        case "False", "false": 0
        default: Double(field)
        }
    }

    /// The one spectrum a table's columns' names find: the axis, the flux, its error.
    private func found(_ table: Table, run: Spectrum1D.RunProduct? = nil) -> SpectrumChoice? {
        let names = table.names
        func index(_ candidates: [String]) -> Int? {
            guard let names else { return nil }
            return names.indices.first { candidates.contains(Self.bareName(names[$0])) }
        }
        let axisIndex = index(Self.spectralNames) ?? 0
        let fluxIndex = index(Self.fluxNames) ?? (axisIndex == 0 ? 1 : 0)
        let errorIndex = index(Self.errorNames) ?? (names == nil && table.width >= 3 ? 2 : nil)
        guard axisIndex != fluxIndex,
              let spectrum = spectrum(table, axis: axisIndex, flux: fluxIndex, error: errorIndex, unit: nil, run: run)
        else { return nil }
        return SpectrumChoice(id: "text", name: table.isECSV ? "ECSV table" : "Text table", spectrum: spectrum)
    }

    /// The spectra a run's product holds, as its analysis names them; nil for
    /// a table no run made, or whose analysis names none.
    private func productSpectra(_ table: Table) -> [SpectrumChoice]? {
        guard let id = table.meta["analysis"], let names = table.names else { return nil }
        let descriptor = AnalysisCatalog.standard[id]
        let run = Spectrum1D.RunProduct(analysis: id, title: descriptor?.title ?? id, run: table.meta["run"] ?? "",
                                        sources: Self.list(table.meta["sources"]) ?? table.meta["source"].map { [$0] } ?? [])
        let axis = names.indices.first { Self.spectralNames.contains(Self.bareName(names[$0])) } ?? 0
        let declared = descriptor?.outputs.first { output in
            output.spectra.contains { spectrum in names.contains { Self.holds($0, spectrum) } }
        }?.spectra ?? []
        guard !declared.isEmpty else {
            // A product whose analysis names no spectrum: read as any table, the run said.
            return found(table, run: run).map { [$0] }
        }
        var choices: [SpectrumChoice] = []
        for wanted in declared {
            let columns = names.indices.filter { Self.holds(names[$0], wanted) }
                .sorted { Self.number(of: names[$0], wanted) < Self.number(of: names[$1], wanted) }
            for flux in columns {
                let error = wanted.uncertainty.flatMap(table.index(of:))
                guard let spectrum = spectrum(table, axis: axis, flux: flux, error: wanted.numbered ? nil : error,
                                              unit: wanted.unit, run: run) else { continue }
                let name = wanted.numbered ? "\(wanted.name) \(Self.number(of: names[flux], wanted))" : wanted.name
                choices.append(SpectrumChoice(id: names[flux], name: name, spectrum: spectrum))
            }
        }
        return choices
    }

    /// Whether `column` is `spectrum`'s flux: its name, or for numbered ones its start and a number.
    private static func holds(_ column: String, _ spectrum: AnalysisDescriptor.ProductSpectrum) -> Bool {
        guard spectrum.numbered else { return column == spectrum.column }
        return column.hasPrefix(spectrum.column) && Int(column.dropFirst(spectrum.column.count)) != nil
    }

    private static func number(of column: String, _ spectrum: AnalysisDescriptor.ProductSpectrum) -> Int {
        Int(column.dropFirst(spectrum.column.count)) ?? 0
    }

    /// One spectrum of `table`: the axis, the flux and its error by column;
    /// `unit` the flux's when its column has none.
    private func spectrum(_ table: Table, axis axisIndex: Int, flux fluxIndex: Int, error errorIndex: Int?,
                          unit: String?, run: Spectrum1D.RunProduct?) -> Spectrum1D? {
        let names = table.names, meta = table.meta
        var assumptions: [String] = []
        var unitGuess: String?
        var axis = table.column(axisIndex)
        let axisName = names?[axisIndex]
        if axisName.map(Self.bareName) == "loglam" { axis = axis.map { pow(10, $0) } }
        var spectralText = axisName.flatMap { table.units[$0] } ?? axisName.flatMap(Self.unitInName)
        if axisName.map(Self.bareName) == "loglam" { spectralText = "Angstrom" }
        let spectralUnit: SpectralUnit
        if axisName.map(Self.bareName) == "velocity" {
            // A velocity is placed only by its reference: without one, it is no axis here.
            guard let velocity = SpectrumTable.velocityUnit(meta) else { return nil }
            spectralUnit = velocity
            // The axis is in km/s; a column that says another speed is brought to it.
            if let declared = spectralText.flatMap(PhysicalUnit.parse) {
                guard declared.dimensions == .velocity else { return nil }
                let factor = declared.scale / 1000
                if factor != 1 { axis = axis.map { $0 * factor } }
            }
        } else if let named = spectralText.flatMap(SpectralUnit.parse) {
            spectralUnit = named
        } else if let guess = SpectralUnitGuess.guess(values: axis, instrument: nil) {
            spectralUnit = guess.unit
            assumptions.append(guess.reason)
            unitGuess = guess.reason
        } else {
            return nil
        }

        let fluxName = names?[fluxIndex]
        let unitText = fluxName.flatMap { table.units[$0] } ?? fluxName.flatMap(Self.unitInName)
        // No unit on the column: the product's own word for it ("normalized"), or the words
        // Verbinal wrote beside it, K or "normalized" (plan 65).
        let fluxText = unitText ?? unit ?? meta["flux_unit_text"]
        let fluxUnit = fluxText.flatMap(FluxUnit.parse)
            ?? fluxText.map { FluxUnit(kind: .relative, scale: 1, label: $0) } ?? .relative
        if let fluxText {
            if FluxUnit.parse(fluxText) == nil { assumptions.append("flux unit \(fluxText) is not one known here: shown as relative") }
        } else {
            assumptions.append("the file names no flux unit: shown as relative")
        }

        var sigma = errorIndex.map(table.column)
        if let errorIndex, let names, Self.bareName(names[errorIndex]) == "ivar" {
            sigma = sigma?.map { $0 > 0 ? 1 / $0.squareRoot() : .nan }
        }
        // Echelle orders, as `SpectrumTable` writes them: a segment each, not one sorted through the others.
        let flux = table.column(fluxIndex)
        let orders = names?.firstIndex { Self.bareName($0) == "segment" }.map(table.column)
        let segments = Self.rows(of: orders, count: axis.count).compactMap { rows in
            Spectrum1D.Segment.make(spectral: rows.map { axis[$0] }, flux: rows.map { flux[$0] },
                                    uncertainty: sigma.map { sigma in rows.map { sigma[$0] } },
                                    anyValue: spectralUnit.dimension == .velocity)
        }
        guard !segments.isEmpty else { return nil }
        let detail = names.map { n in
            "\(n[fluxIndex]) against \(n[axisIndex])" + (errorIndex.map { ", σ from \(n[$0])" } ?? "")
        } ?? "columns \(axisIndex + 1), \(fluxIndex + 1)" + (errorIndex.map { ", σ from column \($0 + 1)" } ?? "")
        return Spectrum1D(spectralUnit: spectralUnit, fluxUnit: fluxUnit, fluxUnitText: fluxText,
                          medium: (meta["wavelengths"] ?? meta["medium"]).flatMap(Spectrum1D.Medium.init(rawValue:)) ?? .unknown,
                          segments: segments, observation: Self.observation(meta),
                          provenance: .init(reader: table.isECSV ? "ECSV" : name, hdu: nil, detail: detail,
                                            assumptions: assumptions, taken: unitGuess.map { [.spectralUnit: $0] } ?? [:],
                                            run: run))
    }

    /// The rows of each order, in the order the orders come; all of them without any.
    private static func rows(of orders: [Double]?, count: Int) -> [[Int]] {
        guard let orders else { return [Array(0..<count)] }
        var place: [Double: Int] = [:]
        var groups: [[Int]] = []
        for (row, order) in orders.enumerated() {
            let key = order.isFinite ? order : -1
            if let group = place[key] {
                groups[group].append(row)
            } else {
                place[key] = groups.count
                groups.append([row])
            }
        }
        return groups
    }

    /// ECSV's header section a line opens — `# datatype:`, `# meta: !!omap`,
    /// `# schema: astropy-2.0` — by its name; nil for a line inside one.
    static func ecsvSection(_ line: String) -> String? {
        let entry = line.drop { $0 == "#" }
        guard let first = entry.first, first != " " || entry.dropFirst().first != " " else { return nil }
        let trimmed = entry.trimmingCharacters(in: .whitespaces)
        guard !trimmed.hasPrefix("-"), let colon = trimmed.firstIndex(of: ":") else { return nil }
        return String(trimmed[..<colon])
    }

    /// An item of astropy's ordered meta — `# - {run: 2026…}`, `# - sources: [a, b]` —
    /// as one `key: value`; nil for any other line.
    static func omapItem(_ line: String) -> String? {
        let entry = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
        guard entry.hasPrefix("- ") else { return nil }
        var item = entry.dropFirst(2).trimmingCharacters(in: .whitespaces)
        // One pair to an item: its value may hold colons — a time, an identity.
        if item.hasPrefix("{"), item.hasSuffix("}") { item = String(item.dropFirst().dropLast()) }
        return item
    }

    /// A YAML flow list's items: "[a.fits, 'b c.fits']" → ["a.fits", "b c.fits"]; nil for no list.
    static func list(_ text: String?) -> [String]? {
        guard let text, text.hasPrefix("["), text.hasSuffix("]") else { return nil }
        return text.dropFirst().dropLast().split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
        }.filter { !$0.isEmpty }
    }

    /// `#   object: Betelgeuse` → ("object", "Betelgeuse"): a comment that is
    /// one `key: value`, as Verbinal writes ECSV's meta and CSV's comments,
    /// a double-quoted value's YAML escapes undone. Nil for any other comment.
    static func metaEntry(_ line: String) -> (String, String)? {
        let entry = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
        guard let colon = entry.firstIndex(of: ":"), colon > entry.startIndex,
              entry[..<colon].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { return nil }
        var value = entry[entry.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return nil }
        if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
            var unescaped = "", escaping = false
            for character in value.dropFirst().dropLast() {
                if escaping {
                    switch character {
                    case "n": unescaped.append("\n")
                    case "r": unescaped.append("\r")
                    case "t": unescaped.append("\t")
                    default: unescaped.append(character)
                    }
                    escaping = false
                } else if character == "\\" {
                    escaping = true
                } else {
                    unescaped.append(character)
                }
            }
            value = unescaped
        } else if value.count >= 2, value.hasPrefix("'"), value.hasSuffix("'") {
            value = String(value.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        return (String(entry[..<colon]), value)
    }

    /// The observation the meta says, by the keys Verbinal writes: an export's
    /// (object, telescope, instrument, date_obs, resolving_power, program),
    /// the frame its axis is already in (`frame`, `frame_velocity` in m/s),
    /// and the rest of the description a run's product carries (`described`).
    static func observation(_ meta: [String: String]) -> Spectrum1D.Observation {
        var o = Spectrum1D.Observation()
        // "nan" and "inf" read as Doubles, and are no value here.
        func number(_ key: String) -> Double? { meta[key].flatMap(Double.init).flatMap { $0.isFinite ? $0 : nil } }
        func positive(_ key: String) -> Double? { number(key).flatMap { $0 > 0 ? $0 : nil } }
        o.object = meta["object"]
        o.telescope = meta["telescope"]
        o.instrument = meta["instrument"]
        o.dateObs = meta["date_obs"]
        o.program = meta["program"]
        o.resolvingPower = positive("resolving_power")
        // A source's description as a run's input and its product carry it (plan 66 piece 0).
        o.rightAscension = number("ra")
        o.declination = number("dec")
        // When and from where (plan 68 T6): what puts a product of a spectrum not yet in a frame in one.
        o.mjd = number("mjd")
        o.exposure = number("exposure")
        o.siteLatitude = number("latitude")
        o.siteLongitude = number("longitude")
        o.siteElevation = number("elevation")
        o.temperatureScale = meta["temperature_scale"]
        o.restFrequency = positive("rest_frequency")
        o.restWavelength = positive("rest_wavelength")
        o.velocityConvention = meta["velocity_convention"].flatMap(VelocityConvention.init(rawValue:))
        o.sourceFrame = meta["source_frame"]
        o.line = meta["line"]
        if let frame = meta["frame"], !frame.isEmpty {
            o.frameCorrection = .init(frame: frame, velocity: number("frame_velocity"))
        }
        return o
    }

    /// Fields split by commas when there are any, else by tabs, else by whitespace.
    static func fields(_ line: String) -> [String] {
        if line.contains(",") { return line.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
        if line.contains("\t") { return line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init) }
        guard line.contains(where: { "[(\"".contains($0) }) else { return line.split(whereSeparator: \.isWhitespace).map(String.init) }
        var fields: [String] = []
        var current = "", depth = 0, quoted = false
        func end() {
            // "flux [erg / s]": a unit written apart belongs to the name before it.
            if current.hasPrefix("[") || current.hasPrefix("("), let name = fields.popLast() {
                fields.append(name + " " + current)
            } else if !current.isEmpty {
                fields.append(current)
            }
            current = ""
        }
        for character in line {
            if character == "\"" {
                quoted.toggle()
            } else if !quoted {
                if character == "[" || character == "(" { depth += 1 }
                if character == "]" || character == ")" { depth = max(0, depth - 1) }
            }
            if character.isWhitespace, !quoted, depth == 0 { end() } else { current.append(character) }
        }
        end()
        return fields
    }

    /// "Wavelength [nm]" → "wavelength"; "flux(Jy)" → "flux".
    static func bareName(_ name: String) -> String {
        let stop = name.firstIndex { $0 == "[" || $0 == "(" } ?? name.endIndex
        return name[..<stop].trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// "Wavelength [nm]" → "nm"; "flux (erg/s/cm2/A)" → "erg/s/cm2/A".
    static func unitInName(_ name: String) -> String? {
        for (open, close) in [("[", "]"), ("(", ")")] {
            if let start = name.firstIndex(of: Character(open)), let end = name.lastIndex(of: Character(close)), start < end {
                let inside = name[name.index(after: start)..<end].trimmingCharacters(in: .whitespaces)
                if !inside.isEmpty { return inside }
            }
        }
        return nil
    }

    /// `# - {name: wave, unit: Angstrom, datatype: float64}` → ("wave", "Angstrom").
    static func ecsvUnit(_ line: String) -> (String, String)? {
        guard line.contains("name:"), line.contains("unit:") else { return nil }
        func value(_ key: String) -> String? {
            guard let range = line.range(of: key + ":") else { return nil }
            let rest = line[range.upperBound...]
            let end = rest.firstIndex { $0 == "," || $0 == "}" } ?? rest.endIndex
            return rest[..<end].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
        }
        // `unit: ''` is no unit: it must not stand in for the one the product or the meta says.
        guard let name = value("name"), let unit = value("unit"), !name.isEmpty, !unit.isEmpty else { return nil }
        return (name, unit)
    }
}

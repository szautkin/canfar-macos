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

    static let spectralNames = ["wavelength", "wave", "lambda", "wavelen", "wl", "freq", "frequency", "wavenumber", "energy", "loglam"]
    static let fluxNames = ["flux", "intensity", "flam", "fnu", "f_lambda", "f_nu", "spec", "counts", "specific_intensity"]
    static let errorNames = ["error", "err", "flux_err", "flux_error", "sigma", "uncertainty", "unc", "e_flux", "ivar"]

    func read(text: String) -> SpectrumChoice? {
        var ecsvUnits: [String: String] = [:]
        var header: [String]?
        var rows: [[Double]] = []
        let isECSV = text.hasPrefix("# %ECSV")
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#") {
                if isECSV, let (column, unit) = Self.ecsvUnit(line) { ecsvUnits[column] = unit }
                continue
            }
            let fields = Self.fields(line)
            let numbers = fields.map { Double($0.trimmingCharacters(in: .whitespaces)) }
            if numbers.allSatisfy({ $0 != nil }), numbers.count >= 2 {
                rows.append(numbers.map { $0! })
            } else if header == nil, rows.isEmpty {
                header = fields.map { $0.trimmingCharacters(in: .whitespaces) }
            }
        }
        guard let width = rows.first?.count, width >= 2 else { return nil }
        rows = rows.filter { $0.count == width }
        let names = header?.count == width ? header! : nil

        func index(_ candidates: [String]) -> Int? {
            guard let names else { return nil }
            return names.indices.first { candidates.contains(Self.bareName(names[$0])) }
        }
        let axisIndex = index(Self.spectralNames) ?? 0
        let fluxIndex = index(Self.fluxNames) ?? (axisIndex == 0 ? 1 : 0)
        let errorIndex = index(Self.errorNames) ?? (names == nil && width >= 3 ? 2 : nil)
        guard axisIndex != fluxIndex else { return nil }
        let column = { (i: Int) in rows.map { $0[i] } }

        var assumptions: [String] = []
        var unitGuess: String?
        var axis = column(axisIndex)
        let axisName = names?[axisIndex]
        if axisName.map(Self.bareName) == "loglam" { axis = axis.map { pow(10, $0) } }
        var spectralText = axisName.flatMap { ecsvUnits[$0] } ?? axisName.flatMap(Self.unitInName)
        if axisName.map(Self.bareName) == "loglam" { spectralText = "Angstrom" }
        let spectralUnit: SpectralUnit
        if let named = spectralText.flatMap(SpectralUnit.parse) {
            spectralUnit = named
        } else if let guess = SpectralUnitGuess.guess(values: axis, instrument: nil) {
            spectralUnit = guess.unit
            assumptions.append(guess.reason)
            unitGuess = guess.reason
        } else {
            return nil
        }

        let fluxName = names?[fluxIndex]
        let fluxText = fluxName.flatMap { ecsvUnits[$0] } ?? fluxName.flatMap(Self.unitInName)
        let fluxUnit = fluxText.flatMap(FluxUnit.parse) ?? .relative
        if fluxText == nil { assumptions.append("the file names no flux unit: shown as relative") }

        var sigma = errorIndex.map(column)
        if let errorIndex, let names, Self.bareName(names[errorIndex]) == "ivar" {
            sigma = sigma?.map { $0 > 0 ? 1 / $0.squareRoot() : .nan }
        }
        guard let segment = Spectrum1D.Segment.make(spectral: axis, flux: column(fluxIndex), uncertainty: sigma) else { return nil }
        let detail = names.map { n in
            "\(n[fluxIndex]) against \(n[axisIndex])" + (errorIndex.map { ", σ from \(n[$0])" } ?? "")
        } ?? "columns \(axisIndex + 1), \(fluxIndex + 1)" + (errorIndex.map { ", σ from column \($0 + 1)" } ?? "")
        guard let spectrum = Spectrum1D(spectralUnit: spectralUnit, fluxUnit: fluxUnit, fluxUnitText: fluxText,
                                        segments: [segment],
                                        provenance: .init(reader: isECSV ? "ECSV" : name, hdu: nil, detail: detail,
                                                          assumptions: assumptions, taken: unitGuess.map { [.spectralUnit: $0] } ?? [:]))
        else { return nil }
        return SpectrumChoice(id: "text", name: isECSV ? "ECSV table" : "Text table", spectrum: spectrum)
    }

    /// Fields split by commas when there are any, else by whitespace.
    static func fields(_ line: String) -> [String] {
        if line.contains(",") { return line.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }
        if line.contains("\t") { return line.split(separator: "\t").map(String.init) }
        return line.split(whereSeparator: \.isWhitespace).map(String.init)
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
        guard let name = value("name"), let unit = value("unit") else { return nil }
        return (name, unit)
    }
}

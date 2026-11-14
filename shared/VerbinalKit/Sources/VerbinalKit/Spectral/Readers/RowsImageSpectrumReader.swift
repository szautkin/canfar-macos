// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A spectrum written as an image whose rows are its columns, named by
/// `COLn` cards — CFHT ESPaDOnS products reduced by Upena (Libre-ESpRIT):
///
///     COL1 = 'Wavelength' / Normalized          COL4 = 'Wavelength' / UnNormalized
///     COL2 = 'Intensity'  / Normalized          COL5 = 'Intensity'  / UnNormalized …
///     COL3 = 'ErrorBar'   / Normalized
///
/// Each run that starts with a Wavelength row is a choice, named by its
/// card's comment. The echelle orders are concatenated, overlapping where
/// the wavelength steps back; each ascending run is a segment. Rows other
/// than intensity and error (Stokes V, the nulls) travel along as extras.
struct RowsImageSpectrumReader: SpectrumReading {
    let name = "Image of rows"

    /// Each row's name card, `COLn`; nil unless every row has one.
    private static func rowNames(_ header: FITSHeader) -> [FITSCard]? {
        let names = (1...max(header.naxis2, 1)).compactMap { index in header.orderedCards.first { $0.keyword == "COL\(index)" } }
        return names.count == header.naxis2 ? names : nil
    }

    func recognises(_ hdu: FITSHDUnit) -> Bool {
        let header = hdu.header
        guard !hdu.isTable, !hdu.isCompressed, header.naxis == 2, header.naxis2 >= 2, header.naxis1 > 1,
              let names = Self.rowNames(header) else { return false }
        return names.contains { Self.isWavelength($0.value) }
    }

    func read(_ hdu: FITSHDUnit, in file: FITSFile, data: Data) -> [SpectrumChoice]? {
        let header = hdu.header
        let rows = header.naxis2, width = header.naxis1
        guard recognises(hdu), let names = Self.rowNames(header),
              hdu.dataOffset + hdu.dataLength <= data.count,
              let values = try? FITSParser.decodeDoubles(data[hdu.dataOffset..<(hdu.dataOffset + hdu.dataLength)],
                                                        bitpix: header.bitpix, count: rows * width,
                                                        blank: header.contains("BLANK") ? Int64(header.int("BLANK")) : nil,
                                                        bscale: header.bscale, bzero: header.bzero)
        else { return nil }
        let row = { (r: Int) in Array(values[(r * width)..<((r + 1) * width)]) }
        let primary = file.hdus.first.map { [$0.header] } ?? []
        let headers = hdu.id == 0 ? [header] : primary + [header]
        var observation = SpectrumHeader.observation(headers)
        observation.frameCorrection = SpectrumHeader.frameCorrection(headers.flatMap(\.comments))
        let medium = SpectrumHeader.medium(headers)

        var choices: [SpectrumChoice] = []
        for group in Self.groups(names.map { ($0.value.trimmingCharacters(in: .whitespaces), $0.comment) }) {
            let wave = row(group.wavelength)
            guard let guess = SpectralUnitGuess.guess(values: wave, instrument: observation.instrument, telescope: observation.telescope) else { continue }
            let flux = group.flux.map(row) ?? Array(repeating: .nan, count: width)
            let sigma = group.error.map(row)
            let extra = Dictionary(uniqueKeysWithValues: group.extra.map { ($0.name, row($0.row)) })
            let segments = Self.ascendingRuns(wave).compactMap { run in
                Spectrum1D.Segment.make(spectral: Array(wave[run]), flux: Array(flux[run]), uncertainty: sigma.map { Array($0[run]) },
                                        extra: extra.mapValues { Array($0[run]) })
            }
            let normalized = group.name.lowercased().hasPrefix("normali")
            let fluxUnit = FluxUnit(kind: .relative, scale: 1, label: normalized ? "normalized" : "relative")
            let detail = "rows \(group.rows.map { String($0 + 1) }.joined(separator: ", ")) (\(group.name))"
            let mediumTaken = SpectrumHeader.measuredMedium(headers).flatMap { $0.medium == medium ? $0.reason : nil }
            guard let spectrum = Spectrum1D(spectralUnit: guess.unit, fluxUnit: fluxUnit, medium: medium, segments: segments,
                                            observation: observation,
                                            provenance: .init(reader: name, hdu: hdu.id, detail: detail,
                                                              assumptions: [guess.reason] + [mediumTaken].compactMap { $0 },
                                                              taken: [.spectralUnit: guess.reason].merging(
                                                                  mediumTaken.map { [.medium: $0] } ?? [:]) { first, _ in first }))
            else { continue }
            choices.append(SpectrumChoice(id: "hdu\(hdu.id)/\(choices.count)", name: group.name, spectrum: spectrum))
        }
        return choices.isEmpty ? nil : choices
    }

    struct Group {
        var name: String
        var wavelength: Int
        var flux: Int?
        var error: Int?
        var extra: [(name: String, row: Int)] = []
        var rows: [Int] { [wavelength] + [flux, error].compactMap { $0 } + extra.map(\.row) }
    }

    /// Rows grouped: each Wavelength row starts a group named by its comment.
    static func groups(_ cols: [(name: String, comment: String)]) -> [Group] {
        var groups: [Group] = []
        for (index, col) in cols.enumerated() {
            let lower = col.name.lowercased()
            if isWavelength(col.name) {
                let name = col.comment.isEmpty ? "Spectrum \(groups.count + 1)" : col.comment
                groups.append(Group(name: name, wavelength: index))
                continue
            }
            guard !groups.isEmpty else { continue }
            if groups[groups.count - 1].flux == nil, ["intensity", "flux", "spec", "counts"].contains(where: lower.hasPrefix) {
                groups[groups.count - 1].flux = index
            } else if groups[groups.count - 1].error == nil, ["errorbar", "error", "err", "sigma"].contains(where: lower.hasPrefix) {
                groups[groups.count - 1].error = index
            } else {
                groups[groups.count - 1].extra.append((col.name, index))
            }
        }
        return groups
    }

    static func isWavelength(_ name: String) -> Bool {
        let lower = name.trimmingCharacters(in: .whitespaces).lowercased()
        return lower.hasPrefix("wavelength") || lower == "wave" || lower == "lambda"
    }

    /// Index ranges over which the values rise: a new one where they step back.
    static func ascendingRuns(_ values: [Double]) -> [Range<Int>] {
        guard !values.isEmpty else { return [] }
        var runs: [Range<Int>] = [], start = 0
        for i in 1..<values.count where values[i] < values[i - 1] {
            runs.append(start..<i)
            start = i
        }
        runs.append(start..<values.count)
        return runs
    }
}

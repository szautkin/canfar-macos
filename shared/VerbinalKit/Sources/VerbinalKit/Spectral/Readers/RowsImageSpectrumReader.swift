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
        let rows = header.naxis2
        guard rows > 0, rows <= header.orderedCards.count else { return nil }
        var cards: [String: FITSCard] = [:]
        for card in header.orderedCards where card.keyword.hasPrefix("COL") { cards[card.keyword] = card }
        let names = (1...rows).compactMap { cards["COL\($0)"] }
        return names.count == rows ? names : nil
    }

    func recognises(_ hdu: FITSHDUnit) -> Bool {
        let header = hdu.header
        guard !hdu.isTable, !hdu.isCompressed, header.naxis == 2, header.naxis2 >= 2, header.naxis1 > 1,
              let names = Self.rowNames(header) else { return false }
        return names.contains { Self.isWavelength($0.text) }
    }

    func read(_ hdu: FITSHDUnit, in file: FITSFile, data: Data) -> [SpectrumChoice]? {
        let header = hdu.header
        let rows = header.naxis2, width = header.naxis1
        guard recognises(hdu), let names = Self.rowNames(header),
              let count = FITSHDUnit.pixelCount([width, rows]),
              let values = hdu.imageValues(count: count, in: data)
        else { return nil }
        let row = { (r: Int) in Array(values[(r * width)..<((r + 1) * width)]) }
        let headers = SpectrumHeader.headers(of: hdu, in: file)
        var observation = SpectrumHeader.observation(headers)
        // Libre-ESpRIT says its correction in comments; SPECSYS otherwise.
        observation.frameCorrection = SpectrumHeader.frameCorrection(headers.flatMap(\.comments)) ?? observation.frameCorrection
        let medium = SpectrumHeader.medium(headers)

        var choices: [SpectrumChoice] = []
        for group in Self.groups(names.map { ($0.text, $0.comment) }) {
            let wave = row(group.wavelength)
            guard let guess = SpectralUnitGuess.guess(values: wave, instrument: observation.instrument, telescope: observation.telescope) else { continue }
            // Without its flux a wavelength row is no spectrum.
            guard let flux = group.flux.map(row) else { continue }
            let sigma = group.error.map(row)
            // Two rows of one name are both kept.
            var extra: [String: [Double]] = [:]
            for (name, index) in group.extra {
                var key = name, copy = 2
                while extra[key] != nil {
                    key = "\(name) \(copy)"
                    copy += 1
                }
                extra[key] = row(index)
            }
            let segments = Self.ascendingRuns(wave).compactMap { run in
                Spectrum1D.Segment.make(spectral: Array(wave[run]), flux: Array(flux[run]), uncertainty: sigma.map { Array($0[run]) },
                                        extra: extra.mapValues { Array($0[run]) })
            }
            let normalized = group.name.lowercased().hasPrefix("normali")
            let fluxUnit = FluxUnit(kind: .relative, scale: 1, label: normalized ? "normalized" : "relative")
            let detail = "rows \(group.rows.map { String($0 + 1) }.joined(separator: ", ")) (\(group.name))"
            let mediumTaken = SpectrumHeader.mediumTaken(headers)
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
        // Against the last number: a gap of NaNs must not hide a step back.
        var last = -Double.infinity
        for (i, value) in values.enumerated() where value.isFinite {
            if value < last {
                runs.append(start..<i)
                start = i
            }
            last = value
        }
        runs.append(start..<values.count)
        return runs
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A spectrum in a binary table — HST `_x1d` (a row per echelle order),
/// JWST `x1d` (a point per row), SDSS `COADD` (`loglam`, `ivar`). Which
/// columns are which is `FITSSpectrum`'s, the FITS viewer's own reading;
/// this adds what Spec Viewer needs: units read by their dimensions, the
/// primary header's BUNIT for a column with none, air or vacuum, the
/// observation, and the assumptions.
struct TableSpectrumReader: SpectrumReading {
    let name = "FITS table"

    func recognises(_ hdu: FITSHDUnit) -> Bool {
        guard hdu.isTable, let table = FITSBinaryTable(header: hdu.header) else { return false }
        return FITSSpectrum.columns(of: table) != nil
    }

    func read(_ hdu: FITSHDUnit, in file: FITSFile, data: Data) -> [SpectrumChoice]? {
        guard recognises(hdu), let table = FITSBinaryTable(header: hdu.header) else { return nil }
        let end = min(data.count, hdu.dataOffset + table.rows * table.rowBytes)
        guard hdu.dataOffset < end,
              let found = FITSSpectrum.read(table, rows: data.subdata(in: hdu.dataOffset..<end)) else { return nil }
        let primary = file.hdus.first.map(\.header)
        let headers = [primary, hdu.header].compactMap { $0 }
        let observation = SpectrumHeader.observation(headers)
        var assumptions: [String] = []
        var unitGuess: String?

        let waves = found.segments.flatMap(\.wavelength)
        let spectralUnit: SpectralUnit
        if let named = found.wavelengthUnit.flatMap(SpectralUnit.parse) {
            spectralUnit = named
        } else if let guess = SpectralUnitGuess.guess(values: waves, instrument: observation.instrument, telescope: observation.telescope) {
            spectralUnit = guess.unit
            assumptions.append(guess.reason)
            unitGuess = guess.reason
        } else {
            return nil
        }

        let fluxText = found.fluxUnit ?? primary?.text("BUNIT")
        let fluxUnit: FluxUnit
        if let text = fluxText, let parsed = FluxUnit.parse(text) {
            fluxUnit = parsed
            if found.fluxUnit == nil { assumptions.append("flux in \(text) — the primary header's BUNIT") }
        } else {
            fluxUnit = .relative
            assumptions.append(fluxText.map { "flux unit \($0) is not one known here: shown as relative" }
                               ?? "the file names no flux unit: shown as relative")
        }

        let segments = found.segments.compactMap {
            Spectrum1D.Segment.make(spectral: $0.wavelength, flux: $0.flux, uncertainty: $0.error)
        }
        let sigma = found.errorColumn.map { ", σ from \($0)" } ?? ""
        let detail = "\(found.fluxColumn) against \(found.wavelengthColumn)\(sigma)"
        guard let spectrum = Spectrum1D(spectralUnit: spectralUnit, fluxUnit: fluxUnit, fluxUnitText: fluxText,
                                        medium: SpectrumHeader.medium(headers, columnName: found.wavelengthColumn),
                                        segments: segments, observation: observation,
                                        provenance: .init(reader: name, hdu: hdu.id, detail: detail, assumptions: assumptions,
                                                          taken: unitGuess.map { [.spectralUnit: $0] } ?? [:]))
        else { return nil }
        let title = hdu.header.text("EXTNAME") ?? "HDU \(hdu.id)"
        return [SpectrumChoice(id: "hdu\(hdu.id)", name: title, spectrum: spectrum)]
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A spectrum written as a one-dimensional image whose axis is given by
/// its WCS: CRVAL1 + (p − CRPIX1)·CDELT1 (or CD1_1), in log₁₀ when
/// `DC-FLAG = 1` (IRAF), or `WAVE-LOG` (FITS Paper III). An image of one
/// row is one too. The unit is CUNIT1, else IRAF's `WAT1_001 units=`,
/// else assumed and said.
struct WCSImageSpectrumReader: SpectrumReading {
    let name = "1D image WCS"

    /// CTYPE1s that are a spectral axis; IRAF writes LINEAR, or nothing.
    static let spectralTypes = ["WAVE", "AWAV", "FREQ", "WAVN", "LINEAR", "LAMBDA"]

    static func isSpectral(ctype: String) -> Bool {
        ctype.isEmpty || spectralTypes.contains { ctype.hasPrefix($0) }
    }

    /// The axis's length: an image of one row, or of one dimension.
    private static func length(_ h: FITSHeader) -> Int {
        h.naxis == 1 || h.int("NAXIS2", fallback: 1) == 1 ? h.naxis1 : 0
    }

    /// The algorithm of a CTYPE1 (FITS Paper III), "" for a linear axis: the
    /// letters after its fourth and a dash ("WAVE-LOG" is LOG); nil for one
    /// this reader does not read.
    static func algorithm(_ ctype: String) -> String? {
        let parts = ctype.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: true)
        let code = parts.count > 1 ? parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "- ")) : ""
        return ["", "LOG"].contains(code) ? code : nil
    }

    func refusal(_ hdu: FITSHDUnit) -> SpectrumRefusal? {
        let ctype = (hdu.header.text("CTYPE1") ?? "").uppercased()
        guard recognises(hdu), Self.algorithm(ctype) == nil else { return nil }
        let code = ctype.split(separator: "-", maxSplits: 1).last.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "- ")) } ?? ""
        return .axisAlgorithm(ctype: ctype, code: code)
    }

    func recognises(_ hdu: FITSHDUnit) -> Bool {
        let h = hdu.header
        guard !hdu.isTable, !hdu.isCompressed, h.naxis >= 1, h.naxis <= 2 else { return false }
        return Self.length(h) > 1 && h.contains("CRVAL1") && (h.contains("CDELT1") || h.contains("CD1_1"))
            && Self.isSpectral(ctype: (h.text("CTYPE1") ?? "").uppercased()) && !h.contains("COL1")
    }

    func read(_ hdu: FITSHDUnit, in file: FITSFile, data: Data) -> [SpectrumChoice]? {
        let h = hdu.header
        let length = Self.length(h)
        let ctype = (h.text("CTYPE1") ?? "").uppercased()
        let base = String(ctype.prefix(4)).trimmingCharacters(in: .init(charactersIn: "-"))
        guard recognises(hdu), let flux = hdu.imageValues(count: length, in: data) else { return nil }

        let crval = h.double("CRVAL1"), crpix = h.double("CRPIX1", fallback: 1)
        // A CD matrix, where there is one, stands for CDELT (FITS Paper I).
        let cdelt = h.contains("CD1_1") ? h.double("CD1_1") : h.double("CDELT1")
        guard crval.isFinite, crpix.isFinite, cdelt.isFinite, cdelt != 0 else { return nil }
        let logarithmic = h.int("DC-FLAG") == 1
        guard let algorithm = Self.algorithm(ctype) else { return nil }
        let waveLog = algorithm == "LOG"
        // A log axis is of positive values.
        guard !waveLog || crval > 0 else { return nil }
        let axis: [Double] = (0..<length).map { i in
            let offset = Double(i + 1) - crpix
            if waveLog { return crval * exp(cdelt * offset / crval) }
            let value = crval + offset * cdelt
            return logarithmic ? pow(10, value) : value
        }

        let headers = SpectrumHeader.headers(of: hdu, in: file)
        let observation = SpectrumHeader.observation(headers)
        var assumptions: [String] = []
        var unitGuess: String?
        let named = h.text("CUNIT1").flatMap(SpectralUnit.parse) ?? Self.irafUnit(h).flatMap(SpectralUnit.parse)
        let spectralUnit: SpectralUnit
        if let named {
            spectralUnit = named
        } else if base == "FREQ" {
            spectralUnit = .hertz
        } else if base == "WAVN" {
            spectralUnit = .perMetre
        } else if let guess = SpectralUnitGuess.guess(values: axis, instrument: observation.instrument, telescope: observation.telescope) {
            spectralUnit = guess.unit
            assumptions.append(guess.reason)
            unitGuess = guess.reason
        } else {
            return nil
        }

        let fluxText = h.text("BUNIT")
        let fluxUnit = fluxText.flatMap(FluxUnit.parse) ?? .relative
        if let fluxText {
            if FluxUnit.parse(fluxText) == nil { assumptions.append("flux unit \(fluxText) is not one known here: shown as relative") }
        } else {
            assumptions.append("the file names no flux unit: shown as relative")
        }
        let mediumTaken = SpectrumHeader.mediumTaken(headers, ctype: ctype)
        if let mediumTaken { assumptions.append(mediumTaken) }
        var taken: [SourceFacts.Name: String] = [:]
        taken[.spectralUnit] = unitGuess
        taken[.medium] = mediumTaken
        guard let segment = Spectrum1D.Segment.make(spectral: axis, flux: flux),
              let spectrum = Spectrum1D(spectralUnit: spectralUnit, fluxUnit: fluxUnit, fluxUnitText: fluxText,
                                        medium: SpectrumHeader.medium(headers, ctype: ctype), segments: [segment],
                                        observation: observation,
                                        provenance: .init(reader: name, hdu: hdu.id,
                                                          detail: "\(length) pixels, \(logarithmic || waveLog ? "log-" : "")linear axis",
                                                          assumptions: assumptions, taken: taken))
        else { return nil }
        return [SpectrumChoice(id: "hdu\(hdu.id)", name: h.text("EXTNAME") ?? "HDU \(hdu.id)", spectrum: spectrum)]
    }

    /// IRAF's `WAT1_001 = 'wtype=linear label=Wavelength units=angstroms'`,
    /// which runs on in WAT1_002 and after when it is long.
    static func irafUnit(_ h: FITSHeader) -> String? {
        let wat = (1...9).compactMap { part in h.orderedCards.last { $0.keyword == "WAT1_00\(part)" }?.value }.joined()
        guard let range = wat.range(of: #"units=[^\s'"]+"#, options: .regularExpression) else { return nil }
        return String(wat[range].dropFirst("units=".count))
    }
}

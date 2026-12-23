// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A spectrum written as separate images of one size, a row an order —
/// its flux `Flux<fibre>`, its wavelengths `Wave<fibre>`, its blaze
/// `Blaze<fibre>` — CFHT SPIRou's `e` files, reduced by APERO (plan 61 T4:
/// one opened as an image of `FluxAB`). Each fibre is two choices: divided
/// by its blaze, the blaze scaled to its median over the image so the
/// orders keep their levels — the flat view, first — and as extracted. AB,
/// the science fibre, comes first, as the file has it.
///
/// The wavelength images carry their calibration's header ("Engineering",
/// an ALIGN exposure): what the observation is comes from the primary and
/// the flux image. An `e` file is as observed: its BERV is not applied, and
/// is said with the frame taken.
struct SeparateImagesSpectrumReader: SpectrumReading {
    let name = "Separate images"

    /// The fibre a flux image is of — "AB" of `FluxAB` — or nil.
    static func fibre(of hdu: FITSHDUnit) -> String? {
        guard !hdu.isTable, !hdu.isCompressed, hdu.header.naxis == 2, hdu.header.naxis1 > 1,
              hdu.header.naxis2 > 0, let name = hdu.header.text("EXTNAME"), name.lowercased().hasPrefix("flux"), name.count > 4 else { return nil }
        return String(name.dropFirst(4))
    }

    /// The image `kind` + `fibre` ("Wave" + "AB"), of the flux image's size.
    static func image(_ kind: String, fibre: String, sizeOf flux: FITSHDUnit, among hdus: [FITSHDUnit]) -> FITSHDUnit? {
        hdus.first { hdu in
            !hdu.isTable && !hdu.isCompressed && hdu.header.naxis == 2
                && (hdu.header.text("EXTNAME") ?? "").caseInsensitiveCompare(kind + fibre) == .orderedSame
                && hdu.header.naxis1 == flux.header.naxis1 && hdu.header.naxis2 == flux.header.naxis2
        }
    }

    func recognises(_ hdu: FITSHDUnit) -> Bool { Self.fibre(of: hdu) != nil }

    /// An image called FLUX_ERR or FLUX_MAP with no wavelengths beside it is just an image.
    func recognises(_ hdu: FITSHDUnit, among hdus: [FITSHDUnit]) -> Bool {
        guard let fibre = Self.fibre(of: hdu) else { return false }
        return Self.image("Wave", fibre: fibre, sizeOf: hdu, among: hdus) != nil
    }

    func read(_ hdu: FITSHDUnit, in file: FITSFile, data: Data) -> [SpectrumChoice]? {
        guard let fibre = Self.fibre(of: hdu),
              let waveHDU = Self.image("Wave", fibre: fibre, sizeOf: hdu, among: file.hdus),
              let flux = Self.values(of: hdu, in: data), let wave = Self.values(of: waveHDU, in: data) else { return nil }
        let blaze = Self.image("Blaze", fibre: fibre, sizeOf: hdu, among: file.hdus).flatMap { Self.values(of: $0, in: data) }
        let width = hdu.header.naxis1, rows = hdu.header.naxis2
        let headers = SpectrumHeader.headers(of: hdu, in: file)
        let observation = SpectrumHeader.observation(headers)
        guard let unit = SpectralUnitGuess.guess(values: wave, instrument: observation.instrument, telescope: observation.telescope)
        else { return nil }
        let medium = SpectrumHeader.medium(headers)
        let mediumTaken = SpectrumHeader.mediumTaken(headers)
        let berv = headers.lazy.compactMap { $0.text("BERV").flatMap(SpectrumHeader.number) }.first
        // A header that says its frame (SPECSYS) is read; only one that says none is taken.
        let frameTaken = (observation.frameCorrection == nil ? berv : nil).map { "as observed — its BERV, \(String(format: "%.3f", $0)) km/s, is not applied" }
        let waveName = waveHDU.header.text("EXTNAME") ?? "Wave\(fibre)"
        let fluxName = hdu.header.text("EXTNAME") ?? "Flux\(fibre)"

        func spectrum(_ values: [Double], detail: String) -> Spectrum1D? {
            let segments = (0..<rows).compactMap { row -> Spectrum1D.Segment? in
                let cells = (row * width)..<((row + 1) * width)
                return Spectrum1D.Segment.make(spectral: Array(wave[cells]), flux: Array(values[cells]))
            }
            var taken: [SourceFacts.Name: String] = [.spectralUnit: unit.reason]
            if let mediumTaken { taken[.medium] = mediumTaken }
            if let frameTaken { taken[.frame] = frameTaken }
            return Spectrum1D(spectralUnit: unit.unit, fluxUnit: .relative, medium: medium, segments: segments, observation: observation,
                              provenance: .init(reader: name, hdu: hdu.id, detail: detail,
                                                assumptions: [unit.reason] + [mediumTaken, frameTaken].compactMap { $0 }, taken: taken))
        }

        var choices: [SpectrumChoice] = []
        if let blaze, let scale = Self.median(blaze.filter { $0.isFinite && $0 > 0 }),
           let divided = spectrum(zip(flux, blaze).map { f, b in b.isFinite && b > 0 ? f / (b / scale) : .nan },
                                  detail: "\(fluxName) ÷ Blaze\(fibre) (scaled to its median), against \(waveName)") {
            choices.append(SpectrumChoice(id: "hdu\(hdu.id)/0", name: "\(fibre), divided by its blaze", spectrum: divided))
        }
        if let extracted = spectrum(flux, detail: "\(fluxName) against \(waveName)") {
            choices.append(SpectrumChoice(id: "hdu\(hdu.id)/\(choices.count)", name: "\(fibre), as extracted", spectrum: extracted))
        }
        return choices.isEmpty ? nil : choices
    }

    /// An image's values, row after row.
    static func values(of hdu: FITSHDUnit, in data: Data) -> [Double]? {
        FITSHDUnit.pixelCount([hdu.header.naxis1, hdu.header.naxis2]).flatMap { hdu.imageValues(count: $0, in: data) }
    }

    /// The middle value — of the two middle ones, their mean; nil of none.
    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted(), middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }
}

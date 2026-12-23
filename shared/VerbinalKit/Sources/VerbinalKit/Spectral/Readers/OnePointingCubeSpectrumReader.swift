// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A spectrum written as a cube of one pointing — every axis but one of
/// length 1, that one spectral — JCMT ACSIS's reduced spectra (plan 61 T4:
/// one opened as a 1 × 1 image). Its axis as the file writes it: a
/// frequency stays a frequency (`Spectrum1D.fromCube`, the Cube Viewer's
/// own). σ is the square root of a same-shaped variance image beside it
/// (`HDUCLAS2` or `EXTNAME` VARIANCE), which is no spectrum of its own.
/// `SPECSYS` says the frame the axis is already in (`SpectrumHeader.frame`).
struct OnePointingCubeSpectrumReader: SpectrumReading {
    let name = "Cube of one pointing"

    /// The axis lengths, NAXIS1 first.
    /// FITS allows 999 axes; a header that says more is not believed.
    static func lengths(_ h: FITSHeader) -> [Int] { (1...999).contains(h.naxis) ? (1...h.naxis).map { h.int("NAXIS\($0)") } : [] }

    /// The spectral axis, 1-based, of an image of three or more axes whose
    /// every other axis is of length 1; nil for any other.
    static func spectralAxis(_ h: FITSHeader) -> Int? {
        let lengths = lengths(h)
        let long = lengths.indices.filter { lengths[$0] > 1 }
        guard h.naxis >= 3, lengths.allSatisfy({ $0 > 0 }), long.count == 1, let index = long.first else { return nil }
        let ctype = (h.text("CTYPE\(index + 1)") ?? "").uppercased()
        return SpectrumFile.cubeSpectralTypes.contains(String(ctype.prefix(4))) ? index + 1 : nil
    }

    /// A variance image: another's σ², not a spectrum.
    static func isVariance(_ hdu: FITSHDUnit) -> Bool {
        [hdu.header.text("HDUCLAS2"), hdu.header.text("EXTNAME")].contains { $0?.uppercased() == "VARIANCE" }
    }

    func recognises(_ hdu: FITSHDUnit) -> Bool {
        !hdu.isTable && !hdu.isCompressed && !Self.isVariance(hdu) && Self.spectralAxis(hdu.header) != nil
    }

    func read(_ hdu: FITSHDUnit, in file: FITSFile, data: Data) -> [SpectrumChoice]? {
        let h = hdu.header
        guard recognises(hdu), let axis = Self.spectralAxis(h), let values = Self.values(of: hdu, in: data) else { return nil }
        let shape = Self.lengths(h)
        let sigma = file.hdus.first { Self.isVariance($0) && Self.lengths($0.header) == shape }
            .flatMap { Self.values(of: $0, in: data) }
            .map { $0.map { $0.isFinite && $0 >= 0 ? $0.squareRoot() : .nan } }
        let observation = SpectrumHeader.observation(SpectrumHeader.headers(of: hdu, in: file))
        let ctype = (h.text("CTYPE\(axis)") ?? "").trimmingCharacters(in: .whitespaces)
        let detail = "\(values.count) channels along \(ctype) on axis \(axis)" + (sigma == nil ? "" : ", σ from VARIANCE")
        guard let spectrum = Spectrum1D.fromCube(values: values, axis: SpectralWCS.fromHeader(h, axis: axis),
                                                 bunit: h.text("BUNIT") ?? "", what: detail, observation: observation,
                                                 reader: name, hdu: hdu.id, uncertainty: sigma)
        else { return nil }
        return [SpectrumChoice(id: "hdu\(hdu.id)", name: h.text("EXTNAME") ?? "Spectrum", spectrum: spectrum)]
    }

    /// The cube's values, in channel order.
    static func values(of hdu: FITSHDUnit, in data: Data) -> [Double]? {
        FITSHDUnit.pixelCount(lengths(hdu.header)).flatMap { hdu.imageValues(count: $0, in: data) }
    }
}

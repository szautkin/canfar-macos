// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// What is said of a spectrum in a shape of its own (plan 61 T4): a CFHT
/// SPIRou `e` file, which opened as an image of `FluxAB`, and a JCMT
/// one-pointing cube, as a 1 × 1 image. Read where a reader can, said for
/// what it is where none can.
final class SpectrumShapesNotReadTests: XCTestCase {
    private typealias F = FITSBytes

    private func extensionHDU(_ name: String, width: Int, rows: Int) -> Data {
        F.hdu([F.card("XTENSION", "'IMAGE   '"), F.card("BITPIX", "-32"), F.card("NAXIS", "2"),
               F.card("NAXIS1", "\(width)"), F.card("NAXIS2", "\(rows)"), F.card("PCOUNT", "0"), F.card("GCOUNT", "1"),
               F.card("EXTNAME", "'\(name)'")],
              data: F.float32((0..<(width * rows)).map { Float($0) + 1 }))
    }

    /// SPIRou's shape, small: an empty primary, then flux, wavelength and
    /// blaze images of the same size for each fibre, each row an order.
    private func spirou() -> Data {
        var data = F.hdu([F.card("SIMPLE", "T"), F.card("BITPIX", "8"), F.card("NAXIS", "0"), F.card("INSTRUME", "'SPIRou'")])
        for fibre in ["AB", "A"] {
            for kind in ["Flux", "Wave", "Blaze"] { data.append(extensionHDU(kind + fibre, width: 8, rows: 3)) }
        }
        return data
    }

    /// JCMT ACSIS's shape, small: one pointing, the spectrum along axis 3.
    private func cube(channels: Int = 16, ctype: String = "FREQ") -> Data {
        F.hdu([F.card("SIMPLE", "T"), F.card("BITPIX", "-32"), F.card("NAXIS", "3"), F.card("NAXIS1", "1"), F.card("NAXIS2", "1"),
               F.card("NAXIS3", "\(channels)"), F.card("CTYPE1", "'RA---TAN'"), F.card("CTYPE2", "'DEC--TAN'"),
               F.card("CTYPE3", "'\(ctype)'"), F.card("CUNIT3", "'GHz'"), F.card("CRVAL3", "230.54"), F.card("CRPIX3", "8"),
               F.card("CDELT3", "-0.0003"), F.card("BUNIT", "'K'")],
              data: F.float32((0..<channels).map { Float($0) }))
    }

    /// The shape is now read (plan 61 T4, the readers the person asked for):
    /// the refusal stays for the pair the reader cannot read, and says it.
    func testSeparateFluxAndWavelengthImagesAreReadOrSaidForWhatTheyAre() throws {
        let data = spirou()
        XCTAssertEqual(SpectrumFile.read(data: data).map(\.name).prefix(2), ["AB, divided by its blaze", "AB, as extracted"])
        XCTAssertNil(SpectrumFile.shapeNotRead(data: data), "read, so nothing to refuse")
        XCTAssertEqual(SpectrumFile.separateImages(in: try FITSParser.parse(from: data)),
                       .separateImages(flux: "FluxAB", wavelength: "WaveAB", orders: 3), "the first fibre's pair: its science fibre")
        let said = SpectrumRefusal.separateImages(flux: "FluxAB", wavelength: "WaveAB", orders: 3).english
        XCTAssertTrue(said.contains("FluxAB") && said.contains("WaveAB") && said.contains("3 orders"), said)
    }

    func testAOnePointingCubeIsReadOrSaidByItsSpectralAxis() {
        XCTAssertEqual(SpectrumFile.read(data: cube()).first?.spectrum.segments.first?.count, 16, "read: its 16 channels")
        XCTAssertNil(SpectrumFile.shapeNotRead(data: cube()))
        let said = SpectrumRefusal.onePointingCube(ctype: "FREQ", axis: 3, channels: 16).english
        XCTAssertTrue(said.contains("FREQ") && said.contains("16 channels") && said.contains("axis 3"), said)
        XCTAssertEqual(SpectrumFile.shapeNotRead(data: cube(ctype: "VRAD")), .onePointingCube(ctype: "VRAD", axis: 3, channels: 16),
                       "a velocity with no rest frequency makes no axis: said")
    }

    /// Only those shapes: a sky image, a cube with more than one pointing,
    /// a spectrum a reader takes, and a flux image with no wavelength image
    /// of its size say nothing.
    func testOtherShapesSayNothing() {
        let sky = F.image([F.card("CTYPE1", "'RA---TAN'"), F.card("CTYPE2", "'DEC--TAN'")], rows: [[1, 2], [3, 4]])
        XCTAssertNil(SpectrumFile.shapeNotRead(data: sky))
        let spatial = F.hdu([F.card("SIMPLE", "T"), F.card("BITPIX", "-32"), F.card("NAXIS", "3"), F.card("NAXIS1", "2"),
                             F.card("NAXIS2", "2"), F.card("NAXIS3", "4"), F.card("CTYPE3", "'FREQ'")],
                            data: F.float32(Array(repeating: 1, count: 16)))
        XCTAssertNil(SpectrumFile.shapeNotRead(data: spatial), "a cube of many pointings is the Cube Viewer's")
        let spectrum = F.image([F.card("CTYPE1", "'WAVE'"), F.card("CRVAL1", "5000"), F.card("CDELT1", "1"), F.card("CRPIX1", "1")],
                               rows: [[1, 2, 3, 4]])
        XCTAssertFalse(SpectrumFile.read(data: spectrum).isEmpty)
        XCTAssertNil(SpectrumFile.shapeNotRead(data: spectrum))
        var lone = F.hdu([F.card("SIMPLE", "T"), F.card("BITPIX", "8"), F.card("NAXIS", "0")])
        lone.append(extensionHDU("FluxAB", width: 8, rows: 3))
        lone.append(extensionHDU("WaveAB", width: 7, rows: 3))
        XCTAssertNil(SpectrumFile.shapeNotRead(data: lone), "wavelengths of another size are not its wavelengths")
    }
}

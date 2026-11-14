// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// The two readers the 2026-11-12 QA files asked for (plan 61 T4, the
/// person: "we want readers"). The fixtures are cut from the real files —
/// `2362486e.fits` (CFHT SPIRou, Gl 251) to rows 1, 25 and 49 and every
/// 32nd column of each image; the JCMT ACSIS CO 2–1 spectrum of 16293-2422
/// to channels 3300–4299 with its VARIANCE — their values as they are, their
/// headers cut to the cards the readers read. The expected values were
/// worked out from the original files, outside the code under test.
final class SeparateImagesAndCubeReaderTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "fits", subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    // MARK: - SPIRou: flux, wavelengths and blaze as separate images

    func testASPIRouFileIsEachFibreDividedByItsBlazeAndAsExtracted() throws {
        let choices = SpectrumFile.read(data: try fixture("spirou-2362486e-cut"))
        XCTAssertEqual(choices.map(\.name), ["AB, divided by its blaze", "AB, as extracted", "A, divided by its blaze", "A, as extracted",
                                             "B, divided by its blaze", "B, as extracted", "C, divided by its blaze", "C, as extracted"],
                       "the science fibre first, the flat view first")
        XCTAssertNil(SpectrumFile.shapeNotRead(data: try fixture("spirou-2362486e-cut")), "read, so nothing to refuse")

        let flat = choices[0].spectrum
        XCTAssertEqual(flat.segments.count, 3, "a row an order")
        XCTAssertEqual(flat.spectralUnit, .nanometres)
        XCTAssertEqual(flat.medium, .vacuum)
        XCTAssertEqual(flat.observation.object, "Gl251", "the flux image's, not the wavelength calibration's \"Engineering\"")
        XCTAssertEqual(flat.observation.instrument, "SPIRou")
        XCTAssertNil(flat.observation.frameCorrection, "an e file is as observed: its BERV is not applied")
        XCTAssertTrue(flat.provenance.assumptions.contains { $0.hasPrefix("nm") }, "\(flat.provenance.assumptions)")
        // Plan 65: measured, as ESPaDOnS's air was — Gl 251's K I and Al I lines agree at +14.75 km/s
        // topocentric (+22.4 with the BERV, its RV) only in vacuum; in air they would be 82 km/s off.
        XCTAssertTrue(flat.provenance.assumptions.contains("vacuum — what SPIRou products were measured to be in"),
                      "\(flat.provenance.assumptions)")
        XCTAssertTrue(flat.provenance.taken[.frame]?.contains("7.690") == true, "the BERV not applied, said: \(flat.provenance.taken)")

        // Row 25, column 64·32 + 1 of the original: 1397.131 nm.
        let order = flat.segments[1]
        let at = try XCTUnwrap(order.spectral.firstIndex { abs($0 - 1397.1310930834102) < 1e-9 })
        XCTAssertEqual(order.flux[at], 12973.09864581068, accuracy: 1e-6, "26344.40 ÷ (195255.83 ÷ 96152.23, the blaze's median)")
        let raw = choices[1].spectrum.segments[1]
        XCTAssertEqual(raw.flux[at], 26344.40428743748, accuracy: 1e-9, "as extracted: the file's own value")
        XCTAssertEqual(choices[1].spectrum.segments[2].spectral.first ?? 0, 2439.0739768563553, accuracy: 1e-9)

        let reference = choices[7].spectrum.segments[1]
        let c = try XCTUnwrap(reference.spectral.firstIndex { abs($0 - 1397.1310640782506) < 1e-9 }, "fibre C on its own wavelengths")
        XCTAssertEqual(reference.flux[c], 31285.466257915166, accuracy: 1e-9)
    }

    /// Without a blaze, a fibre is offered as extracted only; with
    /// wavelengths that are no wavelengths, it is not read, and said.
    func testAFibreWithNoBlazeOrNoWavelengthsIsAsItCanBe() {
        typealias F = FITSBytes
        func image(_ name: String, _ values: [Double]) -> Data {
            F.hdu([F.card("XTENSION", "'IMAGE   '"), F.card("BITPIX", "-64"), F.card("NAXIS", "2"), F.card("NAXIS1", "4"),
                   F.card("NAXIS2", "2"), F.card("PCOUNT", "0"), F.card("GCOUNT", "1"), F.card("EXTNAME", "'\(name)'")],
                  data: F.float64(values))
        }
        var file = F.hdu([F.card("SIMPLE", "T"), F.card("BITPIX", "8"), F.card("NAXIS", "0"), F.card("INSTRUME", "'SPIRou'")])
        file.append(image("FluxAB", [1, 2, 3, 4, 5, 6, 7, 8]))
        file.append(image("WaveAB", [1000, 1001, 1002, 1003, 1100, 1101, 1102, 1103]))
        XCTAssertEqual(SpectrumFile.read(data: file).map(\.name), ["AB, as extracted"])

        var none = F.hdu([F.card("SIMPLE", "T"), F.card("BITPIX", "8"), F.card("NAXIS", "0"), F.card("INSTRUME", "'SPIRou'")])
        none.append(image("FluxAB", [1, 2, 3, 4, 5, 6, 7, 8]))
        none.append(image("WaveAB", [0, 0, 0, 0, .nan, .nan, .nan, .nan]))
        XCTAssertTrue(SpectrumFile.read(data: none).isEmpty)
        XCTAssertEqual(SpectrumFile.shapeNotRead(data: none), .separateImages(flux: "FluxAB", wavelength: "WaveAB", orders: 2))
    }

    // MARK: - JCMT: a cube of one pointing

    func testAOnePointingCubeIsItsSpectrumWithItsVariancesSigma() throws {
        let choices = SpectrumFile.read(data: try fixture("jcmt-acsis-co21-cut"))
        XCTAssertEqual(choices.count, 1, "the VARIANCE beside it is its σ, not a second spectrum")
        let spectrum = try XCTUnwrap(choices.first?.spectrum)
        XCTAssertEqual(spectrum.spectralUnit, .gigahertz, "a frequency stays a frequency")
        XCTAssertEqual(spectrum.fluxUnitText, "K")
        XCTAssertTrue(spectrum.fluxUnit.isTemperature, "K is a temperature, not a relative flux")
        XCTAssertEqual(spectrum.observation.temperatureScale, "TA*", "TEMPSCAL: the antenna temperature, corrected")
        XCTAssertFalse(spectrum.provenance.assumptions.contains { $0.contains("BUNIT") }, "K is known: nothing taken")
        XCTAssertEqual(spectrum.medium, .vacuum, "a frequency's wavelength is the vacuum one")
        XCTAssertEqual(spectrum.observation.object, "16293-2422")
        XCTAssertEqual(spectrum.observation.frameCorrection?.frame, "barycentric", "SPECSYS BARYCENT: the axis is already in that frame")
        XCTAssertEqual(spectrum.observation.frameCorrection?.velocity ?? 0, -12673.5816263877, accuracy: 1e-6, "VELOSYS, m/s")

        let segment = try XCTUnwrap(spectrum.segments.first)
        XCTAssertEqual(segment.count, 1000)
        XCTAssertEqual(segment.spectral[0], 230.52548495618586, accuracy: 1e-9)
        XCTAssertEqual(segment.spectral[312], 230.53500710171014, accuracy: 1e-9)
        XCTAssertEqual(segment.spectral[999], 230.55597413368187, accuracy: 1e-9)
        XCTAssertEqual(segment.flux[312], 1.2354607582092285, accuracy: 1e-7, "the CO 2–1 line, in K")
        XCTAssertEqual(segment.uncertainty?[312] ?? 0, Double(Float(0.004597825463861227)).squareRoot(), accuracy: 1e-9)
        XCTAssertNil(SpectrumFile.shapeNotRead(data: try fixture("jcmt-acsis-co21-cut")))
    }

    /// A one-pointing cube the axis cannot be made of — a velocity with no
    /// rest frequency — is still said for what it is.
    func testACubeWhoseAxisCannotBeMadeIsSaid() {
        typealias F = FITSBytes
        let cube = F.hdu([F.card("SIMPLE", "T"), F.card("BITPIX", "-32"), F.card("NAXIS", "3"), F.card("NAXIS1", "1"),
                          F.card("NAXIS2", "1"), F.card("NAXIS3", "8"), F.card("CTYPE3", "'VRAD'"), F.card("CUNIT3", "'km/s'"),
                          F.card("CRVAL3", "0"), F.card("CRPIX3", "1"), F.card("CDELT3", "1")],
                         data: F.float32(Array(repeating: 1, count: 8)))
        XCTAssertTrue(SpectrumFile.read(data: cube).isEmpty)
        XCTAssertEqual(SpectrumFile.shapeNotRead(data: cube), .onePointingCube(ctype: "VRAD", axis: 3, channels: 8))
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// Spectra, units and tables that are broken, odd or at the edge: read
/// right or refused, never a trap.
final class SpectralMalformedTests: XCTestCase {
    private typealias F = FITSBytes

    private func text(_ source: String) -> Spectrum1D? { TextSpectrumReader().read(text: source)?.spectrum }

    private func image(_ cards: [String], values: [Double]) -> Data {
        F.hdu([F.card("SIMPLE", "T"), F.card("BITPIX", "-64")] + cards, data: F.float64(values))
    }

    // MARK: - Units

    func testUnitsAsVOUnitsWritesThemAreRead() throws {
        for text in ["1e-17 * erg/s/cm2/A", "10**-17*erg/s/cm2/A", "10**(-17) erg/s/cm2/A"] {
            let unit = try XCTUnwrap(FluxUnit.parse(text), text)
            XCTAssertEqual(unit.scale, 1e-10, accuracy: 1e-22, text)
        }
    }

    func testWhatIsNoUnitIsRefusedRatherThanTrapping() {
        let nested = String(repeating: "(", count: 100_000) + "m" + String(repeating: ")", count: 100_000)
        for text in ["m^", "m**", "m^s", "m^9223372036854775807 m", "(m^9999999999)^9999999999", "(((m^100)^100)^100)^100",
                     "1e500 Jy", "Jy**100", "1e-17 *", nested] {
            XCTAssertNil(PhysicalUnit.parse(text), String(text.prefix(40)))
        }
    }

    func testUnitsOfNoDimensionsConvertOnlyToThemselves() throws {
        let kelvin = FluxUnit(kind: .other, scale: 1, label: "K"), counts = FluxUnit(kind: .other, scale: 1, label: "counts")
        XCTAssertNotEqual(kelvin, counts)
        XCTAssertFalse(kelvin.converts(to: counts))
        let magnitude = try XCTUnwrap(FluxUnit.parse("mag"))
        XCTAssertFalse(magnitude.converts(to: try XCTUnwrap(FluxUnit.parse("deg/rad"))))
        XCTAssertTrue(magnitude.converts(to: magnitude))
    }

    func testAnUncertaintyOfAFluxDoesNotDependOnTheValue() throws {
        let sigma = try XCTUnwrap(FluxUnit.convertUncertainty(2, of: .nan, from: .jansky, to: .milliJansky, atWavelength: 5e-7))
        XCTAssertEqual(sigma, 2000, accuracy: 1e-9)
        XCTAssertEqual(FluxUnit.convertUncertainty(0.1, of: 900, from: .abMagnitude, to: .abMagnitude, atWavelength: 5e-7), 0.1)
        XCTAssertEqual(FluxUnit.convert(900, from: .abMagnitude, to: .abMagnitude, atWavelength: .nan), 900)
        XCTAssertNil(FluxUnit.convert(-1000, from: .abMagnitude, to: .jansky, atWavelength: 5e-7), "no infinite flux")
    }

    // MARK: - Numbers

    func testBinsStayWithinTheirCountAndTheirPoints() {
        XCTAssertEqual(BinLayout(counts: [1, 10], maxPoints: 10), .perSegment([1, 9]))
        XCTAssertEqual(BinLayout.stretch(of: .nan, low: 0, high: 1, bins: 8), 0)
        XCTAssertEqual(BinLayout.stretch(of: 1e300, low: 0, high: 1, bins: 8), 7)
        XCTAssertEqual(BinLayout.stretch(of: .infinity, low: -.greatestFiniteMagnitude, high: .greatestFiniteMagnitude, bins: 8), 0)
    }

    func testARelativisticSpeedKeepsItsValueAtAnyScale() throws {
        let c = PhysicalConstants.codata2018.speedOfLight
        // λ/λ₀ = 2: (4 − 1)/(4 + 1).
        for scale in [1e-200, 1.0, 1e200] {
            let v = try XCTUnwrap(Doppler.velocity(observed: 2 * scale, rest: scale, convention: .relativistic))
            XCTAssertEqual(v, c * 0.6, accuracy: 1e-6)
        }
        XCTAssertEqual(AirVacuum.refractiveIndex(vacuum: 1e-7), 1)
    }

    func testTheSlopeOfAVelocityAxisAtZeroAndNoNonFiniteValue() throws {
        let rest = 6.564614e-7
        let radio = SpectralUnit.velocity(.init(rest: rest, convention: .radio, offset: 0, frame: "LSRK"))
        let optical = SpectralUnit.velocity(.init(rest: rest, convention: .optical, offset: 0, frame: "LSRK"))
        // v_opt = c β/(1 − β) with β = v_radio/c: its slope at 0 is 1.
        XCTAssertEqual(try XCTUnwrap(VelocityValues.derivative(at: 0, from: radio, to: optical)), 1, accuracy: 1e-5)
        XCTAssertEqual(VelocityValues.derivative(at: 0, from: radio, to: radio), 1)
        XCTAssertNil(VelocityValues.converted(.nan, sigma: nil, as: .interval, at: 0, from: radio, to: optical))
        XCTAssertNil(VelocityValues.converted(1, sigma: -1, as: .interval, at: 0, from: radio, to: optical)?.sigma)
    }

    func testAChannelRMSAtOrBelowZeroIsRefusedBeforeTheRun() throws {
        let rms = try XCTUnwrap(SpectrumAnalyses.lineMoments.parameters.first { $0.name == "rms" })
        for value in [0.0, -1] {
            XCTAssertEqual(rms.checked(.double(value)), .failure(.notA("a number above 0")))
        }
        XCTAssertEqual(rms.checked(.double(0.5)), .success(.double(0.5)))
    }

    // MARK: - Text

    func testOrdersWrittenAsSegmentsAreReadBackAsSegments() throws {
        let first = try XCTUnwrap(Spectrum1D.Segment.make(spectral: [500, 501, 502], flux: [1, 2, 3]))
        let second = try XCTUnwrap(Spectrum1D.Segment.make(spectral: [501.5, 502.5], flux: [7, 8]))
        let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: .nanometres, fluxUnit: .relative, segments: [first, second],
                                                provenance: .init(reader: "test", hdu: nil, detail: "", assumptions: [])))
        for format in SpectrumTable.Format.allCases {
            let read = try XCTUnwrap(text(SpectrumTable.text(spectrum, format: format)))
            XCTAssertEqual(read.segments.map(\.spectral), [[500, 501, 502], [501.5, 502.5]], format.rawValue)
        }
    }

    func testAnEmptyUnitLeavesTheOneInTheMetaAndAnUnknownOneIsSaid() throws {
        let ecsv = """
        # %ECSV 1.0
        # ---
        # datatype:
        # - name: wavelength
        #   unit: nm
        #   datatype: float64
        # - {name: flux, unit: '', datatype: float64}
        # meta:
        #   flux_unit_text: K
        #   ra: nan
        #   rest_frequency: inf
        # schema: astropy-2.0
        wavelength flux
        500 1
        501 2
        """
        let spectrum = try XCTUnwrap(text(ecsv))
        XCTAssertEqual(spectrum.spectralUnit, .nanometres, "a block-style column's unit")
        XCTAssertEqual(spectrum.fluxUnitText, "K")
        XCTAssertNil(spectrum.observation.rightAscension)
        XCTAssertNil(spectrum.observation.restFrequency)
        let odd = try XCTUnwrap(text("wavelength [nm],flux [furlongs]\n500,1\n501,2\n"))
        XCTAssertTrue(odd.provenance.assumptions.contains { $0.contains("furlongs") })
    }

    func testAVelocityColumnInMetresPerSecondIsBroughtToTheAxis() throws {
        let csv = "# velocity_rest_m: 6.5646e-07\n# velocity_convention: radio\n# velocity_frame: LSRK\n"
            + "# velocity_offset_m_s: 0.0\nvelocity [m/s],flux\n-2000,1\n3000,2\n"
        XCTAssertEqual(try XCTUnwrap(text(csv)).segments.first?.spectral, [-2, 3])
    }

    func testTabsKeepEmptyCellsAndSpacesKeepUnitsWhole() {
        XCTAssertEqual(TextSpectrumReader.fields("1\t\t3"), ["1", "", "3"])
        XCTAssertEqual(TextSpectrumReader.fields("wavelength [nm] flux [erg / (s cm2 Angstrom)]"),
                       ["wavelength [nm]", "flux [erg / (s cm2 Angstrom)]"])
        XCTAssertEqual(TextSpectrumReader.fields("\"wave length\"  flux"), ["\"wave length\"", "flux"])
    }

    // MARK: - Photometry

    func testBandsOfAnyNameComeBackFromWhatIsSentToARun() throws {
        let points = [PhotometryTable.Point(band: nil, spectral: 400, flux: 1, sigma: nil),
                      PhotometryTable.Point(band: "SDSS, r", spectral: 620, flux: 2, sigma: 0.1),
                      PhotometryTable.Point(band: "say \"g'\"", spectral: 700, flux: 3, sigma: nil)]
        let table = PhotometryTable(points: points, spectralUnit: .nanometres, fluxUnit: .jansky, detail: "", assumptions: [])
        XCTAssertEqual(try PhotometryTable.read(text: table.ecsv()).points, points)
    }

    func testVegaInTheUnitNoValueMagnitudesAndTheRightErrorColumn() throws {
        XCTAssertThrowsError(try PhotometryTable.read(text: "band,wavelength [um],mag [Vega]\nJ,1.2,10\nH,1.6,9\n",
                                                      said: SourceFacts(magnitudes: .ab))) {
            XCTAssertEqual($0 as? PhotometryTable.Problem, .vegaMagnitudes)
        }
        let sentinel = try PhotometryTable.read(text: "band,wavelength [um],abmag\nJ,1.2,10\nH,1.6,-999\nK,2.2,9\n")
        XCTAssertEqual(sentinel.points.map(\.band), ["J", "K"])
        let both = try PhotometryTable.read(text: "band,wavelength [um],flux [Jy],mag_err,flux_err\nJ,1.2,1,5,0.1\nH,1.6,2,5,0.2\n")
        XCTAssertEqual(both.points.map(\.sigma), [0.1, 0.2])
    }

    // MARK: - FITS

    func testAnImageOfRowsWithRepeatedNamesAGapAndNoFlux() throws {
        let cards = [F.card("NAXIS", "2"), F.card("NAXIS1", "5"), F.card("NAXIS2", "5"), F.card("INSTRUME", "'ESPaDOnS'"),
                     F.card("COL1", "'Wavelength'", "A"), F.card("COL2", "'Intensity'"), F.card("COL3", "'Null'"),
                     F.card("COL4", "'Null'"), F.card("COL5", "'Wavelength'", "no flux")]
        let wave: [Double] = [500, 501, .nan, 500.5, 502]
        let values = wave + [1, 2, 3, 4, 5] + [0, 0, 0, 0, 0] + [0, 0, 0, 0, 0] + wave
        let choices = SpectrumFile.read(data: image(cards, values: values))
        XCTAssertEqual(choices.map(\.name), ["A"])
        XCTAssertEqual(choices.first?.spectrum.segments.map(\.spectral), [[500, 501], [500.5, 502]])
        XCTAssertEqual(RowsImageSpectrumReader.ascendingRuns([1, 2, .nan, 1, 2]), [0..<3, 3..<5])
    }

    func testAFluxImageWithNoWavelengthsIsAnImage() throws {
        let data = image([F.card("NAXIS", "0")], values: [])
            + F.hdu([F.card("XTENSION", "'IMAGE   '"), F.card("BITPIX", "-64"), F.card("NAXIS", "2"), F.card("NAXIS1", "3"),
                     F.card("NAXIS2", "3"), F.card("PCOUNT", "0"), F.card("GCOUNT", "1"), F.card("EXTNAME", "'FLUX_MAP'")],
                    data: F.float64(Array(repeating: 1, count: 9)))
        XCTAssertEqual(FITSContent.of(try FITSParser.parse(from: data).hdus), .image)
    }

    func testBrokenShapesAreRefused() {
        let huge = F.hdu([F.card("SIMPLE", "T"), F.card("BITPIX", "8"), F.card("NAXIS", "0")])
            + F.hdu([F.card("XTENSION", "'BINTABLE'"), F.card("BITPIX", "8"), F.card("NAXIS", "2"),
                     F.card("NAXIS1", "9223372036854775800"), F.card("NAXIS2", "9223372036854775800"), F.card("PCOUNT", "0"),
                     F.card("GCOUNT", "1"), F.card("TFIELDS", "2"), F.card("TTYPE1", "'wavelength'"), F.card("TFORM1", "'D'"),
                     F.card("TTYPE2", "'flux'"), F.card("TFORM2", "'D'")])
        XCTAssertTrue(SpectrumFile.read(data: huge).isEmpty)
        for lengths in [["-4", "1", "1"], ["4", "0", "1"], ["9223372036854775800", "1", "1"]] {
            let cube = image([F.card("NAXIS", "3"), F.card("NAXIS1", lengths[0]), F.card("NAXIS2", lengths[1]),
                              F.card("NAXIS3", lengths[2]), F.card("CTYPE1", "'FREQ'"), F.card("CRVAL1", "1e9"),
                              F.card("CDELT1", "1e3")], values: [1, 2, 3, 4])
            XCTAssertTrue(SpectrumFile.read(data: cube).isEmpty, lengths[0])
        }
    }

    func testAOneDimensionalAxisAsIRAFAndFITSWriteIt() throws {
        let base = [F.card("NAXIS", "1"), F.card("NAXIS1", "3"), F.card("CRVAL1", "10000"), F.card("CRPIX1", "1")]
        let iraf = base + [F.card("CDELT1", "99"), F.card("CD1_1", "100"), F.card("WAT1_001", "'wtype=linear units=cm-1'")]
        let spectrum = try XCTUnwrap(SpectrumFile.read(data: image(iraf, values: [1, 2, 3])).first?.spectrum)
        XCTAssertEqual(spectrum.spectralUnit.dimension, .wavenumber)
        XCTAssertEqual(spectrum.segments.first?.spectral, [10000, 10100, 10200], "CD1_1 stands for CDELT1")
        let wavn = base + [F.card("CDELT1", "100"), F.card("CTYPE1", "'WAVN'"), F.card("SPECSYS", "'LSRK'"),
                           F.card("BUNIT", "'furlongs'")]
        let inverse = try XCTUnwrap(SpectrumFile.read(data: image(wavn, values: [1, 2, 3])).first?.spectrum)
        XCTAssertEqual(inverse.spectralUnit, .perMetre)
        XCTAssertEqual(inverse.observation.frameCorrection?.frame, "LSRK")
        XCTAssertEqual(SourceFacts.shown(inverse, said: SourceFacts()).first { $0.name == .frame }?.value, "LSRK")
        XCTAssertTrue(inverse.provenance.assumptions.contains { $0.contains("furlongs") })
        let log = [F.card("NAXIS", "1"), F.card("NAXIS1", "3"), F.card("CRVAL1", "-1"), F.card("CDELT1", "1"),
                   F.card("CTYPE1", "'WAVE-LOG'")]
        XCTAssertTrue(SpectrumFile.read(data: image(log, values: [1, 2, 3])).isEmpty)
    }
}

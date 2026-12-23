// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

private func c(_ key: String, _ value: String, _ comment: String = "") -> String { FITSBytes.card(key, value, comment) }
private func note(_ text: String) -> String { FITSBytes.comment(text) }

/// The shapes spectra come in (plan 55 tier 0.3), each made the way its
/// archive writes it — the ESPaDOnS layout copied from a real Upena
/// product's header (1525350i.fits, Betelgeuse, 2012).
final class SpectrumReaderTests: XCTestCase {

    // MARK: - ESPaDOnS (Upena): an image of rows

    static func espadons() -> Data {
        // Two orders, overlapping: the wavelength steps back after point 5.
        let wave: [Double] = [370.0, 370.1, 370.2, 370.3, 370.4, 370.35, 370.45, 370.55, 370.65, 370.75]
        let flux = wave.indices.map { 1 - 0.01 * Double($0) }
        let error = Array(repeating: 0.02, count: wave.count)
        let raw = flux.map { $0 * 0.05 }
        let cards = [
            c("OBJECT", "'Betelgeuse'"), c("INSTRUME", "'ESPaDOnS'"), c("TELESCOP", "'CFHT 3.6m'"),
            c("DATE-OBS", "'2012-02-14'"), c("MJD-OBS", "55971.4403676"),
            c("RA", "'5:55:10.30'"), c("DEC", "'7:24:25.4'"), c("INSTMODE", "'Polarimetry, R=65,000'"),
            c("EXPTIME", "1.0"),
            c("COL1", "'Wavelength'", "Normalized"), c("COL2", "'Intensity'", "Normalized"),
            c("COL3", "'ErrorBar'", "Normalized"),
            c("COL4", "'Wavelength'", "UnNormalized"), c("COL5", "'Intensity'", "UnNormalized"),
            c("COL6", "'ErrorBar'", "UnNormalized"),
            note("Correcting wavelength scale from Earth motion..."),
            note("Heliocentric velocity of observer towards star : -24.324 km/s"),
        ]
        return FITSBytes.image(cards, rows: [wave, flux, error, wave, raw, error.map { $0 * 0.05 }])
    }

    func testAnESPaDOnSProductOffersEachOfItsVariants() throws {
        let choices = SpectrumFile.read(data: Self.espadons())
        XCTAssertEqual(choices.map(\.name), ["Normalized", "UnNormalized"])
        let normalized = try XCTUnwrap(choices.first).spectrum
        XCTAssertEqual(normalized.segments.count, 2, "an order per ascending run")
        XCTAssertEqual(normalized.segments.map(\.count), [5, 5])
        XCTAssertEqual(normalized.spectralUnit, .nanometres)
        XCTAssertEqual(normalized.fluxUnit.kind, .relative)
        XCTAssertEqual(normalized.fluxUnit.label, "normalized")
        XCTAssertTrue(normalized.hasUncertainty)
        XCTAssertEqual(normalized.provenance.reader, "Image of rows")
        XCTAssertTrue(normalized.provenance.assumptions.contains { $0.contains("ESPaDOnS") }, "the unit is said to be assumed")
    }

    /// ESPaDOnS writes no medium; its products were measured to be in air
    /// (plan 55), and the spectrum says that was taken, not read.
    func testAnESPaDOnSProductIsInAirAndSaysItWasMeasured() throws {
        let spectrum = try XCTUnwrap(SpectrumFile.read(data: Self.espadons()).first).spectrum
        XCTAssertEqual(spectrum.medium, .air)
        XCTAssertTrue(spectrum.provenance.assumptions.contains { $0.contains("air") && $0.contains("measured") },
                      "\(spectrum.provenance.assumptions)")
    }

    func testItSaysTheHeliocentricCorrectionIsAlreadyApplied() throws {
        let spectrum = try XCTUnwrap(SpectrumFile.read(data: Self.espadons()).first).spectrum
        XCTAssertEqual(spectrum.observation.frameCorrection?.frame, "heliocentric")
        XCTAssertEqual(spectrum.observation.frameCorrection?.velocity ?? 0, -24_324, accuracy: 1e-6)
    }

    func testItReadsTheObservation() throws {
        let o = try XCTUnwrap(SpectrumFile.read(data: Self.espadons()).first).spectrum.observation
        XCTAssertEqual(o.object, "Betelgeuse")
        XCTAssertEqual(o.instrument, "ESPaDOnS")
        XCTAssertEqual(o.resolvingPower, 65_000)
        XCTAssertEqual(o.mjd ?? 0, 55971.4403676, accuracy: 1e-9)
        XCTAssertEqual(o.rightAscension ?? 0, 88.792917, accuracy: 1e-5)
        XCTAssertEqual(o.declination ?? 0, 7.407056, accuracy: 1e-5)
    }

    // MARK: - 1D images with a WCS

    func testALinearAxis() throws {
        let data = FITSBytes.image([c("CTYPE1", "'WAVE'"), c("CUNIT1", "'Angstrom'"), c("CRVAL1", "4000.0"),
                                    c("CDELT1", "2.0"), c("CRPIX1", "1.0"), c("BUNIT", "'erg/s/cm2/A'")],
                                   rows: [[1, 2, 3, 4, 5]], bitpix: -64)
        let spectrum = try XCTUnwrap(SpectrumFile.read(data: data).first).spectrum
        XCTAssertEqual(spectrum.segments.first?.spectral, [4000, 4002, 4004, 4006, 4008])
        XCTAssertEqual(spectrum.spectralUnit, .angstroms)
        XCTAssertEqual(spectrum.fluxUnit, .fLambdaCGS)
        XCTAssertEqual(spectrum.medium, .vacuum, "WAVE is a vacuum wavelength (Paper III)")
        XCTAssertTrue(spectrum.provenance.assumptions.isEmpty)
    }

    func testALogLinearAxisAndIRAFsUnits() throws {
        let data = FITSBytes.image([c("CTYPE1", "'LINEAR'"), c("CRVAL1", "3.6"), c("CDELT1", "0.0001"),
                                    c("CRPIX1", "1.0"), c("DC-FLAG", "1"),
                                    c("WAT1_001", "'wtype=linear label=Wavelength units=angstroms'")],
                                   rows: [[1, 1, 1, 1]])
        let spectrum = try XCTUnwrap(SpectrumFile.read(data: data).first).spectrum
        let axis = try XCTUnwrap(spectrum.segments.first?.spectral)
        XCTAssertEqual(axis[0], pow(10, 3.6), accuracy: 1e-6)
        XCTAssertEqual(axis[3], pow(10, 3.6003), accuracy: 1e-6)
        XCTAssertEqual(spectrum.spectralUnit, .angstroms)
        XCTAssertEqual(spectrum.fluxUnit.kind, .relative)
    }

    /// Plan 59 1.6 (S8): only WAVE-LOG was read as logarithmic; FREQ-LOG and
    /// the others read as linear. And an algorithm code it does not know —
    /// a tabulated axis, a frequency drawn from a wavelength grid — was read
    /// as linear too: it is refused, saying why.
    func testEveryLogAxisIsLogarithmicAndAnAlgorithmItDoesNotKnowIsRefused() throws {
        for ctype in ["'WAVE-LOG'", "'FREQ-LOG'", "'AWAV-LOG'"] {
            let data = FITSBytes.image([c("CTYPE1", ctype), c("CUNIT1", ctype.contains("FREQ") ? "'Hz'" : "'Angstrom'"),
                                        c("CRVAL1", "4000.0"), c("CDELT1", "2.0"), c("CRPIX1", "1.0")],
                                       rows: [[1, 2, 3, 4, 5]], bitpix: -64)
            let axis = try XCTUnwrap(SpectrumFile.read(data: data).first?.spectrum.segments.first?.spectral, ctype)
            XCTAssertEqual(axis[4], 4000 * exp(2.0 * 4 / 4000), accuracy: 1e-9, "\(ctype): CRVAL·exp(CDELT·(p−CRPIX)/CRVAL)")
        }
        let tabulated = FITSBytes.image([c("CTYPE1", "'WAVE-TAB'"), c("CUNIT1", "'Angstrom'"), c("CRVAL1", "4000.0"),
                                         c("CDELT1", "2.0"), c("CRPIX1", "1.0")], rows: [[1, 2, 3, 4, 5]], bitpix: -64)
        XCTAssertTrue(SpectrumFile.read(data: tabulated).isEmpty, "not read as a linear axis")
        XCTAssertEqual(SpectrumFile.whyNot(data: tabulated), .axisAlgorithm(ctype: "WAVE-TAB", code: "TAB"))
        XCTAssertEqual(SpectrumFile.whyNot(data: tabulated)?.english,
                       "Its axis is WAVE-TAB: Verbinal does not read the TAB algorithm, only linear and LOG axes.")
    }

    /// Plan 59 1.6 (S8): far-ultraviolet Å near 950 read as nm.
    func testAFarUltravioletTelescopesValuesAreNotTakenForNanometres() throws {
        let guess = try XCTUnwrap(SpectralUnitGuess.guess(values: [905, 950, 990], instrument: nil, telescope: "FUSE"))
        XCTAssertEqual(guess.unit, .angstroms)
        XCTAssertEqual(SpectralUnitGuess.guess(values: [905, 950, 990], instrument: nil, telescope: "CFHT")?.unit, .nanometres,
                       "values alone still read as nm")
    }

    func testAnImageThatIsNoSpectrumIsNotOne() {
        let picture = FITSBytes.image([c("CTYPE1", "'RA---TAN'"), c("CRVAL1", "10.0"), c("CDELT1", "0.001")],
                                      rows: [[1, 2, 3], [4, 5, 6], [7, 8, 9]])
        XCTAssertTrue(SpectrumFile.read(data: picture).isEmpty)
    }

    func testBlankAndScaledSamples() throws {
        let data = FITSBytes.hdu([c("SIMPLE", "T"), c("BITPIX", "16"), c("NAXIS", "1"), c("NAXIS1", "4"),
                                  c("BSCALE", "0.5"), c("BZERO", "10.0"), c("BLANK", "-32768"),
                                  c("CTYPE1", "'WAVE'"), c("CUNIT1", "'nm'"), c("CRVAL1", "500.0"), c("CDELT1", "1.0")],
                                 data: FITSBytes.int16([0, 2, -32768, 4]))
        let flux = try XCTUnwrap(SpectrumFile.read(data: data).first?.spectrum.segments.first?.flux)
        XCTAssertEqual(flux[0], 10)
        XCTAssertEqual(flux[1], 11)
        XCTAssertTrue(flux[2].isNaN, "BLANK is a gap, not a value")
        XCTAssertEqual(flux[3], 12)
    }

    // MARK: - Tables (the FITS viewer's fixtures)

    func testAnHSTEchelleTable() throws {
        let spectrum = try XCTUnwrap(SpectrumFile.read(data: try Self.fixture("x1d-echelle")).first).spectrum
        XCTAssertEqual(spectrum.spectralUnit, .angstroms)
        XCTAssertEqual(spectrum.fluxUnit, .fLambdaCGS)
        XCTAssertEqual(spectrum.fluxUnitText, "erg/s/cm**2/Angstrom")
        XCTAssertEqual(spectrum.segments.count, 2)
        XCTAssertEqual(spectrum.provenance.detail, "FLUX against WAVELENGTH, σ from ERROR")
    }

    func testAJWSTRowPerPointTable() throws {
        let spectrum = try XCTUnwrap(SpectrumFile.read(data: try Self.fixture("x1d-rows")).first).spectrum
        XCTAssertEqual(spectrum.spectralUnit, .micrometres)
        XCTAssertEqual(spectrum.fluxUnit, .jansky)
        XCTAssertEqual(spectrum.pointCount, 20)
    }

    func testACatalogueIsNoSpectrum() throws {
        XCTAssertTrue(SpectrumFile.read(data: try Self.fixture("table-no-spectrum")).isEmpty)
    }

    // MARK: - Text

    func testACSVWithUnitsInItsNames() throws {
        let csv = "wavelength [nm],flux (Jy),err\n500,1.0,0.1\n501,1.1,0.1\n502,0.9,0.1\n"
        let spectrum = try XCTUnwrap(SpectrumFile.read(data: Data(csv.utf8)).first).spectrum
        XCTAssertEqual(spectrum.spectralUnit, .nanometres)
        XCTAssertEqual(spectrum.fluxUnit, .jansky)
        XCTAssertEqual(spectrum.segments.first?.uncertainty, [0.1, 0.1, 0.1])
    }

    func testAnECSVTable() throws {
        let ecsv = """
        # %ECSV 1.0
        # ---
        # datatype:
        # - {name: wave, unit: Angstrom, datatype: float64}
        # - {name: flux, unit: erg / (Angstrom cm2 s), datatype: float64}
        # - {name: ivar, unit: '', datatype: float64}
        wave flux ivar
        6560.0 1.0e-15 4.0e30
        6562.0 2.0e-15 4.0e30
        6564.0 1.0e-15 0.0
        """
        let spectrum = try XCTUnwrap(SpectrumFile.read(data: Data(ecsv.utf8)).first).spectrum
        XCTAssertEqual(spectrum.spectralUnit, .angstroms)
        XCTAssertEqual(spectrum.fluxUnit, .fLambdaCGS)
        let sigma = try XCTUnwrap(spectrum.segments.first?.uncertainty)
        XCTAssertEqual(sigma[0], 5e-16, accuracy: 1e-30)
        XCTAssertTrue(sigma[2].isNaN, "an inverse variance of 0 is no σ")
        XCTAssertEqual(spectrum.provenance.reader, "ECSV")
    }

    func testBareColumnsSayWhatTheyAssumed() throws {
        let text = "# a spectrum\n6000 1.0\n6001 1.2\n6002 0.8\n"
        let spectrum = try XCTUnwrap(SpectrumFile.read(data: Data(text.utf8)).first).spectrum
        XCTAssertEqual(spectrum.spectralUnit, .angstroms)
        XCTAssertEqual(spectrum.provenance.assumptions.count, 2, "the unit and the flux unit")
    }

    // MARK: - Shown in other units

    func testConvertingIsADisplayChangeThatKeepsTheOrder() throws {
        let spectrum = try XCTUnwrap(SpectrumFile.read(data: try Self.fixture("x1d-rows")).first).spectrum
        let ghz = try XCTUnwrap(spectrum.converted(spectral: .gigahertz, flux: .milliJansky))
        let axis = try XCTUnwrap(ghz.segments.first?.spectral)
        XCTAssertTrue(zip(axis, axis.dropFirst()).allSatisfy { $0 < $1 }, "a frequency axis still ascends")
        XCTAssertEqual(ghz.segments.first?.flux.last ?? 0, (spectrum.segments.first?.flux.first ?? 0) * 1000, accuracy: 1e-9,
                       "the shortest wavelength is now the highest frequency")
        XCTAssertNil(try XCTUnwrap(SpectrumFile.read(data: Self.espadons()).first).spectrum
            .converted(spectral: .angstroms, flux: .jansky), "a normalized flux has no Jy")
    }

    // MARK: - Helpers

    static func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "fits", subdirectory: "Fixtures")
            ?? Bundle.module.url(forResource: name, withExtension: "fits"))
        return try Data(contentsOf: url)
    }

    func testHeaderNumbersTakeFortranExponentsAndOnlyFiniteOnes() {
        var header = FITSHeader()
        header.add(FITSCard(keyword: "RESTFRQ", value: "1.5D+09", comment: ""))
        header.add(FITSCard(keyword: "EXPTIME", value: "NaN", comment: ""))
        header.add(FITSCard(keyword: "RA_TARG", value: "unknown", comment: ""))
        header.add(FITSCard(keyword: "RA", value: "150.5", comment: ""))
        header.add(FITSCard(keyword: "INSTMODE", value: "ORDER=42", comment: ""))
        let observation = SpectrumHeader.observation([header])
        XCTAssertEqual(observation.restFrequency, 1.5e9)
        XCTAssertNil(observation.exposure)
        XCTAssertEqual(observation.rightAscension, 150.5)
        XCTAssertNil(observation.resolvingPower)
    }

    func testATextCutAtTheLimitEndsAtAWholeLine() {
        let data = Data("1 2\n3 4 Å\n".utf8)
        let cut = data.count - 2   // inside the Å
        XCTAssertEqual(String(data: SpectrumFile.textHead(data, maxBytes: cut), encoding: .utf8), "1 2")
    }
}

/// Every reader keeps one contract, whatever it reads (plan 55: one
/// conformance suite for every `SpectrumReading`).
final class SpectrumReaderConformanceTests: XCTestCase {
    func testEveryReaderKeepsTheContract() throws {
        func wcs(_ ctype: String, from: String, step: String) -> Data {
            FITSBytes.image([FITSBytes.card("CTYPE1", "'\(ctype)'"), FITSBytes.card("CUNIT1", "'Angstrom'"),
                             FITSBytes.card("CRVAL1", from), FITSBytes.card("CDELT1", step), FITSBytes.card("CRPIX1", "1")],
                            rows: [[1, 2, 3, 4]])
        }
        let ecsv = """
        # %ECSV 1.0
        # ---
        # datatype:
        # - {name: wave, unit: Angstrom, datatype: float64}
        # - {name: flux, datatype: float64}
        wave flux
        4000 1
        4001 2
        4002 3
        """
        let files: [(String, Data)] = [
            ("espadons", SpectrumReaderTests.espadons()),
            ("x1d-echelle", try SpectrumReaderTests.fixture("x1d-echelle")),
            ("x1d-rows", try SpectrumReaderTests.fixture("x1d-rows")),
            ("csv", Data("wave,flux\n1.0,2\n1.1,3\n1.2,4\n".utf8)),
            ("ecsv", Data(ecsv.utf8)),
            ("WAVE", wcs("WAVE", from: "4000", step: "2")),
            ("WAVE-LOG", wcs("WAVE-LOG", from: "4000", step: "2")),
            ("spirou", try SpectrumReaderTests.fixture("spirou-2362486e-cut")),
            ("jcmt", try SpectrumReaderTests.fixture("jcmt-acsis-co21-cut")),
        ]
        for (name, data) in files {
            let choices = SpectrumFile.read(data: data)
            XCTAssertFalse(choices.isEmpty, name)
            assertContract(choices, name)
        }
    }

    private func assertContract(_ choices: [SpectrumChoice], _ name: String) {
        XCTAssertEqual(Set(choices.map(\.id)).count, choices.count, "\(name): choice ids are unique")
        for choice in choices {
            let s = choice.spectrum
            XCTAssertFalse(s.provenance.reader.isEmpty, name)
            XCTAssertFalse(s.provenance.detail.isEmpty, name)
            for segment in s.segments {
                XCTAssertTrue(zip(segment.spectral, segment.spectral.dropFirst()).allSatisfy { $0 < $1 }, "\(name): ascending")
                XCTAssertTrue(segment.spectral.allSatisfy { $0.isFinite && $0 > 0 }, "\(name): a place on the spectrum")
                XCTAssertEqual(segment.flux.count, segment.count, name)
                if let sigma = segment.uncertainty { XCTAssertEqual(sigma.count, segment.count, name) }
                for values in segment.extra.values { XCTAssertEqual(values.count, segment.count, name) }
            }
        }
    }

    /// Real archive products, when a folder of them is named in
    /// `VERBINAL_REAL_SPECTRA` — never in CI, where none is (tier 0.1).
    func testRealProductsWhenThereAreAny() throws {
        guard let folder = ProcessInfo.processInfo.environment["VERBINAL_REAL_SPECTRA"] else {
            throw XCTSkip("VERBINAL_REAL_SPECTRA names no folder of real products")
        }
        let urls = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)
            .filter { ["fits", "csv", "ecsv", "txt"].contains((Gzip.inner($0.lastPathComponent) as NSString).pathExtension.lowercased()) }
        XCTAssertFalse(urls.isEmpty)
        for url in urls {
            // As the viewers read it: a gzip uncompressed (QA 76 V2).
            let data = try Gzip.mapped(url)
            let choices = SpectrumFile.read(data: data, url: url)
            XCTAssertTrue(!choices.isEmpty || SpectrumFile.shapeNotRead(data: data) != nil,
                          "\(url.lastPathComponent): read, or said why not")
            assertContract(choices, url.lastPathComponent)
            // In parts: Swift 6.1 (CI's Xcode 16.4) cannot type-check it as one expression.
            let lines: [String] = choices.map { c -> String in
                let s = c.spectrum
                let range = s.spectralRange.map { String(format: "%.4g–%.4g", $0.lowerBound, $0.upperBound) } ?? "?"
                var line = "\(c.name) [\(s.provenance.reader)] \(s.pointCount) pts in \(s.segments.count) segs, \(range) \(s.spectralUnit.label), "
                line += "flux \(s.fluxUnit.label) (\(s.fluxUnit.kind.rawValue)), \(s.medium.rawValue)"
                if let correction = s.observation.frameCorrection {
                    line += ", \(correction.frame) \((correction.velocity ?? .nan) / 1000) km/s applied"
                }
                if !s.provenance.assumptions.isEmpty {
                    line += "; assumed: " + s.provenance.assumptions.joined(separator: "; ")
                }
                return line
            }
            print("[real] \(url.lastPathComponent): " + (choices.isEmpty ? "no spectrum" : lines.joined(separator: " | ")))
        }
    }
}

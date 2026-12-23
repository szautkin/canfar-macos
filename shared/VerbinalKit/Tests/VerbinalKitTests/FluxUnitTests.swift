// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// Flux units as the archives write them, and their conversions (plan 55
/// tier 0.2). The strings are the ones real products carry.
final class FluxUnitTests: XCTestCase {

    // MARK: - Reading units by their dimensions

    func testWhatArchivesWrite() throws {
        let stis = try XCTUnwrap(FluxUnit.parse("erg/s/cm**2/Angstrom"))   // HST _x1d
        XCTAssertEqual(stis.kind, .perWavelength)
        XCTAssertEqual(stis.scale, 1e7, accuracy: 1e-3)

        let sdss = try XCTUnwrap(FluxUnit.parse("1E-17 erg/cm^2/s/Ang"))    // SDSS BUNIT
        XCTAssertEqual(sdss.kind, .perWavelength)
        XCTAssertEqual(sdss.scale, 1e-10, accuracy: 1e-22)

        let jwst = try XCTUnwrap(FluxUnit.parse("Jy"))                      // JWST x1d FLUX
        XCTAssertEqual(jwst, .jansky)

        let surface = try XCTUnwrap(FluxUnit.parse("MJy/sr"))               // JWST SURF_BRIGHT
        XCTAssertEqual(surface.kind, .perFrequency)
        XCTAssertTrue(surface.perSolidAngle)
        XCTAssertEqual(surface.scale, 1e-20, accuracy: 1e-32)

        XCTAssertEqual(FluxUnit.parse("W m-2 um-1")?.kind, .perWavelength)
        XCTAssertEqual(FluxUnit.parse("W m-2 um-1")?.scale ?? 0, 1e6, accuracy: 1e-6)
        XCTAssertEqual(FluxUnit.parse("erg / (cm2 s Angstrom)")?.kind, .perWavelength)
        XCTAssertEqual(FluxUnit.parse("erg / (cm2 s Angstrom)")?.scale ?? 0, 1e7, accuracy: 1e-3)
        XCTAssertEqual(FluxUnit.parse("erg.cm-2.s-1.A-1")?.kind, .perWavelength)
        XCTAssertEqual(FluxUnit.parse("10**-17 erg/s/cm**2/Angstrom")?.scale ?? 0, 1e-10, accuracy: 1e-22)
        XCTAssertEqual(FluxUnit.parse("photons/s/cm^2/A")?.kind, .photonsPerWavelength)
        XCTAssertEqual(FluxUnit.parse("erg/s/cm2")?.kind, .integrated)
        XCTAssertEqual(FluxUnit.parse("mJy"), .milliJansky)
        XCTAssertEqual(FluxUnit.parse("uJy"), .microJansky)
        XCTAssertEqual(FluxUnit.parse("ABmag"), .abMagnitude)
    }

    func testCountsAndRelativeFluxesAreNotPhysical() throws {
        let net = try XCTUnwrap(FluxUnit.parse("Counts/s"))                 // HST NET
        XCTAssertEqual(net.kind, .other)
        XCTAssertFalse(net.isPhysical)
        XCTAssertEqual(FluxUnit.parse("")?.kind, .relative)                 // ESPaDOnS: no unit
        XCTAssertEqual(FluxUnit.parse("Normalized")?.kind, .relative)
        XCTAssertEqual(FluxUnit.parse("mag")?.kind, .other, "a magnitude of no named system is not taken for AB")
    }

    /// A radio spectrum's intensity is a temperature (plan 61, the person:
    /// "what would a scientist want?"): K was "not one known here: shown as
    /// relative". It is kept as the file writes it, converts within its kind
    /// (mK ↔ K), and never to a flux: that would need the telescope's
    /// efficiencies, which a file seldom gives.
    func testATemperatureIsKeptAsOneAndNeverTakenForAFlux() throws {
        let kelvin = try XCTUnwrap(FluxUnit.parse("K"))
        XCTAssertTrue(kelvin.isTemperature)
        XCTAssertEqual(kelvin.label, "K")
        XCTAssertFalse(kelvin.isPhysical, "not a flux")
        let milli = try XCTUnwrap(FluxUnit.parse("mK"))
        XCTAssertTrue(milli.isTemperature)
        XCTAssertEqual(try XCTUnwrap(FluxUnit.convert(250, from: milli, to: kelvin, atWavelength: 1.3e-3)), 0.25, accuracy: 1e-12)
        XCTAssertNil(FluxUnit.convert(1, from: kelvin, to: .jansky, atWavelength: 1.3e-3), "K to Jy needs the beam and the efficiencies")
        XCTAssertFalse(try XCTUnwrap(FluxUnit.parse("Counts/s")).isTemperature)
        XCTAssertFalse(FluxUnit.relative.isTemperature)
    }

    func testWhatIsNoUnitIsNil() {
        XCTAssertNil(FluxUnit.parse("parsecs per fortnight"))
        XCTAssertNil(FluxUnit.parse("erg/s/cm**2/"))
    }

    // MARK: - Converting

    func testAJanskyAt5500AngstromsInFLambda() throws {
        // Fλ[erg s⁻¹ cm⁻² Å⁻¹] = 2.99792458e-5 · Fν[Jy] / λ[Å]²
        let flambda = try XCTUnwrap(FluxUnit.convert(1, from: .jansky, to: .fLambdaCGS, atWavelength: 5500e-10))
        let expected: Double = 2.99792458e-5 / (5500.0 * 5500.0)
        XCTAssertEqual(flambda, expected, accuracy: 1e-22)
        let back = try XCTUnwrap(FluxUnit.convert(flambda, from: .fLambdaCGS, to: .jansky, atWavelength: 5500e-10))
        XCTAssertEqual(back, 1, accuracy: 1e-12)
    }

    func testABMagnitudes() throws {
        XCTAssertEqual(FluxUnit.convert(3631, from: .jansky, to: .abMagnitude, atWavelength: 5e-7) ?? .nan, 0, accuracy: 1e-12)
        XCTAssertEqual(FluxUnit.convert(1, from: .milliJansky, to: .abMagnitude, atWavelength: 5e-7) ?? .nan, 16.4, accuracy: 0.001)
        XCTAssertEqual(FluxUnit.convert(16.4, from: .abMagnitude, to: .milliJansky, atWavelength: 5e-7) ?? .nan, 1, accuracy: 0.001)
        XCTAssertNil(FluxUnit.convert(-1, from: .jansky, to: .abMagnitude, atWavelength: 5e-7), "no magnitude of a negative flux")
    }

    func testNuFNuIsLambdaFLambda() throws {
        let lambda = 2.2e-6
        let fl = 3e-15                                                       // erg s⁻¹ cm⁻² Å⁻¹
        let nufnu = try XCTUnwrap(FluxUnit.convert(fl, from: .fLambdaCGS, to: .nuFnuCGS, atWavelength: lambda))
        XCTAssertEqual(nufnu, fl * lambda * 1e10, accuracy: 1e-20)
    }

    func testPhotonsCarryHcOverLambda() throws {
        let lambda = 5e-7
        let photons = try XCTUnwrap(FluxUnit.convert(1e-13, from: .fLambdaCGS, to: .photonsCGS, atWavelength: lambda))
        let hc: Double = 6.626_070_15e-27 * 2.997_924_58e10
        let energy: Double = hc / (lambda * 100)    // erg per photon
        XCTAssertEqual(photons, 1e-13 / energy, accuracy: 1e-6)
    }

    func testOnlyLikeConvertsToLike() throws {
        let surface = try XCTUnwrap(FluxUnit.parse("MJy/sr"))
        let janskys = try XCTUnwrap(FluxUnit.parse("Jy/sr"))
        let counts = try XCTUnwrap(FluxUnit.parse("Counts/s"))
        XCTAssertNil(FluxUnit.convert(1, from: surface, to: .jansky, atWavelength: 1e-6), "a surface brightness is no flux")
        XCTAssertEqual(try XCTUnwrap(FluxUnit.convert(1, from: surface, to: janskys, atWavelength: 1e-6)), 1e6, accuracy: 1e-6)
        XCTAssertNil(FluxUnit.convert(1, from: .relative, to: .jansky, atWavelength: 1e-6))
        XCTAssertNil(FluxUnit.convert(1, from: counts, to: .jansky, atWavelength: 1e-6))
        XCTAssertEqual(FluxUnit.convert(2, from: counts, to: try XCTUnwrap(FluxUnit.parse("counts/s")),
                                        atWavelength: 1e-6), 2)
    }

    func testUncertainties() throws {
        // 10% of a flux is 0.1086 mag.
        let sigma = try XCTUnwrap(FluxUnit.convertUncertainty(0.1, of: 1, from: .milliJansky, to: .abMagnitude,
                                                              atWavelength: 5e-7))
        XCTAssertEqual(sigma, 0.108_574, accuracy: 1e-5)
        let back = try XCTUnwrap(FluxUnit.convertUncertainty(sigma, of: 16.4, from: .abMagnitude, to: .milliJansky,
                                                             atWavelength: 5e-7))
        XCTAssertEqual(back, 0.1, accuracy: 0.001)
        let linear = try XCTUnwrap(FluxUnit.convertUncertainty(0.2, of: 1, from: .jansky, to: .milliJansky, atWavelength: 5e-7))
        XCTAssertEqual(linear, 200, accuracy: 1e-9)
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// The spectral units the archive, the cube viewer and Spec Viewer share
/// (plan 55 tier 0.2). The first part came with them from the Search area.
final class SpectralUnitTests: XCTestCase {

    // MARK: - Same dimension

    func testMetresToNanometres() {
        XCTAssertEqual(SpectralConverter.convert(metres: 5e-7, to: .nanometres) ?? 0, 500, accuracy: 1e-6)
    }

    func testMetresToAngstroms() {
        XCTAssertEqual(SpectralConverter.convert(metres: 5e-7, to: .angstroms) ?? 0, 5000, accuracy: 1e-4)
    }

    func testMetresToMicrometres() {
        XCTAssertEqual(SpectralConverter.convert(metres: 2.2e-6, to: .micrometres) ?? 0, 2.2, accuracy: 1e-9)
    }

    func testMetresToCentimetres() {
        XCTAssertEqual(SpectralConverter.convert(metres: 1e-2, to: .centimetres) ?? 0, 1, accuracy: 1e-12)
    }

    // MARK: - Across dimensions

    func testMetresToHertzRadio() {
        // 21 cm → ~1.42 GHz.
        XCTAssertEqual(SpectralConverter.convert(metres: 0.21, to: .gigahertz) ?? 0, 1.4276, accuracy: 1e-3)
    }

    func testTheArchiveTableReadsAsTheWebClientDoes() {
        // 1 mm: CCDA's c gives 299.7925 GHz; CODATA's 299.792458.
        XCTAssertEqual(SpectralConverter.convert(metres: 1e-3, to: .gigahertz, constants: .ccda) ?? 0, 299.7925, accuracy: 1e-9)
        XCTAssertEqual(SpectralConverter.convert(metres: 1e-3, to: .gigahertz) ?? 0, 299.792458, accuracy: 1e-9)
    }

    func testMetresToElectronVoltsOptical() {
        XCTAssertEqual(SpectralConverter.convert(metres: 5e-7, to: .electronVolts) ?? 0, 2.48, accuracy: 0.01)
        XCTAssertEqual(SpectralConverter.convert(metres: 5e-7, to: .electronVolts, constants: .ccda) ?? 0, 2.48, accuracy: 0.01)
    }

    func testMetresToKiloElectronVoltsXray() {
        XCTAssertEqual(SpectralConverter.convert(metres: 1e-10, to: .kiloElectronVolts) ?? 0, 12.398, accuracy: 1e-3)
    }

    func testAUnitToItselfIsExact() {
        XCTAssertEqual(SpectralUnit.convert(6000, from: .angstroms, to: .angstroms), 6000)
        XCTAssertNil(SpectralUnit.convert(.nan, from: .angstroms, to: .angstroms))
    }

    func testWavenumberIsOneOverTheWavelength() {
        XCTAssertEqual(SpectralConverter.convert(metres: 1e-6, to: .perCentimetre) ?? 0, 10_000, accuracy: 1e-6)
        XCTAssertEqual(SpectralUnit.convert(10_000, from: .perCentimetre, to: .micrometres) ?? 0, 1, accuracy: 1e-12)
    }

    func testEveryUnitComesBackToWhereItStarted() {
        for unit in SpectralUnit.all {
            guard let value = SpectralConverter.convert(metres: 6.5628e-7, to: unit),
                  let metres = unit.metres(value) else { return XCTFail("\(unit.id) does not convert") }
            XCTAssertEqual(metres, 6.5628e-7, accuracy: 6.5628e-7 * 1e-12, unit.id)
        }
    }

    // MARK: - Guards

    func testNoPlaceOnTheSpectrumIsNil() {
        XCTAssertNil(SpectralConverter.convert(metres: 0, to: .nanometres))
        XCTAssertNil(SpectralConverter.convert(metres: -1e-9, to: .nanometres))
        XCTAssertNil(SpectralConverter.convert(metres: .infinity, to: .gigahertz))
        XCTAssertNil(SpectralUnit.gigahertz.metres(0))
    }

    // MARK: - Lists and lookup

    func testUnitLookupByID() {
        XCTAssertEqual(SpectralUnit.unit(withID: "nm")?.label, "nm")
        XCTAssertEqual(SpectralUnit.unit(withID: "NM")?.label, "nm", "Lookup is case-insensitive")
        XCTAssertNil(SpectralUnit.unit(withID: "parsecs"))
    }

    func testTheArchiveOffersTheWebClientsFourteen() {
        XCTAssertEqual(SpectralUnit.archiveUnits.count, 14)
        XCTAssertEqual(SpectralUnit.all.count, 16)
        XCTAssertEqual(Set(SpectralUnit.all.map(\.id)).count, 16, "ids are unique: they are kept in stores")
    }

    // MARK: - What files write

    func testUnitsAsFilesWriteThem() {
        XCTAssertEqual(SpectralUnit.parse("Angstroms"), .angstroms)
        XCTAssertEqual(SpectralUnit.parse("Angstrom"), .angstroms)
        XCTAssertEqual(SpectralUnit.parse("ANGSTROM"), .angstroms)
        XCTAssertEqual(SpectralUnit.parse("um"), .micrometres)
        XCTAssertEqual(SpectralUnit.parse("micron"), .micrometres)
        XCTAssertEqual(SpectralUnit.parse("µm"), .micrometres)
        XCTAssertEqual(SpectralUnit.parse("nm"), .nanometres)
        XCTAssertEqual(SpectralUnit.parse("m"), .metres)
        XCTAssertEqual(SpectralUnit.parse("GHz"), .gigahertz)
        XCTAssertEqual(SpectralUnit.parse("Hz"), .hertz)
        XCTAssertEqual(SpectralUnit.parse("keV"), .kiloElectronVolts)
        XCTAssertEqual(SpectralUnit.parse("cm-1"), .perCentimetre)
        XCTAssertEqual(SpectralUnit.parse("cm**-1"), .perCentimetre)
        XCTAssertEqual(SpectralUnit.parse("1/cm"), .perCentimetre)
    }

    func testAnUnnamedSpectralUnitIsMadeForIt() throws {
        let unit = try XCTUnwrap(SpectralUnit.parse("THz"))
        XCTAssertEqual(unit.dimension, .frequency)
        XCTAssertEqual(unit.factorFromBase, 1e12)
    }

    func testWhatIsNoSpectralUnitIsNil() {
        XCTAssertNil(SpectralUnit.parse(""))
        XCTAssertNil(SpectralUnit.parse("km/s"))
        XCTAssertNil(SpectralUnit.parse("Jy"))
        XCTAssertNil(SpectralUnit.parse("pixel"))
    }

    // MARK: - Doppler

    func testTheThreeConventionsAgreeAtLowSpeedAndPartAtHigh() throws {
        let rest = 6.5628e-7
        let slow = rest * (1 + 1e-5)
        let radio = try XCTUnwrap(Doppler.velocity(observed: slow, rest: rest, convention: .radio))
        let optical = try XCTUnwrap(Doppler.velocity(observed: slow, rest: rest, convention: .optical))
        let true_ = try XCTUnwrap(Doppler.velocity(observed: slow, rest: rest, convention: .relativistic))
        XCTAssertEqual(optical, 2997.92458, accuracy: 1e-6)
        XCTAssertEqual(radio, optical, accuracy: 0.05)
        XCTAssertEqual(true_, optical, accuracy: 0.05)

        let fast = rest * 1.5
        let c: Double = 299_792_458
        XCTAssertEqual(Doppler.velocity(observed: fast, rest: rest, convention: .optical) ?? 0, c / 2, accuracy: 1e-3)
        XCTAssertEqual(Doppler.velocity(observed: fast, rest: rest, convention: .radio) ?? 0, c / 3, accuracy: 1e-3)
    }

    func testAVelocityComesBackToItsWavelength() {
        for convention in VelocityConvention.allCases {
            for velocity in [-3e7, -1e3, 0, 2.5e4, 1e8] {
                let observed = Doppler.wavelength(velocity: velocity, rest: 2.1e-1, convention: convention)
                let back = observed.flatMap { Doppler.velocity(observed: $0, rest: 2.1e-1, convention: convention) }
                XCTAssertEqual(back ?? .nan, velocity, accuracy: 1e-6, "\(convention) \(velocity)")
            }
        }
    }

    func testRedshift() {
        XCTAssertEqual(Doppler.redshift(observed: 1.3e-6, rest: 6.5e-7) ?? 0, 1, accuracy: 1e-12)
        XCTAssertEqual(Doppler.observed(rest: 1.216e-7, redshift: 3) ?? 0, 4.864e-7, accuracy: 1e-18)
        XCTAssertNil(Doppler.observed(rest: 1e-7, redshift: -1))
    }

    func testFITSNamesItsConvention() {
        XCTAssertEqual(VelocityConvention(ctype: "VRAD"), .radio)
        XCTAssertEqual(VelocityConvention(ctype: "VOPT-F2W"), .optical)
        XCTAssertEqual(VelocityConvention(ctype: "VELO-LSR"), .relativistic)
        XCTAssertNil(VelocityConvention(ctype: "FREQ"))
    }

    // MARK: - Air and vacuum

    func testHAlphaAndSodiumInAirAndVacuum() {
        // NIST: Hα 6562.79 Å in air, 6564.61 in vacuum; Na D2 5889.950 in air, 5891.583 in vacuum.
        XCTAssertEqual(AirVacuum.air(fromVacuum: 6564.61e-10) * 1e10, 6562.79, accuracy: 0.01)
        XCTAssertEqual(AirVacuum.vacuum(fromAir: 6562.79e-10) * 1e10, 6564.61, accuracy: 0.01)
        XCTAssertEqual(AirVacuum.vacuum(fromAir: 5889.950e-10) * 1e10, 5891.583, accuracy: 0.002)
    }

    func testAirAndVacuumAreInverses() {
        for angstroms in stride(from: 2500.0, through: 25_000, by: 750) {
            let vacuum = angstroms * 1e-10
            XCTAssertEqual(AirVacuum.vacuum(fromAir: AirVacuum.air(fromVacuum: vacuum)), vacuum, accuracy: vacuum * 2e-9)
        }
    }

    func testBelowTheirRangeAirIsVacuum() {
        XCTAssertEqual(AirVacuum.air(fromVacuum: 1215.67e-10), 1215.67e-10)
    }
}

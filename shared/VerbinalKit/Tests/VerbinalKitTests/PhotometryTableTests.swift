// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// Photometry as a source (plan 55 2.10): flux points read from a table,
/// AB magnitudes as jansky, Vega refused, and sent to a run as ECSV.
final class PhotometryTableTests: XCTestCase {
    func testFluxDensitiesInACSVWithBandsAndErrors() throws {
        let text = """
        band,wavelength [um],flux [mJy],flux_err [mJy]
        "WISE W1",3.4,12.5,0.4
        2MASS J,1.235,20.1,0.6
        "WISE W2",4.6,9.0,
        """
        XCTAssertTrue(PhotometryTable.looksLikePhotometry(text))
        let table = try PhotometryTable.read(text: text)
        XCTAssertEqual(table.points.map(\.band), ["2MASS J", "WISE W1", "WISE W2"], "in order along the axis")
        XCTAssertEqual(table.points.map(\.spectral), [1.235, 3.4, 4.6])
        XCTAssertEqual(table.points.map(\.sigma), [0.6, 0.4, nil])
        XCTAssertEqual(table.spectralUnit.label, "μm")
        XCTAssertEqual(table.fluxUnit, .milliJansky)
        XCTAssertEqual(table.assumptions, [])
    }

    func testABMagnitudesBecomeJanskyAndSaySo() throws {
        let text = """
        filter wavelength(Angstrom) mag_ab mag_err
        u 3551 18.0 0.05
        g 4686 17.0 0.02
        """
        let table = try PhotometryTable.read(text: text)
        XCTAssertEqual(table.fluxUnit, .jansky)
        XCTAssertEqual(table.points[1].flux, 3631 * pow(10, -0.4 * 17.0), accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(table.points[1].sigma), table.points[1].flux * 0.4 * log(10) * 0.02, accuracy: 1e-12)
        XCTAssertEqual(table.assumptions.count, 1)
    }

    /// Plan 59 1.5 (S5): a `mag` column that does not say its system was
    /// taken for AB. It is refused, with the way out: the person says "AB".
    func testMagnitudesThatDoNotSayTheirSystemWaitForThePersonsWord() throws {
        let bare = "band,wavelength [um],mag,mag_err\nJ,1.235,10.0,0.02\nH,1.662,9.5,0.02\n"
        XCTAssertThrowsError(try PhotometryTable.read(text: bare)) { error in
            XCTAssertEqual(error as? PhotometryTable.Problem, .magnitudeSystemUnknown)
            XCTAssertEqual((error as? PhotometryTable.Problem)?.remedy, SourceFacts(magnitudes: .ab), "its way out: say AB")
        }
        let said = try PhotometryTable.read(text: bare, said: SourceFacts(magnitudes: .ab))
        XCTAssertEqual(said.fluxUnit, .jansky)
        XCTAssertEqual(said.points[0].flux, 3631 * pow(10, -0.4 * 10.0), accuracy: 1e-12)
        XCTAssertEqual(said.magnitudes, .said, "AB because the person said so, and shown so")

        let named = try PhotometryTable.read(text: "band,wavelength [um],abmag\nJ,1.235,10.0\nH,1.662,9.5\n")
        XCTAssertEqual(named.magnitudes, .read)
        let ecsv = """
        # %ECSV 1.0
        # ---
        # datatype:
        # - {name: band, datatype: string}
        # - {name: wavelength, unit: um, datatype: float64}
        # - {name: mag, unit: mag(AB), datatype: float64}
        # schema: astropy-2.0
        band wavelength mag
        J 1.235 10.0
        H 1.662 9.5
        """
        XCTAssertEqual(try PhotometryTable.read(text: ecsv).magnitudes, .read, "by its unit")
        XCTAssertNil(try PhotometryTable.read(text: "band,wavelength [um],flux [mJy]\nJ,1.2,1\nH,1.6,2\n").magnitudes,
                     "flux densities have no magnitudes to say")

        XCTAssertThrowsError(try PhotometryTable.read(text: "band,wavelength [um],vegamag\nJ,1.2,10\nH,1.6,9\n",
                                                      said: SourceFacts(magnitudes: .ab))) { error in
            XCTAssertEqual(error as? PhotometryTable.Problem, .vegaMagnitudes, "Vega stays refused, whatever is said")
            XCTAssertNil((error as? PhotometryTable.Problem)?.remedy)
        }
    }

    func testWhatIsNotPhotometryIsRefusedSayingWhy() {
        XCTAssertThrowsError(try PhotometryTable.read(text: "band,wavelength [um],vega_mag\nJ,1.2,10\nH,1.6,9\n")) { error in
            XCTAssertEqual(error as? PhotometryTable.Problem, .vegaMagnitudes)
        }
        XCTAssertThrowsError(try PhotometryTable.read(text: "band,wavelength,flux [Jy]\nJ,1.2,1\nH,1.6,2\n")) { error in
            XCTAssertEqual(error as? PhotometryTable.Problem, .noSpectralUnit)
        }
        XCTAssertThrowsError(try PhotometryTable.read(text: "band,wavelength [um],flux [Jy]\nJ,1.2,1\n")) { error in
            XCTAssertEqual(error as? PhotometryTable.Problem, .tooFewPoints(1))
        }
        XCTAssertFalse(PhotometryTable.looksLikePhotometry("wavelength [Angstrom],flux\n6500,1\n6600,2\n"),
                       "a spectrum's columns are a spectrum's")
    }

    func testItGoesToARunAsECSVTheSessionReadsBack() throws {
        let table = try PhotometryTable.read(text: "band,frequency [GHz],flux [Jy],err [Jy]\n\"ALMA B7\",345,0.05,0.005\n\"ALMA B3\",100,0.01,0.001\n")
        let ecsv = table.ecsv(meta: [("name", "betelgeuse.csv")])
        XCTAssertTrue(ecsv.hasPrefix("# %ECSV 1.0\n"))
        XCTAssertTrue(ecsv.contains("# - {name: frequency, unit: GHz, datatype: float64}"), ecsv)
        XCTAssertTrue(ecsv.contains("# - {name: flux, unit: Jy, datatype: float64}"), ecsv)
        XCTAssertTrue(ecsv.contains("\"ALMA B3\" 100.0 0.01 0.001\n"), ecsv)
        XCTAssertTrue(ecsv.contains("name: betelgeuse.csv"), ecsv)
    }
}

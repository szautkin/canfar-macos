// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

final class UnitConversionTests: XCTestCase {

    func testNormalizeWavelengthNm() throws {
        let metres = try normalizeToMetres("500nm")
        XCTAssertEqual(metres, 5e-7, accuracy: 1e-10)
    }

    func testNormalizeWavelengthUm() throws {
        let metres = try normalizeToMetres("1.5um")
        XCTAssertEqual(metres, 1.5e-6, accuracy: 1e-10)
    }

    func testNormalizeWavelengthAngstrom() throws {
        let metres = try normalizeToMetres("5000A")
        XCTAssertEqual(metres, 5e-7, accuracy: 1e-10)
    }

    func testNormalizeTimeSSeconds() throws {
        let seconds = try normalizeTimeValue("60", defaultUnit: .seconds)
        XCTAssertEqual(seconds, 60)
    }

    func testNormalizeTimeMinutes() throws {
        let seconds = try normalizeTimeValue("1m", defaultUnit: .seconds)
        XCTAssertEqual(seconds, 60)
    }

    func testNormalizeTimeHours() throws {
        let seconds = try normalizeTimeValue("2h", defaultUnit: .seconds)
        XCTAssertEqual(seconds, 7200)
    }

    func testPixelScaleArcsec() throws {
        let degrees = try normalizePixelScaleToDegrees("1")
        XCTAssertEqual(degrees, 1.0 / 3600.0, accuracy: 1e-10)
    }

    func testPixelScaleArcmin() throws {
        let degrees = try normalizePixelScaleToDegrees("1arcmin")
        XCTAssertEqual(degrees, 1.0 / 60.0, accuracy: 1e-10)
    }

    // MARK: - What cannot be read is refused, not searched as something else

    private func assertParseError(_ read: @autoclosure () throws -> Double, _ input: String,
                                  file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try read(), input, file: file, line: line) { error in
            guard case SearchError.parseError = error else {
                return XCTFail("\(input): \(error)", file: file, line: line)
            }
        }
    }

    func testAWavelengthThatIsNotOneIsRefused() {
        for input in ["", "abc", "nm", "5parsec", "0Hz", "-3keV", "inf"] {
            assertParseError(try normalizeToMetres(input), input)
        }
    }

    func testATimeThatIsNotOneIsRefused() {
        for input in ["", "abc", "h", "1w"] {
            assertParseError(try normalizeTimeValue(input, defaultUnit: .seconds), input)
        }
        assertParseError(try normalizeTimeValue("1", defaultUnit: .seconds, inheritedSuffix: "w"), "1 with unit w")
    }

    func testAPixelScaleThatIsNotOneIsRefused() {
        for input in ["", "abc", "arcsec", "1,5deg", "3parsec"] {
            assertParseError(try normalizePixelScaleToDegrees(input), input)
        }
    }
}

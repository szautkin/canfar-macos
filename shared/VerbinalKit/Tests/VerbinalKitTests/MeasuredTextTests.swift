// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

@testable import VerbinalKit
import XCTest

/// Plan 59 2.3 (U2, A7): a result said "3.77166 ± 0.120801 km / s" — six
/// figures whatever its σ; only a redshift was rounded.
final class MeasuredTextTests: XCTestCase {
    func testAValueIsRoundedToItsSigmaAtTwoFigures() {
        XCTAssertEqual(MeasuredText.said(3.77166, sigma: 0.120801), "3.77 ± 0.12")
        XCTAssertEqual(MeasuredText.said(656.32512, sigma: 0.0000203), "656.325120 ± 0.000020")
        XCTAssertEqual(MeasuredText.said(12345.6, sigma: 1234), "12300 ± 1200")
        XCTAssertEqual(MeasuredText.said(-2.94, sigma: 0.95), "-2.94 ± 0.95")
        XCTAssertEqual(MeasuredText.said(0.36921, sigma: 0.012, redshift: true), "0.369 ± 0.012")
        XCTAssertEqual(MeasuredText.said(-6.09125e-05, sigma: 0.000836302, redshift: true), "-0.00006 ± 0.00084")
    }

    func testWithoutASigmaOrWithNoneAtAll() {
        XCTAssertEqual(MeasuredText.said(2.93655, sigma: nil), "2.93655")
        XCTAssertEqual(MeasuredText.said(6.38672e-05, sigma: nil, redshift: true), "0.00006")
        XCTAssertEqual(MeasuredText.said(1.5, sigma: 0), "1.5 ± 0", "a σ of 0 is said, not rounded away")
        XCTAssertEqual(MeasuredText.said(1.5, sigma: .nan), "1.5")
    }

    func testVeryLargeOrSmallTakesOutItsPowerOfTen() {
        XCTAssertEqual(MeasuredText.said(3.1e-15, sigma: 2.0e-16), "(3.10 ± 0.20) × 10⁻¹⁵")
        XCTAssertEqual(MeasuredText.said(2.5e7, sigma: 3e5), "(2.500 ± 0.030) × 10⁷")
    }

    /// Seen live 2026-11-12: the fit's "Centre's σ from the errors alone"
    /// read "2.41264e-05" — a σ at six figures, in a notation the rest of
    /// the result does not use.
    func testAValueWithoutASigmaIsNeverInENotation() {
        XCTAssertEqual(MeasuredText.said(2.41264e-05, sigma: nil), "2.41264 × 10⁻⁵")
        XCTAssertEqual(MeasuredText.said(3.2e7, sigma: nil), "3.2 × 10⁷")
        XCTAssertEqual(MeasuredText.said(666.745, sigma: nil), "666.745")
        XCTAssertEqual(MeasuredText.said(0.00123, sigma: nil), "0.00123")
    }

    func testAValueThatIsItselfASigmaHasTwoFigures() {
        XCTAssertEqual(MeasuredText.said(uncertainty: 2.41264e-05), "2.4 × 10⁻⁵")
        XCTAssertEqual(MeasuredText.said(uncertainty: 0.000622978), "6.2 × 10⁻⁴", "from 10⁻⁴ down, as a value with its σ")
        XCTAssertEqual(MeasuredText.said(uncertainty: 0.00152), "0.0015")
        XCTAssertEqual(MeasuredText.said(uncertainty: 0.0596), "0.060")
        XCTAssertEqual(MeasuredText.said(uncertainty: 25.82), "26")
        XCTAssertEqual(MeasuredText.said(uncertainty: 1234.5), "1200")
        XCTAssertEqual(MeasuredText.said(uncertainty: 0), "0")
    }

    func testUnitsAsTheAppWritesThem() {
        XCTAssertEqual(MeasuredText.unit("km / s"), "km/s")
        XCTAssertEqual(MeasuredText.unit("Angstrom"), "Å")
        XCTAssertEqual(MeasuredText.unit("erg / (s cm2 Angstrom)"), "erg s⁻¹ cm⁻² Å⁻¹")
        XCTAssertEqual(MeasuredText.unit("erg / (s cm2)"), "erg s⁻¹ cm⁻²")
        XCTAssertEqual(MeasuredText.unit("Counts/s Angstrom"), "Counts/s Angstrom", "one it does not name, as given")
        XCTAssertEqual(MeasuredText.unit(nil), "")
    }

    func testAValueNearZeroTakesItsPowerFromItsSigma() {
        XCTAssertEqual(MeasuredText.said(0.00005, sigma: 0.5), "0.00 ± 0.50")
        XCTAssertEqual(MeasuredText.said(5.0, sigma: 1e-12), "5.0000000000000 ± 0.0000000000010", "no × 10⁰")
    }

    func testRoundingUpToAPowerOfTenKeepsItsFiguresAndNotation() {
        XCTAssertEqual(MeasuredText.said(1.234, sigma: 0.0996), "1.23 ± 0.10")
        XCTAssertEqual(MeasuredText.said(uncertainty: 9.96e-5), "1.0 × 10⁻⁴")
        XCTAssertEqual(MeasuredText.said(999999.9, sigma: nil), "1 × 10⁶")
        XCTAssertEqual(MeasuredText.said(9.999999e7, sigma: nil), "1 × 10⁸")
    }

    func testExtremesAreSaidWithoutATrap() {
        XCTAssertEqual(MeasuredText.said(1e200, sigma: 1e-200), "1 × 10²⁰⁰ ± 1.0 × 10⁻²⁰⁰")
        XCTAssertEqual(MeasuredText.said(1e-200, sigma: 1e200), "(0.0 ± 1.0) × 10²⁰⁰")
        XCTAssertFalse(MeasuredText.said(.leastNonzeroMagnitude, sigma: .leastNonzeroMagnitude).isEmpty)
        XCTAssertFalse(MeasuredText.said(uncertainty: .leastNonzeroMagnitude).isEmpty)
    }

    func testAVelocityUnitsIdIsSaidAsKmPerSecond() {
        let velocity = SpectralUnit.velocity(.init(rest: 6.5628e-7, convention: .optical, offset: 0, frame: "LSRK"))
        XCTAssertEqual(MeasuredText.unit(velocity.id), "km/s")
    }
}

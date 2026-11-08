// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

@testable import VerbinalKit
import XCTest

/// Where a line fit starts in a band (plan 55 2.6, the person's idea of
/// 2026-11-09): the band's strongest departures from its edges' line, as
/// the recipe's own first guess finds them.
final class Spectrum1DPeaksTests: XCTestCase {
    private func spectrum(_ flux: (Double) -> Double) -> Spectrum1D {
        let x = stride(from: 6540.0, through: 6590.0, by: 0.25).map { $0 }
        return Spectrum1D(spectralUnit: .angstroms, fluxUnit: .fLambdaCGS,
                          segments: [.make(spectral: x, flux: x.map(flux))!],
                          provenance: .init(reader: "test", hdu: nil, detail: "synthetic"))!
    }

    private func gaussian(_ x: Double, _ centre: Double, _ sigma: Double) -> Double {
        exp(-0.5 * pow((x - centre) / sigma, 2))
    }

    func testAnEmissionLineOnASlopeStartsAtItsPeak() {
        let line = spectrum { 1 + 0.01 * ($0 - 6565) + 2 * self.gaussian($0, 6563, 1.5) }
        XCTAssertEqual(line.strongestDepartures(in: 6545...6585, count: 1), [6563])
    }

    func testAnAbsorptionLineStartsAtItsTrough() {
        let line = spectrum { 1 - 0.6 * self.gaussian($0, 6557.5, 1.2) }
        XCTAssertEqual(line.strongestDepartures(in: 6545...6585, count: 1), [6557.5])
    }

    func testTwoLinesStartAtBothTheStrongerFirst() {
        let pair = spectrum { 1 + 0.7 * self.gaussian($0, 6558, 1.2) + 1.0 * self.gaussian($0, 6570, 1.6) }
        XCTAssertEqual(pair.strongestDepartures(in: 6545...6585, count: 2), [6570, 6558])
    }

    func testABandWithTooFewPointsSuggestsNothing() {
        let line = spectrum { 1 + self.gaussian($0, 6563, 1.5) }
        XCTAssertEqual(line.strongestDepartures(in: 6563...6563.75, count: 1), [])
        XCTAssertEqual(line.strongestDepartures(in: 6545...6585, count: 0), [])
    }
}

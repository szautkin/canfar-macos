// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// The plot's arithmetic (plan 55 tier 1.2): an envelope that keeps every
/// narrow feature, ticks a person reads at a glance, and a range that a
/// cosmic ray does not flatten.
final class PlotTests: XCTestCase {

    // MARK: - Envelope

    func testEveryNarrowLineSurvivesTheFullView() throws {
        let n = 200_000
        let x = (0..<n).map { 3700 + 6800 * Double($0) / Double(n) }
        var y = Array(repeating: 1.0, count: n)
        let lines = stride(from: 1000, to: n - 10, by: 1999).map { $0 }
        for start in lines { for j in 0..<3 { y[start + j] = 0.2 } }
        y[n / 2 + 7] = 3.0
        let envelope = SeriesEnvelope(x: x, y: y)
        guard case .columns(let columns) = envelope.rendering(over: x[0]...x[n - 1], columns: 1000) else {
            return XCTFail("200,000 points in 1,000 columns are columns")
        }
        let width = (x[n - 1] - x[0]) / 1000
        for start in lines {
            // A line straddling a column's edge shows in both: each is seen in at least one.
            let seen = (start..<start + 3).contains { i in
                (columns[min(999, Int((x[i] - x[0]) / width))]?.low ?? 1) < 0.5
            }
            XCTAssertTrue(seen, "the line at \(start) is lost")
        }
        XCTAssertEqual(columns.compactMap { $0?.high }.max(), 3.0, "the one-point spike is kept")
    }

    func testColumnsAgreeWithAPlainScan() {
        var generator = SeededGenerator(seed: 7)
        func random() -> Double { generator.uniform() }
        let n = 5000
        var x: [Double] = [], value = 0.0
        for _ in 0..<n { value += 0.1 + random(); x.append(value) }       // uneven spacing
        let y = (0..<n).map { i in i % 97 == 0 ? Double.nan : random() * 10 - 5 }
        let envelope = SeriesEnvelope(x: x, y: y)
        for (lo, hi, columns) in [(x[0], x[n - 1], 300), (x[100], x[3000], 777), (x[17], x[2017], 40)] {
            guard case .columns(let result) = envelope.rendering(over: lo...hi, columns: columns) else {
                XCTFail("columns expected"); continue
            }
            XCTAssertEqual(result.count, columns)
            let width = (hi - lo) / Double(columns)
            for (c, column) in result.enumerated() {
                let a = lo + Double(c) * width, b = c == columns - 1 ? hi.nextUp : lo + Double(c + 1) * width
                let inside = zip(x, y).filter { $0.0 >= a && $0.0 < b && $0.1.isFinite }.map(\.1)
                if inside.isEmpty {
                    XCTAssertNil(column, "column \(c)")
                } else {
                    XCTAssertEqual(column?.low, inside.min(), "column \(c)")
                    XCTAssertEqual(column?.high, inside.max(), "column \(c)")
                    XCTAssertEqual(column?.first, inside.first, "column \(c)")
                    XCTAssertEqual(column?.last, inside.last, "column \(c)")
                }
            }
        }
    }

    func testAGapIsAGapNotAValue() {
        let x = (0..<1000).map(Double.init)
        let y = (0..<1000).map { (400..<600).contains($0) ? Double.nan : 1.0 }
        guard case .columns(let columns) = SeriesEnvelope(x: x, y: y).rendering(over: 0...999, columns: 100) else {
            return XCTFail("columns expected")
        }
        XCTAssertTrue(columns[45] == nil && columns[55] == nil, "nothing finite: nothing drawn")
        XCTAssertNotNil(columns[10])
    }

    func testFewPointsAreDrawnAsTheyAreWithOneBeyondEachEnd() {
        let envelope = SeriesEnvelope(x: [1, 2, 3, 4, 5, 6], y: [1, 2, 3, 4, 5, 6])
        guard case .points(let points) = envelope.rendering(over: 2.5...4.5, columns: 500) else {
            return XCTFail("points expected")
        }
        XCTAssertEqual(points.map(\.x), [2, 3, 4, 5])
    }

    func testExtremesOverARange() {
        let envelope = SeriesEnvelope(x: [1, 2, 3, 4], y: [5, .nan, -2, 7])
        XCTAssertEqual(envelope.extremes(over: 1...3), -2...5)
        XCTAssertNil(envelope.extremes(over: 1.5...2.5), "only a gap there")
    }

    // MARK: - Axis

    func testTicksOfOneTwoOrFive() {
        let axis = PlotAxis(range: 0...10, approximately: 5)
        XCTAssertEqual(axis.ticks, [0, 2, 4, 6, 8, 10])
        XCTAssertEqual(axis.step, 2)
        XCTAssertEqual(PlotAxis(range: 6552...6574, approximately: 6).ticks, [6555, 6560, 6565, 6570])
        XCTAssertEqual(PlotAxis(range: 0.3...0.92, approximately: 6).step, 0.1, accuracy: 1e-12)
    }

    func testSmallFluxesAreWrittenInAPowerOfTen() {
        let axis = PlotAxis(range: 1e-15...4.2e-15, approximately: 4)
        XCTAssertEqual(axis.exponent, -15)
        XCTAssertEqual(axis.ticks.map(axis.label), ["1", "2", "3", "4"])
        XCTAssertEqual(axis.title("Flux", unit: "erg s⁻¹ cm⁻² Å⁻¹"), "Flux (10⁻¹⁵ erg s⁻¹ cm⁻² Å⁻¹)")
        let wavelength = PlotAxis(range: 4000...7000, approximately: 6)
        XCTAssertEqual(wavelength.exponent, 0)
        XCTAssertEqual(wavelength.title("Wavelength", unit: "Å"), "Wavelength (Å)")
        XCTAssertEqual(PlotAxis(range: 0.5...0.55, approximately: 5).label(0.52), "0.52")
    }

    func testAnEmptyRangeStillHasAnAxis() {
        XCTAssertEqual(PlotAxis(range: 3...3, approximately: 5).ticks, [3])
    }

    func testAHairOfRoundingDropsNoTickAndAddsNoDecimal() {
        XCTAssertEqual(PlotAxis(range: 0.28...0.35, approximately: 7).ticks.first ?? 0, 0.28, accuracy: 1e-12)
        XCTAssertEqual(PlotAxis(range: 0...6e-5, approximately: 6).decimals, 0)
        XCTAssertEqual(PlotAxis(range: -1...1, approximately: 4).label(-1e-18), "0.0")
    }

    func testARangeNextToNothingIsNoAxisToCount() {
        XCTAssertEqual(PlotAxis(range: 0...1e-323, approximately: 10).ticks, [0])
        XCTAssertEqual(PlotAxis(range: 0...1e-320, approximately: 1000).step, 0)
    }

    func testViewsThatHoldNothingDrawNothing() {
        let envelope = SeriesEnvelope(x: [1, 2, 3], y: [1, 2, 3])
        for range in [-Double.infinity...2, -Double.greatestFiniteMagnitude...Double.greatestFiniteMagnitude, 10...20, -5...0] {
            XCTAssertEqual(envelope.rendering(over: range, columns: 100), .points([]), "\(range)")
        }
        XCTAssertEqual(envelope.rendering(over: 1...3, columns: .max), .points([(1, 1), (2, 2), (3, 3)]))
    }

    func testPointsAtTheSamePlaceAsTheEndAreAllDrawn() {
        let envelope = SeriesEnvelope(x: [1, 2, 3, 3, 3, 4, 5], y: [1, 2, 3, 4, 5, 6, 7])
        guard case .points(let points) = envelope.rendering(over: 2...3, columns: 100) else { return XCTFail("points") }
        XCTAssertEqual(points.map(\.x), [1, 2, 3, 3, 3, 4])
    }

    /// Long gaps at every alignment: the first and last values are those a plain scan finds.
    func testFirstAndLastAcrossGapsAgreeWithAPlainScan() {
        let n = 1500
        let y = (0..<n).map { (100..<700).contains($0) || (900..<1400).contains($0) || $0 % 5 == 0 ? Double.nan : Double($0) }
        let envelope = SeriesEnvelope(x: (0..<n).map(Double.init), y: y)
        for start in stride(from: 0, to: n, by: 37) {
            for end in stride(from: start + 1, through: n, by: 41) {
                let finite = y[start..<end].filter(\.isFinite)
                let column = envelope.column(start..<end)
                XCTAssertEqual(column?.first, finite.first, "\(start)..<\(end)")
                XCTAssertEqual(column?.last, finite.last, "\(start)..<\(end)")
                XCTAssertEqual(column?.low, finite.min())
                XCTAssertEqual(column?.high, finite.max())
            }
        }
    }

    // MARK: - Range

    func testACosmicRayDoesNotFlattenTheSpectrum() throws {
        var highs = Array(repeating: 1.1, count: 1000)
        let lows = Array(repeating: 0.9, count: 1000)
        highs[500] = 400
        let range = try XCTUnwrap(PlotRange.robust(lows: lows, highs: highs))
        XCTAssertLessThan(range.upperBound, 2)
        XCTAssertGreaterThanOrEqual(range.upperBound, 1.1, "the signal stays in view")
        XCTAssertLessThan(range.lowerBound, 0.9)
        XCTAssertGreaterThan(range.lowerBound, 0.5)
    }
}

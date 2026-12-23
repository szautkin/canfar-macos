// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import VerbinalKit

/// Ticket 001: `FITSParser.autoCut` must never crash on degenerate pixel
/// arrays — all-non-finite (samples becomes empty) returns the (0,1)
/// fallback, and a single finite value returns a sane, ordered range
/// rather than force-unwrapping `samples.first!`/`.last!`.
final class FITSAutoCutTests: XCTestCase {

    func testAllNonFiniteReturnsFallback() {
        let pixels: [Float] = [.nan, .infinity, -.infinity, .nan]
        let (lo, hi) = FITSParser.autoCut(pixels: pixels)
        XCTAssertEqual(lo, 0)
        XCTAssertEqual(hi, 1)
    }

    func testEmptyInputReturnsFallback() {
        let (lo, hi) = FITSParser.autoCut(pixels: [])
        XCTAssertEqual(lo, 0)
        XCTAssertEqual(hi, 1)
    }

    func testSingleFiniteValueReturnsSaneRange() {
        // One finite value: median == value, sigma == 0, and every fallback
        // collapses to the (minSample, maxSample) tail.
        let (lo, hi) = FITSParser.autoCut(pixels: [42])
        XCTAssertEqual(lo, 42)
        XCTAssertEqual(hi, 42)
    }

    func testUniformValuesAreCutFromEndToEnd() {
        // 0…99, ten of each: two sigma below the median and five above are past both ends.
        var pixels: [Float] = []
        for i in 0..<1000 { pixels.append(Float(i % 100)) }
        let (lo, hi) = FITSParser.autoCut(pixels: pixels)
        XCTAssertEqual(lo, 0)
        XCTAssertEqual(hi, 99)
    }

    func testANormalSkyIsCutTwoSigmaBelowItsMedian() {
        // The quantiles of a normal sky of mean 100 and sigma 10, so no chance comes into it.
        let pixels: [Float] = (0..<10_000).map { i in
            let p = (Double(i) + 0.5) / 10_000
            var low = -8.0, high = 8.0
            for _ in 0..<50 {
                let mid = (low + high) / 2
                if 0.5 * (1 + erf(mid / 2.0.squareRoot())) < p { low = mid } else { high = mid }
            }
            return Float(100 + 10 * low)
        }
        let (lo, hi) = FITSParser.autoCut(pixels: pixels)
        XCTAssertEqual(lo, 80, accuracy: 0.5)
        // Five sigma above is past the brightest pixel.
        XCTAssertEqual(hi, pixels[pixels.count - 1])
    }
}

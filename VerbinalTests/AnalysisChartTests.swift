// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// A run's chart (plan 55 2.9.3, 2.10): a fit's model and residuals as
/// they are; a continuum's scaled to the continuum — seen live, a 6 Jy line
/// flattened a 0.03 Jy continuum, and the normalized spectrum ran to 200.
final class AnalysisChartTests: XCTestCase {
    private func envelope(_ series: [String: ([Double], [Double])]) throws -> AnalysisEnvelope {
        let fields = series.map { name, xy in
            "\"\(name)\":{\"x\":[\(xy.0.map { "\($0)" }.joined(separator: ","))],\"y\":[\(xy.1.map { "\($0)" }.joined(separator: ","))]}"
        }.joined(separator: ",")
        let json = #"{"analysis":"spec_x","version":"1.0.0","status":"ok","values":{},"series":{\#(fields)},"products":{},"warnings":[]}"#
        return try JSONDecoder().decode(AnalysisEnvelope.self, from: Data(json.utf8))
    }

    func testAContinuumIsScaledToItselfAndItsStrongLinesRunOffTheTop() throws {
        let x = (0..<200).map(Double.init)
        let continuum = x.map { _ in 0.03 }
        var flux = x.map { 0.03 + 0.001 * sin($0) }
        flux[120] = 6.0
        var normalized = flux.map { $0 / 0.03 }
        normalized[121] = 150
        let drawn = try XCTUnwrap(AnalysisFitChart.drawable(try envelope(
            ["flux": (x, flux), "continuum": (x, continuum), "normalized": (x, normalized)])))
        XCTAssertEqual(drawn.reference, 1)
        let upper = try XCTUnwrap(drawn.upperDomain)
        XCTAssertTrue(upper.contains(0.03) && upper.upperBound < 1, "\(upper)")
        let below = try XCTUnwrap(drawn.belowDomain)
        XCTAssertTrue(below.contains(1) && below.upperBound < 2, "\(below)")
    }

    func testAFitIsDrawnWhole() throws {
        let x = (0..<50).map(Double.init)
        let drawn = try XCTUnwrap(AnalysisFitChart.drawable(try envelope(
            ["model": (x, x.map { 1 + exp(-($0 - 25) * ($0 - 25) / 8) }), "residuals": (x, x.map { _ in 0.01 })])))
        XCTAssertEqual(drawn.reference, 0)
        XCTAssertNil(drawn.upperDomain)
        XCTAssertNil(drawn.belowDomain)
        XCTAssertEqual(drawn.data?.y.count, 50, "the data is the model plus the residuals")
    }

    /// A calibrated flux is far below 1e-12: its scale comes from the values.
    func testACalibratedFluxIsScaledToItsBulk() throws {
        var flux = (0..<100).map { 1e-17 * (1 + Double($0) * 1e-3) }
        flux[50] = 1e-14
        let domain = try XCTUnwrap(AnalysisFitChart.bulk(flux, including: []))
        XCTAssertTrue(domain.contains(1.05e-17) && domain.upperBound < 2e-17, "\(domain)")
    }

    func testValuesAllWithinTheirBulkNeedNoScale() {
        XCTAssertNil(AnalysisFitChart.bulk((0..<100).map { 1 + Double($0) * 1e-3 }, including: [1]))
        XCTAssertNil(AnalysisFitChart.bulk([1, 2, 3], including: [1]), "too few to say")
    }
}

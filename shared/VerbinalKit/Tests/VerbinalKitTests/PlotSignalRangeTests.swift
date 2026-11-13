// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

@testable import VerbinalKit
import XCTest

/// Plan 59 3.3 (U10): at full view the automatic flux range of a normalized
/// ESPaDOnS spectrum of Betelgeuse ran −3…4: one noisy order set it. The
/// range comes from where the spectrum has signal.
final class PlotSignalRangeTests: XCTestCase {
    /// Thirty orders near 1 with lines down to 0.3, and two at the blue end of noise.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
    }

    private func betelgeuseLike() -> [[Double]] {
        var generator = Seeded(state: 59)
        var orders: [[Double]] = []
        for order in 0..<32 {
            orders.append((0..<3000).map { i in
                if order < 2 { return 1 + Double.random(in: -4...4, using: &generator) }
                let line = i % 300 < 20 ? 0.7 * sin(Double(i % 300) / 20 * .pi) : 0
                return 1 - line + Double.random(in: -0.02...0.02, using: &generator)
            })
        }
        return orders
    }

    func testOneNoisyOrderDoesNotSetTheRange() throws {
        let all = betelgeuseLike().flatMap { $0 }
        let before = try XCTUnwrap(PlotRange.robust(lows: all, highs: all))
        XCTAssertGreaterThan(before.upperBound - before.lowerBound, 5, "the rule it had: the noisy orders set it")
        let range = try XCTUnwrap(PlotRange.signal(segments: betelgeuseLike()))
        XCTAssertGreaterThan(range.lowerBound, -0.2, "\(range)")
        XCTAssertLessThan(range.upperBound, 1.35, "\(range)")
        XCTAssertLessThan(range.lowerBound, 0.35, "the lines' depths are in it")
        XCTAssertGreaterThan(range.upperBound, 1.0, "the continuum is in it")
    }

    /// The real thing, seen live 2026-11-12 after the model's test passed:
    /// Betelgeuse's own orders — its blue ones noise, every other one deep
    /// in molecular bands — still ran −0.6…1.7 at full view. Their bands
    /// widen an order's spread as much as noise does; its point-to-point
    /// scatter tells them apart.
    func testTheRealOrdersOfBetelgeuseKeepToWhereItHasSignal() throws {
        struct Order: Decodable { let flux: [Double?]; let sigma: [Double?] }
        struct Orders: Decodable { let orders: [Order] }
        let url = try XCTUnwrap(Bundle.module.url(forResource: "espadons-betelgeuse-orders.json", withExtension: nil,
                                                  subdirectory: "Fixtures"))
        let orders = try JSONDecoder().decode(Orders.self, from: Data(contentsOf: url)).orders
        XCTAssertEqual(orders.count, 37)
        let flux = orders.map { $0.flux.map { $0 ?? .nan } }
        let sigma = orders.map { $0.sigma.map { $0 ?? .nan } }
        let range = try XCTUnwrap(PlotRange.signal(segments: flux, uncertainties: sigma))
        XCTAssertGreaterThan(range.lowerBound, -0.15, "\(range)")
        XCTAssertLessThan(range.upperBound, 1.4, "\(range)")
        XCTAssertLessThan(range.lowerBound, 0.2, "the bands' depths are in it: \(range)")
        XCTAssertGreaterThan(range.upperBound, 1.0, "the continuum is in it: \(range)")
    }

    /// Flux-calibrated, a hot star's blue orders are brightest and its red
    /// ones faint, with S/N 300 and 30: none is noise, and the faint end
    /// stays in sight — a share of the typical S/N would have dropped it.
    func testABrightBlueEndDoesNotHideAFaintRedOne() throws {
        var generator = Seeded(state: 7)
        let orders = (0..<10).map { order -> (flux: [Double], sigma: [Double]) in
            let level = order < 5 ? 10.0 : 1.0, sigma = order < 5 ? 10.0 / 300 : 1.0 / 30
            return ((0..<500).map { _ in level + Double.random(in: -1.7...1.7, using: &generator) * sigma },
                    Array(repeating: sigma, count: 500))
        }
        let range = try XCTUnwrap(PlotRange.signal(segments: orders.map(\.flux), uncertainties: orders.map(\.sigma)))
        XCTAssertLessThan(range.lowerBound, 1.0, "the faint red orders are in it: \(range)")
        XCTAssertGreaterThan(range.upperBound, 10.0, "and the bright blue ones: \(range)")
    }

    func testOneSpectrumAloneIsItsOwnRange() throws {
        let values = (0..<1000).map { 2 + sin(Double($0) / 50) }
        let range = try XCTUnwrap(PlotRange.signal(segments: [values]))
        XCTAssertEqual(range.lowerBound, 1, accuracy: 0.15)
        XCTAssertEqual(range.upperBound, 3, accuracy: 0.15)
        XCTAssertNil(PlotRange.signal(segments: [[.nan, .nan]]))
    }
}

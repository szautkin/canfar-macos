// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// The launchpad's rows (plan 69 D6): five across at any Mac window's width,
/// the tiles narrowing; a row wraps only where five cannot fit, into even,
/// centred lines. Seen on screen, 2026-11-18: at about 880 points a row of
/// five broke into four and one, Search alone on its line.
@MainActor
final class LandingLayoutTests: XCTestCase {
    func testAMacWindowAlwaysHasFiveAcross() {
        for width: CGFloat in [880, 900, 1000, 1100, 1600] {
            let layout = LandingView.layout(width)
            XCTAssertEqual(layout.columns, 5, "\(width)")
            XCTAssertGreaterThanOrEqual(layout.tileWidth, LandingView.narrowestTile, "\(width)")
            XCTAssertLessThanOrEqual(layout.tileWidth, LandingView.tileWidth, "\(width)")
            let row = 5 * layout.tileWidth + 4 * LandingView.gutter + 2 * LandingView.margin
            XCTAssertLessThanOrEqual(row, width, "five fit in \(width)")
        }
        XCTAssertEqual(LandingView.layout(1600).tileWidth, LandingView.tileWidth, "full size when there is room")
    }

    func testANarrowScreenTakesFewerColumnsDownToTwo() {
        XCTAssertEqual(LandingView.layout(390).columns, 2, "an iPhone")
        XCTAssertEqual(LandingView.layout(0).columns, 2, "the first layout pass")
        XCTAssertEqual(LandingView.layout(720).columns, 4)
    }

    func testARowWrapsIntoEvenLinesNeverOneLeftAlone() {
        let five = Array(1...5)
        XCTAssertEqual(LandingView.lines(five, columns: 5), [five])
        XCTAssertEqual(LandingView.lines(five, columns: 4), [[1, 2, 3], [4, 5]])
        XCTAssertEqual(LandingView.lines(five, columns: 3), [[1, 2, 3], [4, 5]])
        XCTAssertEqual(LandingView.lines(five, columns: 2), [[1, 2], [3, 4], [5]])
        XCTAssertEqual(LandingView.lines([1, 2, 3], columns: 4), [[1, 2, 3]])
        XCTAssertEqual(LandingView.lines([Int](), columns: 4), [])
        for row in LandingView.rows(aiGuide: true) + LandingView.rows(aiGuide: false) {
            for columns in 2...5 {
                let lines = LandingView.lines(row, columns: columns)
                XCTAssertEqual(lines.flatMap { $0 }, row, "every tile, in order")
                XCTAssertLessThanOrEqual((lines.map(\.count).max() ?? 0) - (lines.map(\.count).min() ?? 0), 1, "even")
            }
        }
    }
}

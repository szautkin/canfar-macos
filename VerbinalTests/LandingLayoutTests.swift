// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// The launchpad's tiles (plan 69 D6) flow as a wrapping flex box does, at
/// full size: four to a line, three in a narrower window, then two (the
/// person, 2026-11-18, after rows of five broke into four and one, and then
/// were squeezed to keep five).
@MainActor
final class LandingLayoutTests: XCTestCase {
    func testFourToALineThenThreeThenTwo() {
        for width: CGFloat in [880, 885, 900, 1200, 2400] {
            XCTAssertEqual(LandingView.columnCount(width), 4, "\(width): four, never more")
        }
        XCTAssertEqual(LandingView.columnCount(700), 3)
        XCTAssertEqual(LandingView.columnCount(500), 2)
        XCTAssertEqual(LandingView.columnCount(390), 2, "an iPhone: two at the least")
        XCTAssertEqual(LandingView.columnCount(0), 2, "the first layout pass")
        let four = 4 * LandingView.tileWidth + 3 * LandingView.gutter
        XCTAssertLessThanOrEqual(four, MainWindowSize.minWidth, "a window as narrow as other screens allow has four")
    }

    /// The window narrows on the landing far enough to show three, then two (the person, 2026-11-18: "I
    /// cannot make the viewport smaller"); every other screen keeps its 900 points.
    func testTheLandingsWindowNarrowsToTwoTiles() {
        let narrowest = MainWindowSize.minWidth(.landing)
        XCTAssertEqual(LandingView.columnCount(narrowest), 2)
        XCTAssertEqual(LandingView.columnCount(3 * LandingView.tileWidth + 2 * LandingView.gutter), 3)
        XCTAssertLessThan(narrowest, 3 * LandingView.tileWidth + 2 * LandingView.gutter, "narrow enough for two")
        for mode in AppMode.allCases where mode != .landing {
            XCTAssertEqual(MainWindowSize.minWidth(mode), 900, "\(mode)")
        }
    }

    func testTheTilesFlowInOrderFillingEachLine() {
        let tiles = LandingView.tiles(aiGuide: false)
        XCTAssertEqual(tiles, LandingView.rows(aiGuide: false).flatMap { $0 }, "the rows' order")
        XCTAssertEqual(LandingView.lines(tiles, columns: 4).map(\.count), [4, 4, 4], "the default twelve: three full lines")
        XCTAssertEqual(LandingView.lines(tiles, columns: 3).map(\.count), [3, 3, 3, 3])
        XCTAssertEqual(LandingView.lines(tiles, columns: 2).map(\.count), [2, 2, 2, 2, 2, 2])
        let withGuide = LandingView.tiles(aiGuide: true)
        XCTAssertEqual(LandingView.lines(withGuide, columns: 4).map(\.count), [4, 4, 4, 1], "the last line shorter")
        XCTAssertEqual(LandingView.lines(withGuide, columns: 4).flatMap { $0 }, withGuide)
        XCTAssertEqual(LandingView.lines([Int](), columns: 4), [])
        // Addons is the last tile (the person, 2026-11-18), the AI Guide's shown or not.
        XCTAssertEqual(tiles.last, .addons)
        XCTAssertEqual(withGuide.last, .addons)
        XCTAssertEqual(withGuide.suffix(3), [.aiGuide, .aiAssistant, .addons])
    }
}

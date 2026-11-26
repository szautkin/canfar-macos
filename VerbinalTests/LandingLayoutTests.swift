// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// The launchpad's tiles (plan 69 D6) flow as a wrapping flex box does, at
/// full size: five to a line, then four, three and two in a narrower window.
/// Four was the most (the person, 2026-11-18, after rows of five broke into
/// four and one, and then were squeezed to keep five); five again, flowing
/// at full size (the person, QA 83; plan 84 D4).
@MainActor
final class LandingLayoutTests: XCTestCase {
    func testFiveToALineThenFourThreeAndTwo() {
        for width: CGFloat in [1080, 1200, 2400] {
            XCTAssertEqual(LandingView.columnCount(width), 5, "\(width): five, never more")
        }
        for width: CGFloat in [880, 900, 1079] {
            XCTAssertEqual(LandingView.columnCount(width), 4, "\(width)")
        }
        XCTAssertEqual(LandingView.columnCount(700), 3)
        XCTAssertEqual(LandingView.columnCount(500), 2)
        XCTAssertEqual(LandingView.columnCount(390), 2, "an iPhone: two at the least")
        XCTAssertEqual(LandingView.columnCount(0), 2, "the first layout pass")
        XCTAssertEqual(LandingView.columnCount(MainWindowSize.minWidth), 3, "the window's least width has three")
    }

    /// The window narrows on Home as on every screen, to half a laptop's screen: three tiles a line (plan 85
    /// D5, the person in QA 83). Home alone narrowed to two tiles' width before, and every other screen
    /// stopped at 900 (the person, 2026-11-18: "I cannot make the viewport smaller").
    func testHomeNarrowsAsEveryScreenDoesToThree() {
        XCTAssertEqual(MainWindowSize.minWidth(.landing), MainWindowSize.minWidth)
        XCTAssertEqual(LandingView.columnCount(MainWindowSize.minWidth(.landing)), 3)
        XCTAssertLessThan(MainWindowSize.minWidth(.landing), 4 * LandingView.tileWidth + 3 * LandingView.gutter)
    }

    func testTheTilesFlowInOrderFillingEachLine() {
        let tiles = LandingView.tiles(aiGuide: false)
        XCTAssertEqual(tiles, LandingView.rows(aiGuide: false).flatMap { $0 }, "the rows' order")
        XCTAssertEqual(LandingView.lines(tiles, columns: 4).map(\.count), [4, 4, 4], "the default twelve: three full lines")
        XCTAssertEqual(LandingView.lines(tiles, columns: 3).map(\.count), [3, 3, 3, 3])
        XCTAssertEqual(LandingView.lines(LandingView.tiles(aiGuide: true), columns: 5).map(\.count), [5, 5, 3],
                       "the thirteen at full width: Addons on the third line")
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

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// `parseRangeRaw` is the single range parser behind every Search
/// constraint builder (spatial, spectral, temporal, misc).
final class RangeParserTests: XCTestCase {

    func testParseEquals() {
        XCTAssertEqual(parseRangeRaw("25"), .equals("25"))
    }

    func testParseRange() {
        XCTAssertEqual(parseRangeRaw("20..30"), .range("20", "30"))
    }

    func testParseLessThan() {
        XCTAssertEqual(parseRangeRaw("< 25"), .lessThan("25"))
    }

    func testParseLessThanEquals() {
        XCTAssertEqual(parseRangeRaw("<= 100"), .lessThanEquals("100"))
    }

    func testParseGreaterThan() {
        XCTAssertEqual(parseRangeRaw("> 50"), .greaterThan("50"))
    }

    func testParseGreaterThanEquals() {
        XCTAssertEqual(parseRangeRaw(">= 10"), .greaterThanEquals("10"))
    }

    func testParseEmpty() {
        XCTAssertNil(parseRangeRaw(""))
    }

    func testParseWhitespace() {
        XCTAssertNil(parseRangeRaw("   "))
    }

    func testParseRawRange() {
        XCTAssertEqual(parseRangeRaw("2018-01..2019-06"), .range("2018-01", "2019-06"))
    }

    func testParseDecimalValue() {
        XCTAssertEqual(parseRangeRaw("3.14"), .equals("3.14"))
    }

    func testParseNegativeValueIsNotARange() {
        // A leading minus must stay a value, not an operator or separator.
        XCTAssertEqual(parseRangeRaw("-12.5"), .equals("-12.5"))
    }
}

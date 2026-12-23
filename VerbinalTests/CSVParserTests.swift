// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

final class CSVParserTests: XCTestCase {

    func testParseSimpleCSV() {
        let csv = "\"Name\",\"Value\"\nAlpha,1\nBeta,2\n"
        let (headers, rows) = CSVParser.parse(csv)
        XCTAssertEqual(headers.count, 2)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0][0], "Alpha")
        XCTAssertEqual(rows[0][1], "1")
    }

    func testParseQuotedFields() {
        let csv = "\"A\",\"B\"\n\"hello, world\",\"test\"\n"
        let (_, rows) = CSVParser.parse(csv)
        XCTAssertEqual(rows[0][0], "hello, world")
    }

    func testParseEmptyCSV() {
        let (headers, rows) = CSVParser.parse("")
        XCTAssertEqual(headers.count, 0)
        XCTAssertEqual(rows.count, 0)
    }

    func testCleanHeader() {
        XCTAssertEqual(CSVParser.cleanHeader("\"Collection\""), "collection")
        XCTAssertEqual(CSVParser.cleanHeader("\"RA (J2000.0)\""), "ra(j20000)")
        XCTAssertEqual(CSVParser.cleanHeader("\"P.I. Name\""), "piname")
    }

    func testParseHeaderOnly() {
        let csv = "\"A\",\"B\",\"C\"\n"
        let (headers, rows) = CSVParser.parse(csv)
        XCTAssertEqual(headers.count, 3)
        XCTAssertEqual(rows.count, 0)
    }

    func testParseMismatchedColumns() {
        let csv = "\"A\",\"B\"\nx,y,z\n"
        let (_, rows) = CSVParser.parse(csv)
        XCTAssertEqual(rows.count, 0, "Row with wrong column count should be skipped")
    }

    func testDoubledQuotesAreOneQuote() {
        let (_, rows) = CSVParser.parse("\"A\",\"B\"\n\"say \"\"hi\"\"\",\"\"\"\"\n")
        XCTAssertEqual(rows, [["say \"hi\"", "\""]])
    }

    func testCRLFEndsARecordAndAQuotedFieldKeepsItsLineBreaks() {
        let (headers, rows) = CSVParser.parse("\"A\",\"B\"\r\n\"line1\r\nline2\",x\r\n\"one\ntwo\",y\r\n")
        XCTAssertEqual(headers, ["A", "B"])
        XCTAssertEqual(rows, [["line1\r\nline2", "x"], ["one\ntwo", "y"]])
    }
}

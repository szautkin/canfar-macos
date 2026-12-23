// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

// MARK: - DateParser Tests

final class DateParserTests: XCTestCase {

    func testParseISODate() throws {
        let parsed = try parseSingleDate("2020-03-15")
        XCTAssertEqual(parsed.format, .iso)
        XCTAssertEqual(parsed.granularity, .day)
    }

    func testParseISODateTime() throws {
        let parsed = try parseSingleDate("2020-03-15T10:30:00")
        XCTAssertEqual(parsed.format, .iso)
        XCTAssertEqual(parsed.granularity, .second)
    }

    func testParseYearOnly() throws {
        let parsed = try parseSingleDate("2018")
        XCTAssertEqual(parsed.format, .iso)
        XCTAssertEqual(parsed.granularity, .year)
    }

    func testParseMJD() throws {
        let parsed = try parseSingleDate("59000.0")
        XCTAssertEqual(parsed.format, .mjd)
    }

    func testParseJD() throws {
        // JD threshold is 2400000.5 — values above are JD
        let parsed = try parseSingleDate("2459000.5")
        XCTAssertEqual(parsed.format, .jd)
    }

    func testExpandSingleDateYear() throws {
        let range = try expandSingleDateToRange("2018")
        XCTAssertTrue(range.upper > range.lower, "Upper should be > lower")
        // 2018 spans ~365 days in MJD
        XCTAssertEqual(range.upper - range.lower, 365, accuracy: 1e-6)
    }

    func testExpandSingleDateDay() throws {
        let range = try expandSingleDateToRange("2020-03-15")
        XCTAssertEqual(range.upper - range.lower, 1.0, accuracy: 1e-6)
    }

    func testDateToMJDKnownValue() throws {
        // J2000 epoch: 2000-01-01 = MJD 51544
        let mjd = try dateToMJDValue("2000-01-01")
        XCTAssertEqual(mjd, 51544.0, accuracy: 1e-6)
    }

    func testDatePresetPast24Hours() throws {
        let result = try XCTUnwrap(expandDatePreset(.past24Hours))
        let bounds = result.components(separatedBy: "..").compactMap(Double.init)
        XCTAssertEqual(bounds.count, 2, "Should be a range: \(result)")
        XCTAssertEqual(try XCTUnwrap(bounds.last) - XCTUnwrap(bounds.first), 1.0, accuracy: 1e-6)
    }

    func testInvalidDateThrows() {
        XCTAssertThrowsError(try parseSingleDate("not-a-date"))
    }

    /// QA 79, 79-S-2: 2023-02-29 was read as 1 March and searched. A day the
    /// calendar has not is refused; one it has is read as written.
    func testADayTheCalendarHasNotIsRefused() throws {
        for written in ["2023-02-29", "2023-04-31"] {
            XCTAssertThrowsError(try parseSingleDate(written), written) { XCTAssertEqual($0 as? NoSuchDate, NoSuchDate(written: written)) }
        }
        for written in ["2023-13-01", "2023-01-01T24:00"] {
            XCTAssertThrowsError(try parseSingleDate(written), "refused, whether rolled over or not read")
        }
        for written in ["2024-02-29", "2023-02-28", "2023-12-31T23:59:59.5", "2023", "2023-02", "2018-09-22 21:45"] {
            XCTAssertNoThrow(try parseSingleDate(written), written)
        }
    }
}

// MARK: - TemporalBuilder Tests

final class TemporalBuilderTests: XCTestCase {

    /// QA 79, 79-S-2 and 79-S-3: what a typed date cannot be searched as is
    /// said, never dropped from the query or rolled over.
    func testATypedDateNotSearchedAsWrittenIsSaid() {
        XCTAssertEqual(TemporalBuilder.dateProblem("2023-02-29")?.english,
                       "The calendar has no 2023-02-29: check the day and the month")
        XCTAssertEqual(TemporalBuilder.dateProblem("2021-01-01..2020-01-01")?.english,
                       "“2021-01-01..2020-01-01” runs backwards: give the earlier date first, 2020-01-01..2021-01-01")
        XCTAssertEqual(TemporalBuilder.dateProblem("next tuesday")?.english,
                       "“next tuesday” is not a date: write a day as 2020-01-01, a range as 2020..2021, or a bound as > 2019")
        XCTAssertEqual(TemporalBuilder.dateProblem("2020..")?.english,
                       "“2020..” is not a date: write a day as 2020-01-01, a range as 2020..2021, or a bound as > 2019")
        for fine in ["", "  ", "2020-01-01..2021-01-01", "59001..59002", "> 2019", "<= 2020-06", "2024-02-29", "2020"] {
            XCTAssertNil(TemporalBuilder.dateProblem(fine), fine)
        }
    }

    func testDateRangeClause() {
        let clauses = TemporalBuilder.buildWhere(date: "2020..2021", preset: .none, exposure: "", timeSpan: "")
        // From 2020-01-01 to the end of 2021, as MJD.
        XCTAssertEqual(clauses, ["INTERSECTS( INTERVAL( 58849.0, 59580.0 ), Plane.time_bounds_samples ) = 1"])
    }

    func testDatePresetClause() {
        let clauses = TemporalBuilder.buildWhere(date: "", preset: .past24Hours, exposure: "", timeSpan: "")
        XCTAssertEqual(clauses.count, 1)
        XCTAssertTrue(clauses[0].contains("INTERSECTS"))
    }

    func testExposureRange() {
        let clauses = TemporalBuilder.buildWhere(date: "", preset: .none, exposure: "100..500", timeSpan: "")
        XCTAssertEqual(clauses, ["Plane.time_exposure >= 100.0 AND Plane.time_exposure <= 500.0"])
    }

    func testExposureGreaterThan() {
        let clauses = TemporalBuilder.buildWhere(date: "", preset: .none, exposure: "> 1h", timeSpan: "")
        XCTAssertEqual(clauses, ["Plane.time_exposure > 3600.0"], "1h = 3600 seconds")
    }

    func testTimeSpanDays() {
        let clauses = TemporalBuilder.buildWhere(date: "", preset: .none, exposure: "", timeSpan: "24h")
        XCTAssertEqual(clauses, ["Plane.time_bounds_width = 1.0"], "the width is in days")
    }

    func testEmptyInputsNoClause() {
        let clauses = TemporalBuilder.buildWhere(date: "", preset: .none, exposure: "", timeSpan: "")
        XCTAssertEqual(clauses.count, 0)
    }
}

// MARK: - SpectralBuilder Tests

final class SpectralBuilderTests: XCTestCase {

    /// Nanometres in metres, as the builder computes them.
    private func nm(_ value: Double) -> Double { value * 1e-9 }

    func testCoverageRange() {
        let clauses = SpectralBuilder.buildWhere(coverage: "400..700nm", sampling: "", resolvingPower: "", bandpassWidth: "", restFrameEnergy: "")
        XCTAssertEqual(clauses, ["Plane.energy_bounds_lower <= \(nm(700)) AND \(nm(400)) <= Plane.energy_bounds_upper"])
    }

    func testCoveragePoint() {
        let clauses = SpectralBuilder.buildWhere(coverage: "500nm", sampling: "", resolvingPower: "", bandpassWidth: "", restFrameEnergy: "")
        XCTAssertEqual(clauses.count, 1)
        // 500nm = 5e-7 metres — exact format may vary (5e-07 or 5.000...e-07)
        XCTAssertTrue(clauses[0].contains("e-07"), "Should contain e-07 for 500nm, got: \(clauses[0])")
    }

    func testResolvingPowerRange() {
        let clauses = SpectralBuilder.buildWhere(coverage: "", sampling: "", resolvingPower: "1000..5000", bandpassWidth: "", restFrameEnergy: "")
        XCTAssertEqual(clauses, ["Plane.energy_resolvingPower >= 1000.0 AND Plane.energy_resolvingPower <= 5000.0"])
    }

    func testBandpassWidthLessThan() {
        let clauses = SpectralBuilder.buildWhere(coverage: "", sampling: "", resolvingPower: "", bandpassWidth: "< 100nm", restFrameEnergy: "")
        XCTAssertEqual(clauses, ["Plane.energy_bounds_width < \(nm(100))"])
    }

    func testEmptyInputsNoClause() {
        let clauses = SpectralBuilder.buildWhere(coverage: "", sampling: "", resolvingPower: "", bandpassWidth: "", restFrameEnergy: "")
        XCTAssertEqual(clauses.count, 0)
    }
}

// MARK: - MiscBuilder Tests

final class MiscBuilderTests: XCTestCase {

    func testIntentScience() {
        let clause = MiscBuilder.buildIntentClause(.science)
        XCTAssertEqual(clause, "Observation.intent = 'science'")
    }

    func testIntentCalibration() {
        let clause = MiscBuilder.buildIntentClause(.calibration)
        XCTAssertEqual(clause, "Observation.intent = 'calibration'")
    }

    func testIntentAnyReturnsNil() {
        XCTAssertNil(MiscBuilder.buildIntentClause(.any))
    }

    func testPublicOnlyTrue() throws {
        // 2026-01-02T00:00:00Z
        let clause = MiscBuilder.buildPublicOnlyClause(true, now: Date(timeIntervalSince1970: 1_767_312_000))
        XCTAssertEqual(clause, "Plane.dataRelease <= '2026-01-02'")
    }

    func testPublicOnlyFalseReturnsNil() {
        XCTAssertNil(MiscBuilder.buildPublicOnlyClause(false))
    }

    func testDataReleaseRange() {
        let clause = MiscBuilder.buildDataReleaseClause("2020..2021")
        XCTAssertEqual(clause, "Plane.dataRelease >= '2020-01-01 00:00:00.000' AND Plane.dataRelease <= '2021-12-31 23:59:59.999'")
    }

    func testDataReleaseEmpty() {
        XCTAssertNil(MiscBuilder.buildDataReleaseClause(""))
    }
}

// MARK: - SpatialBuilder Additional Tests

final class SpatialBuilderAdditionalTests: XCTestCase {

    func testCoordRangeMode() {
        let params = SpatialBuilder.Params(target: "10..11 40..41", resolver: .all, resolverCoords: nil, pixelScale: "")
        let clauses = SpatialBuilder.buildWhere(params)
        XCTAssertEqual(clauses.count, 1)
        XCTAssertEqual(clauses.first, "INTERSECTS( RANGE_S2D(10.0, 11.0, 40.0, 41.0), Plane.position_bounds ) = 1")
    }

    func testTargetNameNoResolver() {
        let params = SpatialBuilder.Params(target: "NGC 1234", resolver: .none, resolverCoords: nil, pixelScale: "")
        let clauses = SpatialBuilder.buildWhere(params)
        XCTAssertEqual(clauses.count, 1)
        XCTAssertTrue(clauses[0].contains("LIKE"))
        XCTAssertTrue(clauses[0].lowercased().contains("ngc 1234"))
    }

    func testPixelScaleRange() {
        let params = SpatialBuilder.Params(target: "", resolver: .none, resolverCoords: nil, pixelScale: "0.5..2")
        let clauses = SpatialBuilder.buildWhere(params)
        XCTAssertEqual(clauses.count, 1)
        // Arcseconds, asked in degrees.
        XCTAssertEqual(clauses.first, "Plane.position_sampleSize >= \(0.5 / 3600) AND Plane.position_sampleSize <= \(2.0 / 3600)")
    }

    func testEmptyTargetNoClause() {
        let params = SpatialBuilder.Params(target: "", resolver: .none, resolverCoords: nil, pixelScale: "")
        let clauses = SpatialBuilder.buildWhere(params)
        XCTAssertEqual(clauses.count, 0)
    }
}

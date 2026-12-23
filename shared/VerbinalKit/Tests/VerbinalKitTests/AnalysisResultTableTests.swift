// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import XCTest
@testable import VerbinalKit

/// Runs' values as tables (plan 55 2.9.3): one run's for Copy Values and
/// Export, many runs' side by side.
final class AnalysisResultTableTests: XCTestCase {
    private let fit = SpectrumAnalyses.fitLineProfile

    private func run(_ id: String, finished: TimeInterval, components: Int = 2) throws -> AnalysisRun {
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { id })
            .call(for: AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "vos:a.fits", name: "HD 1_x1d.fits")],
                                       band: .init(lower: 6550, upper: 6575, unit: "Angstrom"),
                                       parameters: ["components": .int(components), "centres": .array([.double(6563), .double(6565)])]))
        var envelope = FixtureEngine.holding(call)
        envelope.values = ["chi2r": .init(value: 1.04)]
        for index in 1...components {
            envelope.values["centre_\(index)"] = .init(value: 6562 + Double(index), sigma: 0.03, unit: "Angstrom")
            envelope.values["flux_\(index)"] = .init(value: 3.7e-15, sigma: 6e-17, unit: "erg s-1 cm-2")
        }
        envelope.env = ["python": "3.11.15", "numpy": "2.4.6"]
        return AnalysisRun(call: call, cacheKey: nil, startedAt: Date(timeIntervalSince1970: finished - 5),
                           finishedAt: Date(timeIntervalSince1970: finished), envelope: envelope)
    }

    func testTheValuesAreInTheResultsOrderAComponentsTogether() throws {
        XCTAssertEqual(AnalysisResultTable.keys(try run("r1", finished: 0), fit),
                       ["centre_1", "flux_1", "centre_2", "flux_2", "chi2r"])
    }

    func testCopyValuesIsTabSeparatedWithAHeader() throws {
        let text = AnalysisResultTable.values(try run("r1", finished: 0), fit, format: .tsv)
        let lines = text.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 6, "the header and a row each of the five values")
        XCTAssertEqual(lines.first, "name\tvalue\tsigma\tunit")
        XCTAssertEqual(lines[1], "centre_1\t6563.0\t0.03\tAngstrom")
        XCTAssertEqual(lines.last, "chi2r\t1.04\t\t", "no σ, no unit: empty cells")
    }

    func testAnECSVCarriesTheRunsProvenanceAndQuotesWhatHasSpaces() throws {
        let text = AnalysisResultTable.values(try run("r1", finished: 1_762_700_000), fit, format: .ecsv)
        XCTAssertTrue(text.hasPrefix("# %ECSV 1.0\n"))
        XCTAssertTrue(text.contains("#   analysis: spec_fit_line_profile\n"))
        XCTAssertTrue(text.contains("#   run: r1\n"))
        XCTAssertTrue(text.contains("#   band: 6550.0 6575.0 Angstrom\n"))
        XCTAssertTrue(text.contains("#   parameter_centres: \"6563.0;6565.0\"\n"))
        XCTAssertTrue(text.contains("#   env_numpy: 2.4.6\n"))
        XCTAssertTrue(text.contains("#   sources: HD 1_x1d.fits\n"))
        XCTAssertTrue(text.contains("\nflux_1 3.7e-15 6e-17 \"erg s-1 cm-2\"\n"), text)
        XCTAssertTrue(text.contains("\nchi2r 1.04 nan \"\"\n"))
    }

    /// Plan 68 T1: a baseline with no band keeps its windows in the unit it
    /// was set up in, and its tables say which — numbers with no unit otherwise.
    func testARunWithoutABandSaysTheUnitOfItsWindows() throws {
        let baseline = SpectrumAnalyses.baseline
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "r1" })
            .call(for: AnalysisRequest(analysis: baseline.id, inputs: [.init(identity: "vos:a.fits", name: "hd1.fits")],
                                       parameters: ["exclude": .array([.array([.double(654.5), .double(656)])])],
                                       parametersUnit: "nm"))
        let made = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(timeIntervalSince1970: 95),
                               finishedAt: Date(timeIntervalSince1970: 100), envelope: FixtureEngine.holding(call))
        XCTAssertTrue(AnalysisResultTable.values(made, baseline, format: .ecsv).contains("#   parameters_unit: nm\n"))
        let lines = AnalysisResultTable.runs([made], baseline, format: .csv).split(separator: "\n").map(String.init)
        XCTAssertTrue(lines[0].hasPrefix("run,finished,sources,band_lower,band_upper,band_unit,order,exclude,parameters_unit,"), lines[0])
        XCTAssertTrue(lines[1].hasPrefix("r1,1970-01-01T00:01:40Z,hd1.fits,,,,1,654.5..656.0,nm,"), lines[1])
        XCTAssertFalse(AnalysisResultTable.values(try run("r2", finished: 0), fit, format: .ecsv).contains("parameters_unit"),
                       "with a band, the band says it")
    }

    func testManyRunsAreARowEachOldestFirstWithEveryValuesSigmaAndUnit() throws {
        let later = try run("r2", finished: 200, components: 1)
        let earlier = try run("r1", finished: 100)
        let text = AnalysisResultTable.runs([later, earlier], fit, format: .csv)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        XCTAssertTrue(lines[0].hasPrefix("run,finished,sources,band_lower,band_upper,band_unit,components,profile,continuum,centres,draws,"))
        XCTAssertTrue(lines[0].contains(",centre_1,centre_1_sigma,centre_1_unit,flux_1,"))
        XCTAssertTrue(lines[0].hasSuffix(",chi2r,chi2r_sigma,chi2r_unit"))
        XCTAssertTrue(lines[1].hasPrefix("r1,1970-01-01T00:01:40Z,HD 1_x1d.fits,6550.0,6575.0,Angstrom,2,gaussian,linear,6563.0;6565.0,200,"))
        XCTAssertTrue(lines[2].hasPrefix("r2,"))
        XCTAssertTrue(lines[2].contains(",,,,"), "r2 has no second component: its cells are empty")
        // No cell of these holds a comma, so each row splits into the header's columns.
        let columns = lines.filter { !$0.isEmpty }.map { $0.split(separator: ",", omittingEmptySubsequences: false).count }
        XCTAssertEqual(columns, Array(repeating: columns[0], count: 3))
    }

    func testACellThatWouldBreakItsRowIsQuotedOrKeptOnOneLine() {
        XCTAssertEqual(AnalysisResultTable.row(["a\r\nb", "c\rd"], .csv), "\"a\r\nb\",\"c\rd\"")
        XCTAssertEqual(AnalysisResultTable.row(["a\r\nb", "c\td"], .tsv), "a b\tc d")
        XCTAssertEqual(AnalysisResultTable.row(["#1", "a\nb", ""], .ecsv), "\"#1\" \"a b\" \"\"")
    }

    func testAListOfWindowsKeepsItsPairs() {
        XCTAssertEqual(AnalysisResultTable.text(.array([.array([.double(654.5), .double(656)]), .array([.double(658), .double(660)])])),
                       "654.5..656.0;658.0..660.0")
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// What is typed in the Search form, or answered by CADC, read as written.
final class SearchHelpersTests: XCTestCase {

    // MARK: - CSV

    func testCSVWithCRLFAByteOrderMarkAndBlankLinesKeepsItsRows() {
        let (headers, rows) = CSVParser.parse("\u{FEFF}\r\n\"A\",\"B\"\r\n1,2\r\n\r\n3,4\r\n")
        XCTAssertEqual(headers, ["A", "B"])
        XCTAssertEqual(rows, [["1", "2"], ["3", "4"]])
    }

    func testCSVQuotesOpenOnlyAtAFieldsStartAndKeepTheirText() {
        let (_, rows) = CSVParser.parse("a,b\n5\" pipe,x\n\" padded \" , y \n\"say \"\"hi\"\", then\",\"two\nlines\"\n")
        XCTAssertEqual(rows, [["5\" pipe", "x"], [" padded ", "y"], ["say \"hi\", then", "two\nlines"]])
    }

    // MARK: - Cells

    /// The columns by the ids their own headers make.
    func testTheQuerysOwnColumnsHaveTheirFormatters() {
        let headers = ADQL.selectColumns.compactMap { $0.components(separatedBy: " AS ").last }.map(CSVParser.cleanHeader)
        XCTAssertTrue(headers.contains("rest-frameenergy"))
        XCTAssertNotNil(CellFormatterRegistry.availableUnits(for: "rest-frameenergy"))
        XCTAssertTrue(headers.contains("provlastexecuted"))
        XCTAssertEqual(CellFormatterRegistry.format(id: "provlastexecuted", raw: "2024-03-15T10:30:45.123Z"),
                       "2024-03-15 10:30:45")
    }

    func testWhatIsNotATimestampOrADateIsLeftAsSent() {
        for text in ["TBD", "ZONE 4", "2024-03-15 10:30:45 UTC"] {
            XCTAssertEqual(ISOTimestampFormatter().format(text), text)
        }
        XCTAssertEqual(ISOTimestampFormatter().format("2024-03-15T10:30:45.5+01:00"), "2024-03-15 10:30:45+01:00")
        XCTAssertEqual(FixedAreaFormatter(unit: .squareArcseconds).format("1e305"), "1e305")
        XCTAssertEqual(MJDFormatter().format("1e200"), "1e200")
        XCTAssertEqual(SpectralFormatter(unit: .hertz).format("5e-7"), "5.996e+14 Hz")
    }

    func testAFilterTakesASignAndALeadingPoint() {
        XCTAssertEqual(FilterExpression.parse(">+10", numericEligible: true), .numeric(.greater, 10))
        XCTAssertEqual(FilterExpression.parse("< .5", numericEligible: true), .numeric(.less, 0.5))
    }

    // MARK: - Ranges, positions and radii

    func testARangeOrBoundWithASideMissingIsNoRange() {
        for text in ["..", "20..", "..30", "<", ">=", "1..2..3"] { XCTAssertNil(parseRangeRaw(text), text) }
    }

    func testARadiusWrittenApartFromItsUnitIsReadWithIt() {
        func radius(_ text: String) -> Double? { SpatialBuilder.parseCoordinatePair(text)?.radius }
        XCTAssertEqual(radius("10.68 41.27 5 arcsec") ?? 0, 5.0 / 3600, accuracy: 1e-12)
        XCTAssertEqual(radius("10.68 41.27 5 arcmin") ?? 0, 5.0 / 60, accuracy: 1e-12)
        XCTAssertEqual(radius("10.68 41.27 10''") ?? 0, 10.0 / 3600, accuracy: 1e-12)
        XCTAssertEqual(radius("10.68 41.27 M31"), ADQL.defaultSearchRadius)
        XCTAssertEqual(SpatialBuilder.parseCoordinatePair("10.68 41.27 foo", defaultRadius: 0.5)?.radius, 0.5)
        for text in ["...", "---", "e", "1.2.3"] { XCTAssertNil(SpatialBuilder.radiusDegrees(text), text) }
    }

    func testAPixelScaleIsOrderedTakesItsUnitAndIsFinite() {
        XCTAssertEqual(SpatialBuilder.buildPixelScaleClause("2..0.5 arcmin"),
                       "Plane.position_sampleSize >= \(0.5 * 60 / 3600) AND Plane.position_sampleSize <= \(2.0 * 60 / 3600)")
        XCTAssertNil(SpatialBuilder.buildPixelScaleClause("NaN"))
    }

    // MARK: - Spectral

    func testAOneSidedFrequencyOrEnergyBoundsTheOtherSideInWavelength() throws {
        let above = try XCTUnwrap(SpectralBuilder.coverageInterval("> 1 GHz"))
        XCTAssertNil(above.min)
        XCTAssertEqual(above.max ?? 0, 0.2997925, accuracy: 1e-9)
        let below = try XCTUnwrap(SpectralBuilder.coverageInterval("<= 5 keV"))
        XCTAssertNotNil(below.min)
        XCTAssertNil(below.max)
        let clause = SpectralBuilder.buildWhere(coverage: "", sampling: "", resolvingPower: "", bandpassWidth: "",
                                                restFrameEnergy: "> 5 keV").first
        XCTAssertTrue(clause?.hasPrefix("Plane.energy_restwav < ") == true, clause ?? "nil")
        let wavelength = try XCTUnwrap(SpectralBuilder.coverageInterval("> 500nm"))
        XCTAssertNil(wavelength.max)
    }

    func testNoSpectralEntryWritesInfinityOrNaN() {
        for text in ["0 GHz", "0 eV", "NaN", "-5 keV"] {
            XCTAssertNil(SpectralBuilder.coverageInterval(text), text)
        }
        XCTAssertEqual(SpectralBuilder.buildWhere(coverage: "", sampling: "", resolvingPower: "10000..1000",
                                                  bandpassWidth: "", restFrameEnergy: ""),
                       ["Plane.energy_resolvingPower >= 1000.0 AND Plane.energy_resolvingPower <= 10000.0"])
    }

    func testAnEntryTheQueryWouldLeaveOutIsNamed() {
        let form = SearchFormState()
        form.spectralCoverage = "400..700nm"
        form.integrationTime = "> 1m"
        XCTAssertNil(ADQLBuilder.unreadEntry(in: form))
        form.restFrameEnergy = "0 keV"
        XCTAssertEqual(ADQLBuilder.unreadEntry(in: form)?.text, "0 keV")
    }

    // MARK: - Dates

    func testAnHourOfOneDigitAndAZAreRead() throws {
        XCTAssertEqual(try parseSingleDate("2024-03-15 9").date, try parseSingleDate("2024-03-15T09:00:00Z").date)
        XCTAssertThrowsError(try parseSingleDate("1e999"))
    }

    func testADataReleaseIsNeverWrittenRawIntoTheQuery() {
        XCTAssertEqual(MiscBuilder.buildDataReleaseClause("2024-01-01' OR 1=1 --"),
                       "Plane.dataRelease >= '2024-01-01'' OR 1=1 --' AND Plane.dataRelease <= '2024-01-01'' OR 1=1 --'")
        for text in ["<", ">", "2020..", ".."] { XCTAssertNil(MiscBuilder.buildDataReleaseClause(text), text) }
    }

    func testADataReleaseYearIsTheWholeYear() {
        let start = "'2020-01-01 00:00:00.000'", end = "'2020-12-31 23:59:59.999'"
        XCTAssertEqual(MiscBuilder.buildDataReleaseClause("2020"),
                       "Plane.dataRelease >= \(start) AND Plane.dataRelease <= \(end)")
        XCTAssertEqual(MiscBuilder.buildDataReleaseClause("<= 2020"), "Plane.dataRelease <= \(end)")
        XCTAssertEqual(MiscBuilder.buildDataReleaseClause("< 2020"), "Plane.dataRelease < \(start)")
        XCTAssertEqual(MiscBuilder.buildDataReleaseClause("> 2020"), "Plane.dataRelease > \(end)")
        XCTAssertEqual(MiscBuilder.buildDataReleaseClause("2020-01-01 10:00:00.123..2020"),
                       "Plane.dataRelease >= '2020-01-01 10:00:00.123' AND Plane.dataRelease <= \(end)")
    }

    // MARK: - ADQL

    func testTopIsTheQuerysOwn() {
        XCTAssertEqual(ADQLValidator.top("SELECT DISTINCT TOP 7 a FROM t"), 7)
        XCTAssertNil(ADQLValidator.top("SELECT a FROM t WHERE a IN (SELECT TOP 5 a FROM u)"))
        XCTAssertNil(ADQLValidator.top("SELECT top, a FROM t"))
    }

    func testAFunctionsFromAQuotedAliasAndACommentRefuseNothing() {
        func column(_ name: String) -> TapSchema.Column { .init(name: name, datatype: "char", description: "", unit: "", ucd: "") }
        let schema = TapSchema(tables: [
            .init(name: "caom2.Plane", description: "", columns: ["obsID", "dataRelease"].map(column)),
            .init(name: "caom2.Observation", description: "", columns: ["obsID", "collection"].map(column)),
            .init(name: "s1.Foo", description: "", columns: ["a"].map(column)),
            .init(name: "s2.Foo", description: "", columns: ["b"].map(column)),
        ], keys: [])
        for query in [
            "SELECT EXTRACT(YEAR FROM Plane.dataRelease) FROM caom2.Plane AS Plane",
            "SELECT \"p\".obsID, collection FROM caom2.Plane AS \"p\", caom2.Observation o",
            "SELECT obsID FROM caom2.Plane /*/ FROM nowhere */",
            "SELECT Foo.b FROM s1.Foo JOIN s2.Foo ON 1 = 1",
        ] {
            XCTAssertEqual(ADQLValidator.problems(in: query, schema: schema), [], query)
        }
        XCTAssertEqual(ADQLValidator.problems(in: "SELECT _p.nope FROM caom2.Plane AS _p", schema: schema).count, 1)
    }
}

/// The same laws where an assistant reaches them: the tools over the helpers.
final class SearchToolGuardTests: XCTestCase {

    private func ctx() -> AIToolContext {
        AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                      budget: ProposalBudget(limit: 9))
    }

    func testADateRangeHoldsTheWholeOfItsLastPart() throws {
        func clause(_ date: String) -> String? {
            TemporalBuilder.buildWhere(date: date, preset: .none, exposure: "", timeSpan: "").first
        }
        let end = try expandSingleDateToRange("2021").upper
        XCTAssertTrue(try XCTUnwrap(clause("2020..2021")).contains("\(end) )"), "2021 is searched")
        XCTAssertNil(clause("2021..2020"), "backwards is no clause")
    }

    func testAFourLetterAndATidalDisruptionNameAreTried() throws {
        XCTAssertNotNil(TransientName("AT 2020abcd"))
        let alternates = try XCTUnwrap(TransientName("TDE 2019dsg")).alternates(to: "TDE 2019dsg")
        XCTAssertTrue(alternates.contains("TDE2019dsg"), "\(alternates)")
    }

    func testADataLinkThatDoesNotAnswerStillLeavesTheRecordToBeRead() async throws {
        let result = try await GetDataLinksTool.dataLinks(within: 0.1) {
            try await Task.sleep(nanoseconds: 5_000_000_000)
            return DataLinkResult(thumbnails: [], previews: [], directFiles: [])
        }
        XCTAssertEqual(result.faults.count, 1)
    }

    func testAPreviewOverTheCapOrLateIsSaidSo() async throws {
        let url = try XCTUnwrap(URL(string: "https://ws.example.org/preview.png"))
        let network = NetworkClient(session: MockURLProtocol.mockSession())
        defer { MockURLProtocol.requestHandler = nil }
        func failure() async -> GetPreviewImageTool.PreviewFetchError? {
            do {
                _ = try await AppState.fetchPreview(url, maxBytes: 4, network: network, seconds: 5)
                return nil
            } catch {
                return error as? GetPreviewImageTool.PreviewFetchError
            }
        }
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
             Data(repeating: 1, count: 16))
        }
        guard case .tooLarge(16) = await failure() else { return XCTFail("too large") }
        MockURLProtocol.requestHandler = { _ in throw URLError(.timedOut) }
        guard case .timedOut = await failure() else { return XCTFail("timed out") }
    }

    func testAPreviewsTypeHasNoParametersAndMarkupIsNoImage() {
        XCTAssertEqual(GetPreviewImageTool.imageMimeType(of: Data([0, 1, 2, 0xFF]), declared: "image/jp2; q=1"), "image/jp2")
        let page = Data(("  <html>" + String(repeating: "x", count: 9000)).utf8)
        XCTAssertNil(GetPreviewImageTool.imageMimeType(of: page, declared: "image/png"))
    }

    @MainActor
    func testAPageBelowZeroOrHugeDoesNotCrash() async throws {
        let state = AppState()
        state.searchModel.resultsModel.loadResults(headers: ["a"], rows: [["1"]], query: "SELECT 1", maxRec: 10)
        let tools = state.makeAgentTools()
        let set = try XCTUnwrap(tools.first { $0.definition.name == "set_search_results_view" })
        let refused = await set.invoke(arguments: Data(#"{"page":-1,"rowsPerPage":50}"#.utf8), context: ctx())
        XCTAssertTrue("\(refused)".contains("0-based"), "\(refused)")
        XCTAssertEqual(state.searchModel.resultsModel.rowsPerPage, 100, "nothing changed")

        let get = try XCTUnwrap(tools.first { $0.definition.name == "get_search_results" })
        for page in ["-1", "9223372036854775807"] {
            guard case .data = await get.invoke(arguments: Data(#"{"page":\#(page)}"#.utf8), context: ctx()) else {
                return XCTFail("page \(page)")
            }
        }
    }

    func testAResolverThatDidNotAnswerIsNotAnUnknownName() {
        XCTAssertEqual(AppState.resolveFailure(SearchError.networkError("no"), name: "Europa").auditTag, "targetNotResolved")
        XCTAssertNotEqual(AppState.resolveFailure(URLError(.notConnectedToInternet), name: "M31").auditTag, "targetNotResolved")
    }

    func testAMirrorIsNotNamedTwiceNorAddedOverAnother() async throws {
        let tool = SetCatalogueMirrorsTool(current: { CatalogueMirror.defaults })
        let id = try XCTUnwrap(CatalogueMirror.defaults.first).id
        let added = #"{"name":"Mine","vizier":"https://v.example.org/viz-bin"}"#
        for arguments in [#"{"order":["\#(id)","\#(id)"]}"#, #"{"enable":["\#(id)"],"disable":["\#(id)"]}"#,
                          #"{"add":[\#(added),\#(added)]}"#,
                          #"{"add":[{"name":"!!","vizier":"https://v.example.org/viz-bin"}]}"#] {
            guard case .failed = await tool.invoke(arguments: Data(arguments.utf8), context: ctx()) else {
                return XCTFail(arguments)
            }
        }
        let payload = SetCatalogueMirrorsTool.Payload(order: [id, id], enable: [], disable: [], add: [])
        let after = SetCatalogueMirrorsTool.applied(payload, to: CatalogueMirror.defaults)
        XCTAssertEqual(after.count, CatalogueMirror.defaults.count)
    }
}

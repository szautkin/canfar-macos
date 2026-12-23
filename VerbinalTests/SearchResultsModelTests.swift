// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

@MainActor
final class SearchResultsModelTests: XCTestCase {

    private func makeModel() -> SearchResultsModel {
        // Use an in-memory unit store so tests don't collide with each other
        // or with the real app's UserDefaults.
        SearchResultsModel(unitStore: InMemoryColumnUnitStore(), visibilityStore: InMemoryColumnVisibilityStore())
    }

    private let sampleHeaders = [
        "\"Collection\"", "\"Target Name\"", "\"RA (J2000.0)\"", "\"Cal. Lev.\""
    ]

    private let sampleRows = [
        ["JWST", "M31", "10.68471", "2"],
        ["HST", "NGC 1234", "150.25", "1"],
    ]

    // MARK: - Loading

    func testLoadResultsPopulatesColumns() {
        let model = makeModel()
        model.loadResults(headers: sampleHeaders, rows: sampleRows, query: "SELECT *", maxRec: 30000)

        XCTAssertEqual(model.columns.count, 4)
        XCTAssertEqual(model.columns.list[0].label, "Collection")
        XCTAssertEqual(model.columns.list[1].label, "Target Name")
        XCTAssertEqual(model.columns.list[2].label, "RA (J2000.0)")
        XCTAssertEqual(model.columns.list[3].label, "Cal. Lev.")
    }

    func testLoadResultsColumnIdsAreCleaned() {
        let model = makeModel()
        model.loadResults(headers: sampleHeaders, rows: sampleRows, query: "SELECT *", maxRec: 30000)

        XCTAssertEqual(model.columns.list[0].id, "collection")
        XCTAssertEqual(model.columns.list[1].id, "targetname")
        XCTAssertEqual(model.columns.list[2].id, "ra(j20000)")
        XCTAssertEqual(model.columns.list[3].id, "callev")
    }

    func testLoadResultsPopulatesRows() {
        let model = makeModel()
        model.loadResults(headers: sampleHeaders, rows: sampleRows, query: "SELECT *", maxRec: 30000)

        XCTAssertEqual(model.results.count, 2)
        let cols = model.columns
        XCTAssertEqual(cols.value(in: model.results[0], forID: "collection"), "JWST")
        XCTAssertEqual(cols.value(in: model.results[0], forID: "targetname"), "M31")
        XCTAssertEqual(cols.value(in: model.results[0], forID: "ra(j20000)"), "10.68471")
        XCTAssertEqual(cols.value(in: model.results[1], forID: "collection"), "HST")
    }

    func testTotalRowsMatchesCount() {
        let model = makeModel()
        model.loadResults(headers: sampleHeaders, rows: sampleRows, query: "SELECT *", maxRec: 30000)

        XCTAssertEqual(model.totalRows, 2)
    }

    // MARK: - Stable row id

    func testResultIDPrefersObsId() {
        let model = makeModel()
        let headers = ["\"Collection\"", "\"obsID\"", "\"Target Name\""]
        let rows = [["JWST", "obs-123", "M31"]]
        model.loadResults(headers: headers, rows: rows, query: "Q", maxRec: 1)
        XCTAssertEqual(model.results[0].id, "obs-123")
    }

    func testResultIDFallsBackToSyntheticWhenNoObsId() {
        let model = makeModel()
        let headers = ["\"Collection\"", "\"Target Name\""]
        let rows = [["JWST", "M31"]]
        model.loadResults(headers: headers, rows: rows, query: "Q", maxRec: 1)
        XCTAssertTrue(model.results[0].id.hasPrefix("row_"))
    }

    /// Plan 15 R1 (QA M1): each calibration level of an observation is its own
    /// row — its plane's publisher ID — so a detail can be opened for one.
    func testEachPlaneIsItsOwnRow() {
        let model = makeModel()
        let headers = ["\"obsID\"", "\"Cal. Lev.\"", "\"publisherID\""]
        let rows = (1...3).map { ["oezt010e0", "\($0)", "ivo://cadc.nrc.ca/mirror/HST?oezt010e0/oezt010e0-L\($0)"] }
        model.loadResults(headers: headers, rows: rows, query: "Q", maxRec: 10)
        XCTAssertEqual(model.results.map(\.id), rows.map { $0[2] })
    }

    func testARepeatedIdIsNumbered() {
        let model = makeModel()
        model.loadResults(headers: ["\"obsID\""], rows: [["a"], ["a"], ["b"]], query: "Q", maxRec: 10)
        XCTAssertEqual(model.results.map(\.id), ["a", "a#2", "b"])
    }

    /// QA L1: a proposal id is text whatever the first rows hold, and
    /// Download holds a publisher ID, not a yes or no.
    func testProposalIDAndDownloadAreText() {
        let model = makeModel()
        model.loadResults(headers: ["\"Proposal ID\"", "\"Download\""],
                          rows: [["15326", "ivo://cadc.nrc.ca/HST?a/b"], ["17205", ""]], query: "Q", maxRec: 10)
        XCTAssertEqual(model.columns.column(id: "proposalid")?.kind, .text)
        XCTAssertEqual(model.columns.column(id: "download")?.kind, .text)
    }

    // MARK: - Duplicate header disambiguation

    func testDuplicateCleanedHeadersAreDisambiguated() {
        let model = makeModel()
        // "Time (s)" and "Time.s" both normalize to "times"
        let headers = ["\"Time (s)\"", "\"Time.s\""]
        let rows = [["10", "20"]]
        model.loadResults(headers: headers, rows: rows, query: "Q", maxRec: 1)
        let ids = model.columns.list.map(\.id)
        XCTAssertEqual(ids.count, 2)
        XCTAssertEqual(Set(ids).count, 2, "Duplicate cleaned ids should be disambiguated")
    }

    // MARK: - Max Record Reached

    func testMaxRecordReachedTrue() {
        let model = makeModel()
        let rows = (0..<5).map { _ in ["JWST", "M31", "10.68", "2"] }
        model.loadResults(headers: sampleHeaders, rows: rows, query: "SELECT *", maxRec: 5)

        XCTAssertTrue(model.maxRecordReached)
    }

    func testMaxRecordReachedFalse() {
        let model = makeModel()
        model.loadResults(headers: sampleHeaders, rows: sampleRows, query: "SELECT *", maxRec: 30000)

        XCTAssertFalse(model.maxRecordReached)
    }

    // MARK: - Column Visibility

    func testDefaultVisibleColumns() {
        let model = makeModel()
        model.loadResults(headers: sampleHeaders, rows: sampleRows, query: "SELECT *", maxRec: 30000)

        XCTAssertTrue(model.columns.column(id: "collection")?.visible == true)
        XCTAssertTrue(model.columns.column(id: "callev")?.visible == true)
    }

    /// A query of its own — the ADQL tab, `execute_adql_query` — shows the
    /// columns it asked for. None being the standard search's, all were
    /// hidden and the table was blank: only the previews' icons (live,
    /// 2026-11-14). The standard search keeps its own choice, and a column
    /// the person hid stays hidden.
    func testAQueryOfItsOwnShowsTheColumnsItAskedFor() {
        let model = makeModel()
        let headers = ["observationID", "target_name", "energy_restwav", "publisherID"]
        let rows = [["a1", "16293-2422", "0.0013654", "ivo://cadc.nrc.ca/JCMT?a1/reduced-219560MHz"]]
        model.loadResults(headers: headers, rows: rows, query: "SELECT o.observationID, ...", maxRec: 20)
        XCTAssertEqual(model.columns.visible.map(\.id), ["observationid", "target_name", "energy_restwav", "publisherid"])

        model.loadResults(headers: sampleHeaders + ["\"Publisher ID\""], rows: sampleRows.map { $0 + ["ivo://x"] },
                          query: "SELECT *", maxRec: 30000)
        XCTAssertEqual(model.columns.visible.map(\.id), ["collection", "targetname", "ra(j20000)", "callev"],
                       "the standard search: its own columns")

        model.loadResults(headers: headers, rows: rows, query: "SELECT o.observationID, ...", maxRec: 20)
        model.toggleColumnVisibility("energy_restwav")
        model.loadResults(headers: headers, rows: rows, query: "SELECT o.observationID, ...", maxRec: 20)
        XCTAssertEqual(model.columns.visible.map(\.id), ["observationid", "target_name", "publisherid"], "hidden by the person")
        model.resetColumnVisibility()
        XCTAssertEqual(model.columns.visible.count, 4, "Reset to Defaults: the query's columns again, not none")
    }

    func testAHeaderThatLooksLikeASuffixKeepsAnIdOfItsOwn() {
        let columns = SearchResultColumns(headers: ["foo", "foo", "foo_2"], sampleRows: [["a", "b", "c"]])
        XCTAssertEqual(Set(columns.list.map(\.id)).count, 3)
        for column in columns.list {
            XCTAssertEqual(columns.column(id: column.id)?.index, column.index)
        }
    }

    func testAColumnThatStartsEmptyIsStillReadAsNumbers() {
        let rows = Array(repeating: [""], count: 40) + [["10.5"], ["9"]]
        XCTAssertEqual(SearchResultColumns(headers: ["sparse"], sampleRows: rows).list[0].kind, .number)
    }

    func testOnlyADateIsReadAsADate() {
        func kind(_ value: String) -> ColumnKind {
            SearchResultColumns(headers: ["code"], sampleRows: [[value]]).list[0].kind
        }
        for date in ["2024-03-15", "2024-03-15T12:00:00.000", "2024-03-15 12:00:00"] {
            XCTAssertEqual(kind(date), .isoDate, date)
        }
        for other in ["1234-56-7890", "2024-13-01", "2024-03-15foo", "٢٠٢٤-03-15"] {
            XCTAssertEqual(kind(other), .text, other)
        }
    }

    func testColumnVisibilityToggle() {
        let model = makeModel()
        model.loadResults(headers: sampleHeaders, rows: sampleRows, query: "SELECT *", maxRec: 30000)

        let id = model.columns.list[0].id
        let wasVisible = model.columns.list[0].visible
        model.toggleColumnVisibility(id)
        XCTAssertEqual(model.columns.list[0].visible, !wasVisible)
    }

    func testVisibleColumnsFiltersCorrectly() {
        let model = makeModel()
        model.loadResults(headers: sampleHeaders, rows: sampleRows, query: "SELECT *", maxRec: 30000)

        let before = model.columns.visible.count
        model.toggleColumnVisibility("collection")
        XCTAssertEqual(model.columns.visible.count, before - 1)
    }

    func testToggleVisibilityReflectedInColumnsVisible() {
        // Locks in `columns.visible` as the single canonical source of truth for
        // visible columns after removal of the transitional `visibleColumns` alias.
        let model = makeModel()
        model.loadResults(headers: sampleHeaders, rows: sampleRows, query: "SELECT *", maxRec: 30000)

        let id = model.columns.list[0].id
        XCTAssertTrue(model.columns.visible.contains { $0.id == id })

        model.toggleColumnVisibility(id)
        XCTAssertFalse(model.columns.visible.contains { $0.id == id })

        model.toggleColumnVisibility(id)
        XCTAssertTrue(model.columns.visible.contains { $0.id == id })
    }

    func testResetColumnVisibility() {
        let model = makeModel()
        model.loadResults(headers: sampleHeaders, rows: sampleRows, query: "SELECT *", maxRec: 30000)

        model.toggleColumnVisibility("collection")
        model.toggleColumnVisibility("targetname")
        model.resetColumnVisibility()

        XCTAssertTrue(model.columns.column(id: "collection")?.visible == true)
        XCTAssertTrue(model.columns.column(id: "targetname")?.visible == true)
    }

    // MARK: - Export URL

    func testExportURLFormation() {
        let model = makeModel()
        model.loadResults(headers: sampleHeaders, rows: sampleRows, query: "SELECT * FROM caom2.Plane", maxRec: 30000)

        let csvURL = model.exportURL(format: "csv")
        XCTAssertNotNil(csvURL)
        let urlString = csvURL!.absoluteString
        XCTAssertTrue(urlString.contains("FORMAT=csv"))
        XCTAssertTrue(urlString.contains("LANG=ADQL"))
        XCTAssertTrue(urlString.contains("argus/sync"))
    }

    func testExportURLNilWhenNoQuery() {
        let model = makeModel()
        XCTAssertNil(model.exportURL(format: "csv"))
    }

    // MARK: - ADQL Query Storage

    func testADQLQueryStoredOnLoad() {
        let model = makeModel()
        let query = "SELECT * FROM caom2.Plane WHERE Observation.collection = 'JWST'"
        model.loadResults(headers: sampleHeaders, rows: sampleRows, query: query, maxRec: 30000)

        XCTAssertEqual(model.adqlQuery, query)
    }

    // The ADQL editor binds to `adqlQuery` as its single upstream source of
    // truth (`.onChange(of: adqlQuery, initial: true)` copies it into the
    // editable buffer). These tests pin the property values that drive that
    // sync — covering the paths the editor relies on at the model level, since
    // the view-level `.onChange` itself is not directly unit-testable.

    func testADQLQueryAssignedDirectlyForSavedQueryLoad() {
        // SearchRootView's saved-query "Load" action assigns the saved ADQL
        // straight onto `resultsModel.adqlQuery` (no re-run) before switching
        // to the ADQL tab. The editor then reads this non-empty value.
        let model = makeModel()
        let saved = "SELECT TOP 10 * FROM caom2.Observation"
        model.adqlQuery = saved

        XCTAssertEqual(model.adqlQuery, saved)
    }

    func testADQLQueryOverwrittenByLaterLoad() {
        // A non-empty upstream value overwrites whatever was there before,
        // matching the editor's guard (only non-empty upstream values sync).
        let model = makeModel()
        model.adqlQuery = "SELECT 1"
        let next = "SELECT * FROM caom2.Plane WHERE Plane.calibrationLevel = 2"
        model.loadResults(headers: sampleHeaders, rows: sampleRows, query: next, maxRec: 30000)

        XCTAssertEqual(model.adqlQuery, next)
    }
    /// A server that fails says nothing about the files, and is asked again.
    func testADataLinkThatFailsSaysSoAndIsNotKept() async throws {
        let asked = Locked(0)
        MockURLProtocol.requestHandler = { request in
            asked.increment()
            return (HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!, Data())
        }
        defer { MockURLProtocol.requestHandler = nil }
        let client = TAPClient(session: MockURLProtocol.mockSession())
        for _ in 0..<2 {
            let links = try await client.fetchDataLinks(publisherID: "ivo://cadc.nrc.ca/CFHT?1/1p")
            XCTAssertEqual(links.faults.count, 1)
        }
        XCTAssertEqual(asked.value, 2)
    }

    func testAResolverAnswerWithoutAPositionIsAMiss() async {
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data())
        }
        defer { MockURLProtocol.requestHandler = nil }
        do {
            _ = try await TAPClient(session: MockURLProtocol.mockSession()).resolveTarget(name: "M31")
            XCTFail("no position is not a position")
        } catch {}
    }
}

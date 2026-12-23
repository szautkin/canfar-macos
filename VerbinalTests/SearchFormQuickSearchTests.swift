// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

@MainActor
final class SearchFormQuickSearchTests: XCTestCase {

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    /// A model that answers every request itself.
    private func makeModel() -> SearchFormModel {
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
             Data("observationID\nobs-1\n".utf8))
        }
        return SearchFormModel(
            tapClient: TAPClient(session: MockURLProtocol.mockSession()),
            recentSearchStore: RecentSearchStore(fileName: temporaryStoreName("quick-recent")),
            savedQueryStore: SavedQueryStore(fileName: temporaryStoreName("quick-saved")))
    }

    func testPINameQuickSearchAssignsField() async {
        let model = makeModel()
        let outcome = await model.quickSearch(columnID: "piname", rawValue: "  Jane Doe ")
        XCTAssertEqual(model.formState.piName, "Jane Doe")
        XCTAssertEqual(outcome, .completed(rows: 1))
        XCTAssertTrue(model.resultsModel.adqlQuery.contains("jane doe") || model.resultsModel.adqlQuery.contains("Jane Doe"),
                      model.resultsModel.adqlQuery)
    }

    func testQuickSearchFillsTheFieldOfEachColumn() async {
        let model = makeModel()
        await model.quickSearch(columnID: "proposalid", rawValue: "11095")
        XCTAssertEqual(model.formState.proposalID, "11095")
        model.formState.resolver = .none
        await model.quickSearch(columnID: "targetname", rawValue: "M51")
        XCTAssertEqual(model.formState.target, "M51")
        XCTAssertEqual(model.formState.resolver, .all, "a name needs a resolver")
        await model.quickSearch(columnID: "instrument", rawValue: "ACS/WFC")
        XCTAssertEqual(model.formState.selectedInstruments, ["ACS/WFC"])
    }

    func testAnEmptyValueOrAnUnknownColumnSearchesNothing() async {
        let model = makeModel()
        for (column, value) in [("piname", "   "), ("piname", ""), ("callev", "2")] {
            let outcome = await model.quickSearch(columnID: column, rawValue: value)
            XCTAssertNil(outcome, "\(column) \(value)")
        }
        XCTAssertFalse(model.formState.hasValues)
        XCTAssertEqual(model.resultsModel.adqlQuery, "")
    }

    func testQuickSearchableIdsIncludeExpected() {
        // Regression guard — removing a column from the quick-search set is
        // a visible UX change; tests catch accidental shrinkage.
        let expected: Set<String> = [
            "piname", "proposalid", "targetname", "collection", "instrument",
        ]
        XCTAssertEqual(SearchFormModel.quickSearchableColumnIDs, expected)
    }

    func testClearDataTrainCascadeForCollection() async {
        let model = makeModel()
        model.formState.selectedCollections = ["A"]
        model.formState.selectedInstruments = ["I"]
        model.formState.selectedFilters = ["F"]
        // A collection link overwrites that field and clears the choices under it.
        await model.quickSearch(columnID: "collection", rawValue: "JWST")
        XCTAssertEqual(model.formState.selectedCollections, ["JWST"])
        XCTAssertTrue(model.formState.selectedInstruments.isEmpty)
        XCTAssertTrue(model.formState.selectedFilters.isEmpty)
    }
}

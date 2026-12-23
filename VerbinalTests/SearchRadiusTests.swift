// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Plan 30 R: a Radius field, as the Windows app has, and a search an
/// assistant can start without waiting — so cancel_search has one to stop.
@MainActor
final class SearchRadiusTests: XCTestCase {

    private func params(_ target: String, radius: String = "") -> SpatialBuilder.Params {
        SpatialBuilder.Params(target: target, resolver: .all, resolverCoords: ("210.802429", "54.34875"), pixelScale: "",
                              searchRadius: radius)
    }

    func testTheRadiusFieldSetsTheCone() {
        XCTAssertEqual(SpatialBuilder.circle(params("M101"))?.radius ?? 0, 1.0 / 60, accuracy: 1e-12, "1′ when empty")
        XCTAssertEqual(SpatialBuilder.circle(params("M101", radius: "0.2"))?.radius ?? 0, 0.2, accuracy: 1e-12)
        XCTAssertEqual(SpatialBuilder.circle(params("M101 0.5deg", radius: "0.2"))?.radius ?? 0, 0.5, accuracy: 1e-12,
                       "a radius typed after the target takes precedence")
        XCTAssertEqual(SpatialBuilder.circle(params("210.8 54.35", radius: "5'"))?.radius ?? 0, 5.0 / 60, accuracy: 1e-12,
                       "a pasted position too")
        let adql = SpatialBuilder.buildWhere(params("M101", radius: "0.2")).joined()
        XCTAssertTrue(adql.contains("CIRCLE('ICRS', 210.802429, 54.34875, 0.2)"), adql)
    }

    /// A name of two words keeps the Radius field's cone: "SN 2023ixf" searched
    /// 1′, and "NGC 1275" would have been 1275° (QA 76-S-1).
    func testANameOfTwoWordsKeepsTheField() {
        for name in ["SN 2023ixf", "NGC 1275", "HD 209458", "61 Cyg", "TIC 261136679", "3C 273"] {
            XCTAssertEqual(SpatialBuilder.circle(params(name, radius: "0.02"))?.radius ?? 0, 0.02, accuracy: 1e-12, name)
            XCTAssertEqual(SpatialBuilder.circle(params(name))?.radius ?? 0, 1.0 / 60, accuracy: 1e-12, name)
            XCTAssertEqual(SpatialBuilder.nameAndRadius(name).name, name)
            XCTAssertNil(SpatialBuilder.nameAndRadius(name).radius, name)
        }
        let typed = SpatialBuilder.nameAndRadius("NGC 1275 5'")
        XCTAssertEqual(typed.name, "NGC 1275", "the resolver is asked about the name alone")
        XCTAssertEqual(typed.radius ?? 0, 5.0 / 60, accuracy: 1e-12)
        XCTAssertEqual(SpatialBuilder.nameAndRadius("SN 2023ixf 30arcsec").radius ?? 0, 30.0 / 3600, accuracy: 1e-12)
        XCTAssertEqual(SpatialBuilder.nameAndRadius("M101 0.2deg").name, "M101")
        XCTAssertEqual(SpatialBuilder.circle(params("SN 2023ixf 0.1deg", radius: "0.02"))?.radius ?? 0, 0.1, accuracy: 1e-12)
    }

    func testWhatTheFieldTakes() {
        XCTAssertEqual(SpatialBuilder.radiusDegrees("0.2"), 0.2)
        XCTAssertEqual(SpatialBuilder.radiusDegrees("30 arcsec") ?? 0, 30.0 / 3600, accuracy: 1e-12)
        XCTAssertEqual(SpatialBuilder.radiusDegrees("5'") ?? 0, 5.0 / 60, accuracy: 1e-12)
        XCTAssertNil(SpatialBuilder.radiusDegrees(""))
        XCTAssertNil(SpatialBuilder.radiusDegrees("wide"))
        XCTAssertNil(SpatialBuilder.radiusDegrees("0"))
    }

    /// A search saved before the field still loads; one saved with it keeps it.
    func testSavedSearchesKeepTheRadius() throws {
        let state = SearchFormState()
        state.target = "M101"
        state.searchRadius = "0.2"
        let restored = try JSONDecoder().decode(SearchFormSnapshot.self, from: JSONEncoder().encode(state.toSnapshot()))
        let back = SearchFormState()
        back.loadFromSnapshot(restored)
        XCTAssertEqual(back.searchRadius, "0.2")

        let before = try JSONEncoder().encode(SearchFormSnapshot(target: "M31"))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: before) as? [String: Any])
        json.removeValue(forKey: "searchRadius")
        let old = try JSONDecoder().decode(SearchFormSnapshot.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(old.target, "M31")
        XCTAssertNil(old.searchRadius)
    }

    func testTheToolsTakeTheRadiusAndTheWait() async throws {
        // Each request is answered only once the test lets it be.
        let gate = DispatchSemaphore(value: 0)
        let held = Locked(false)
        MockURLProtocol.requestHandler = { request in
            if held.value { _ = gate.wait(timeout: .now() + 5) }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data("observationID\nobs-1\n".utf8))
        }
        defer { MockURLProtocol.requestHandler = nil }
        let model = SearchFormModel(
            tapClient: TAPClient(session: MockURLProtocol.mockSession()),
            recentSearchStore: RecentSearchStore(fileName: temporaryStoreName("radius-recent")),
            savedQueryStore: SavedQueryStore(fileName: temporaryStoreName("radius-saved")))
        let state = AppState(searchModel: model)
        let tools = state.makeAgentTools()
        let context = AIToolContext.test()
        let set = try XCTUnwrap(tools.first { $0.definition.name == "set_search_form" })
        _ = await set.invoke(arguments: Data(#"{"target":"M101","searchRadius":0.2}"#.utf8), context: context)
        XCTAssertEqual(state.searchModel.formState.searchRadius, "0.2")
        let get = try XCTUnwrap(tools.first { $0.definition.name == "get_search_form" })
        guard case .data(let body) = await get.invoke(arguments: Data("{}".utf8), context: context) else { return XCTFail() }
        let form = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(form["searchRadius"] as? Double, 0.2)

        model.formState.reset()
        for (name, call) in [("set_search_form", #"{"observationID":"obs","execute":true,"wait":false}"#),
                             ("set_adql_editor", #"{"adql":"SELECT TOP 1 * FROM caom2.Observation","execute":true,"wait":false}"#)] {
            let tool = try XCTUnwrap(tools.first { $0.definition.name == name })
            let schema = try XCTUnwrap(JSONSerialization.jsonObject(
                with: JSONEncoder().encode(tool.definition.inputSchema)) as? [String: Any])
            XCTAssertNotNil((schema["properties"] as? [String: Any])?["wait"], name)
            model.resultsModel.loadResults(headers: [], rows: [], query: "", maxRec: 1)
            held.set(true)
            guard case .data(let data) = await tool.invoke(arguments: Data(call.utf8), context: context) else {
                gate.signal()
                return XCTFail(name)
            }
            let said = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(said["started"] as? Bool, true, "\(name) answers while the search still runs: \(said)")
            held.set(false)
            gate.signal()
            try await eventually("\(name)'s search ends") { !model.isSearching && model.resultsModel.totalRows == 1 }
        }
    }
}

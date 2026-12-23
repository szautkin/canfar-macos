// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

final class ADQLBuilderTests: XCTestCase {

    /// The WHERE clause's parts. Asked of the whole query, a column's name is
    /// found in the SELECT list whether it is filtered on or not.
    private func clauses(_ state: SearchFormState, resolved: (ra: String, dec: String)? = nil) -> [String] {
        let query = ADQLBuilder.buildQuery(formState: state, resolverCoords: resolved)
        let parts = query.components(separatedBy: "\nWHERE ")
        XCTAssertEqual(parts.count, 2, "one WHERE clause: \(query)")
        return parts.last?.components(separatedBy: "\nAND ") ?? []
    }

    /// Every query leaves out what CADC marks as junk.
    private let quality = "( Plane.quality_flag IS NULL OR Plane.quality_flag != 'junk' )"

    func testEmptyFormProducesQualityFilter() {
        let state = SearchFormState()
        XCTAssertEqual(clauses(state), [quality])
        let query = ADQLBuilder.buildQuery(formState: state, resolverCoords: nil)
        XCTAssertTrue(query.hasPrefix("SELECT "), "Must have SELECT")
        XCTAssertTrue(query.contains("\nFROM caom2.Plane AS Plane JOIN caom2.Observation AS Observation"), "Must have FROM")
    }

    func testTargetNameSearch() {
        let state = SearchFormState()
        state.target = "M31"
        state.resolver = .none
        XCTAssertEqual(clauses(state), ["lower(Observation.target_name) LIKE '%m31%'", quality])
    }

    func testResolvedTargetUsesCircle() {
        let state = SearchFormState()
        state.target = "M31"
        state.resolver = .all
        XCTAssertEqual(clauses(state, resolved: (ra: "10.68", dec: "41.27")),
                       ["INTERSECTS( CIRCLE('ICRS', 10.68, 41.27, \(1.0 / 60.0)), Plane.position_bounds ) = 1", quality])
    }

    func testObservationIDExactMatch() {
        let state = SearchFormState()
        state.observationID = "ia5q06010"
        XCTAssertEqual(clauses(state), ["lower(Observation.observationID) = 'ia5q06010'", quality])
    }

    func testPINameWildcard() {
        let state = SearchFormState()
        state.piName = "Abraham"
        XCTAssertEqual(clauses(state), ["lower(Observation.proposal_pi) LIKE '%abraham%'", quality])
    }

    func testIntentFilter() {
        let state = SearchFormState()
        state.intent = .science
        XCTAssertEqual(clauses(state), ["Observation.intent = 'science'", quality])
    }

    func testPublicOnlyFilter() {
        let state = SearchFormState()
        state.publicOnly = true
        // The day is read by the builder: the one before or after midnight.
        let before = SharedFormatters.yyyyMMddUTC.string(from: Date())
        let found = clauses(state)
        let after = SharedFormatters.yyyyMMddUTC.string(from: Date())
        XCTAssertTrue([before, after].map { ["Plane.dataRelease <= '\($0)'", quality] }.contains(found), "\(found)")
    }

    func testCollectionFilter() {
        let state = SearchFormState()
        state.selectedCollections = ["JWST"]
        XCTAssertEqual(clauses(state), ["Observation.collection = 'JWST'", quality])
    }

    func testMultipleCollectionsUseOR() {
        let state = SearchFormState()
        state.selectedCollections = ["JWST", "HST"]
        XCTAssertEqual(clauses(state), ["( Observation.collection = 'JWST' OR Observation.collection = 'HST' )", quality])
    }

    func testSelectColumnsPresent() {
        let state = SearchFormState()
        let query = ADQLBuilder.buildQuery(formState: state, resolverCoords: nil)
        XCTAssertTrue(query.contains("Observation.collection"), "Should select collection")
        XCTAssertTrue(query.contains("Plane.publisherID"), "Should select publisherID")
    }
}

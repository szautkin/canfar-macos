// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// An assistant can point at Search's form and its results, not only at
/// the tabs (plan 17 G9, QA M19).
@MainActor
final class SearchPointTargetsTests: XCTestCase {

    func testTheFormsSectionsCanBePointedAt() async throws {
        let state = AppState()
        state.currentMode = .search
        state.searchModel.selectedTab = .search
        // Scrolled out of sight too: on a small screen the last section is (CI's Mac, 1024 × 768).
        let targets = try await HostedContentView.pointTargets(state, waitingFor: "search.target", includeScrolled: true, in: self)
        for id in ["search.observation", "search.spatial", "search.target", "search.temporal", "search.spectral",
                   "search.dataTrain", "search.run"] {
            XCTAssertTrue(targets.contains(id), "\(id) in \(targets.sorted())")
        }
    }

    func testTheResultsControlsCanBePointedAt() async throws {
        let state = AppState()
        state.currentMode = .search
        // Columns shown by default, so the table has headers and filters to read.
        state.searchModel.resultsModel.loadResults(headers: ["Collection", "Target Name", "Instrument"],
                                                   rows: [["HST", "M31", "ACS/WFC"]],
                                                   query: "SELECT 1", maxRec: 10)
        state.searchModel.selectedTab = .results
        let targets = try await HostedContentView.pointTargets(state, waitingFor: "results.filters", in: self)
        for id in ["results.export", "results.columns", "results.rowsPerPage", "results.header", "results.filters"] {
            XCTAssertTrue(targets.contains(id), "\(id) in \(targets.sorted())")
        }
    }

    /// A cell with no value is still a button: it had no name (QA 80, 80-Z-3,
    /// eight in Proposal ID and P.I. Name). It says its column and that it is empty.
    func testAnEmptyCellIsNamed() async throws {
        let state = AppState()
        state.currentMode = .search
        state.searchModel.resultsModel.loadResults(headers: ["Collection", "Target Name", "Proposal ID", "P.I. Name"],
                                                   rows: [["HST", "M31", "", ""], ["CFHT", "M31", "11095", "Abraham"]],
                                                   query: "SELECT 1", maxRec: 10)
        // Every column shown, whatever was last hidden on this Mac; not saved.
        for column in state.searchModel.resultsModel.columns.list {
            state.searchModel.resultsModel.columns.setVisibility(id: column.id, visible: true)
        }
        state.searchModel.selectedTab = .results
        // The names asked for below are the English ones.
        let shown = try await HostedContentView.elements(state, locale: Locale(identifier: "en_CA"), until: { $0.contains { $0.name == "Abraham" } }, in: self)
        let said = shown.map { "\($0.kind) \($0.name ?? "—")" }
        XCTAssertTrue(shown.contains { $0.kind == .button && $0.name == "Abraham" }, "a cell with a value: its value. \(said)")
        XCTAssertTrue(shown.contains { $0.kind == .button && $0.name == "Proposal ID: no value" }, "\(said)")
        XCTAssertTrue(shown.contains { $0.kind == .button && $0.name == "P.I. Name: no value" }, "\(said)")
        XCTAssertFalse(shown.contains { $0.kind == .button && ($0.name ?? "").isEmpty }, "no button without a name: \(said)")
    }
}

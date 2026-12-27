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

    /// In the narrowest window the controls over the results wrap at their full size: beside "30000 rows
    /// (limit reached)", Export was cut to "Ex…" and Columns broke in two (QA 100, part 3).
    func testTheResultsControlsKeepTheirSizeInTheNarrowestWindow() async throws {
        let ids = ["results.export", "results.columns", "results.rowsPerPage", "results.pages"]
        for language in ["en_CA", "fr_CA"] {
            func sizes(_ width: CGFloat) async throws -> [String: CGSize] {
                let state = AppState()
                state.currentMode = .search
                state.searchModel.resultsModel.loadResults(headers: ["Collection", "Target Name"],
                                                           rows: Array(repeating: ["HST", "M31"], count: 30_000),
                                                           query: "SELECT 1", maxRec: 30_000)
                state.searchModel.selectedTab = .results
                let shown = try await HostedContentView.elements(
                    state, size: CGSize(width: width, height: 700), settle: .seconds(1), locale: Locale(identifier: language),
                    until: { Set(ids).isSubset(of: Set($0.map(\.id))) }, in: self)
                for id in ids { XCTAssertEqual(shown.filter { $0.id == id }.count, 1, "\(id), at \(Int(width)) in \(language)") }
                return Dictionary(shown.filter { ids.contains($0.id) }.map { ($0.id, $0.frame.size) }, uniquingKeysWith: { a, _ in a })
            }
            let (narrow, wide) = (try await sizes(720), try await sizes(1000))
            for id in ids {
                let (now, full) = (try XCTUnwrap(narrow[id]), try XCTUnwrap(wide[id]))
                XCTAssertGreaterThanOrEqual(now.width, full.width - 1, "\(id) in \(language)")
                XCTAssertEqual(now.height, full.height, accuracy: 1, "\(id) in \(language)")
            }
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

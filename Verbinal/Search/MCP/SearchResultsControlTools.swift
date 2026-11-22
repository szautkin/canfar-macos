// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Results-table control tools — read the in-app results the user is
/// looking at (with their live sort/filter/pagination applied) and steer
/// the table the way the user does: sort, per-column filters, page,
/// page size, column visibility, display units, and the row detail
/// sheet. Capability closures are injected by the app at wiring time.

// MARK: - get_search_results

/// Read the in-app results table: state + a page of rows.
struct GetSearchResultsTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        /// 0-based page to return; defaults to the page the user is on.
        var page: Int?
        /// Include hidden columns too (default: visible columns only).
        var allColumns: Bool?
        /// Cap on returned rows (default 200, max 1000).
        var maxRows: Int?
        /// Skip row data entirely — state + columns only.
        var includeRows: Bool?
    }

    struct Output: Encodable, Sendable {
        /// searching, ready, failed or empty: `SearchFormModel.Readiness`.
        var state = SearchFormModel.Readiness.ready.rawValue
        /// Why the last search failed, with `state: failed`.
        var searchError: String? = nil
        let hasResults: Bool
        let adqlQuery: String
        let totalRows: Int
        let filteredCount: Int
        let maxRecordReached: Bool
        let currentPage: Int
        let totalPages: Int
        let rowsPerPage: Int
        let sortColumnID: String?
        let sortAscending: Bool
        let activeFilters: [String: String]
        let columns: [Column]
        /// The page of rows actually returned (may differ from the
        /// user's current page when `page` was passed). Row values are
        /// raw server strings, positional per `columns`.
        let returnedPage: Int?
        let rowIDs: [String]
        let rows: [[String]]
        let rowsTruncated: Bool
        /// The column id holding each row's publisher ID (plan 54 D1).
        var identifierColumn: String? = nil
        /// Each returned row's publisher ID, in row order; null for a row without one.
        var publisherIDs: [String?] = []
        /// Why the rows have no publisher ID, when they have none.
        var publisherIDNote: String? = nil

        struct Column: Encodable, Sendable {
            let id: String
            let label: String
            let kind: String
            let visible: Bool
            let selectedUnit: String?
            /// The unit ids `set_results_view` `columnUnits` takes for this
            /// column; nil for a column with no unit choice (plan 30 S5).
            let units: [String]?
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_search_results",
        description: "Read the in-app Search results table exactly as the user sees it. `state` says whether it holds what was last asked for: `searching` (a search runs — the rows are the previous search's, or none: read again, or run the search with wait), `ready`, `failed` (`searchError` says why; the rows are an earlier search's) or `empty`. Then: the loaded query, row counts (total + after the user's live per-column filters), sort state, active filters, pagination, and column metadata (id, label, kind, visibility, selected display unit). Returns one page of raw row values (positional per `columns`) plus `rowIDs` for `open_observation_detail` — each row's plane publisher ID, so each calibration level of an observation is its own row — and `publisherIDs`, each returned row's publisher ID (null when it has none; `publisherIDNote` says why and what to join), from the column `identifierColumn`, whatever the query called it. get_preview_image, get_data_links, get_observation_caom2 and download_observation take it, or take `row` (0-based on the page shown) instead. Column `id`s are stable keys shared with Verbinal for Windows (built from the header: \"RA (J2000.0)\" is `ra(j20000)`); `label` is the column's name. `download` holds the plane's publisher ID when it can be downloaded. Pass `page` to read a different page than the one on screen, `allColumns: true` to include hidden columns, `includeRows: false` for state only. Rows are capped by `maxRows` (default 200, max 1000).",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "page":        { "type": "integer", "minimum": 0, "description": "0-based page; defaults to the user's current page." },
            "allColumns":  { "type": "boolean", "description": "Include hidden columns (default false)." },
            "maxRows":     { "type": "integer", "minimum": 1, "maximum": 1000, "description": "Row cap for this response (default 200)." },
            "includeRows": { "type": "boolean", "description": "Set false for state + columns only." }
          },
          "additionalProperties": false
        }
        """#
    )

    let snapshot: @Sendable (Args) async -> Output
    /// The search's readiness and error, read with the snapshot.
    var readiness: @Sendable () async -> (state: SearchFormModel.Readiness, error: String?) = { (.ready, nil) }

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        // Read first: a search ending in between reads as still running,
        // never its old rows as the new ones.
        let now = await readiness()
        var output = await snapshot(args)
        output.state = now.state.rawValue
        output.searchError = now.state == .failed ? now.error : nil
        return output
    }
}

// MARK: - set_results_view

/// Steer the results table: sort, filters, pagination, column
/// visibility, display units. Live-applied view state.
struct SetResultsViewTool: AITool {
    static let verbClass: VerbClass = .viewState
    static let agentSafe: Bool = true

    struct Args: Decodable, Sendable {
        var sortColumnID: String?
        var sortAscending: Bool?
        var clearSort: Bool?
        /// Merge semantics: provided keys are set; empty-string values
        /// clear that column's filter.
        var filters: [String: String]?
        var clearFilters: Bool?
        var page: Int?
        var rowsPerPage: Int?
        /// Exact set of visible column ids (unlisted columns hide).
        var visibleColumns: [String]?
        var resetColumnVisibility: Bool?
        /// columnID → unitID for multi-unit columns.
        var columnUnits: [String: String]?
    }

    enum ApplyResult: Sendable {
        case applied(Summary)
        case rejected(String)

        struct Summary: Sendable {
            let filteredCount: Int
            let currentPage: Int
            let totalPages: Int
            /// A page past the last, shown as the last (QA 76 S4: page 1 of one page, unsaid).
            var note: String? = nil
        }
    }

    struct Output: Encodable, Sendable {
        let applied: Bool
        let filteredCount: Int
        let currentPage: Int
        let totalPages: Int
        let note: String?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "set_search_results_view",
        description: "Steer the in-app Search results table the way the user does — all fields optional, provide only what should change. `sortColumnID` sorts (with `sortAscending`, default true); `clearSort` removes sorting. `filters` merges per-column filter text (same syntax the user types: substrings, or `>`, `<`, `..` on numeric columns; empty string clears a column); `clearFilters` removes all. `page` (0-based; one past the last shows the last, and `note` says so) and `rowsPerPage` (50/100/500, or 0 for all — capped at 2000) paginate. `visibleColumns` sets the exact visible set; `resetColumnVisibility` restores defaults. `columnUnits` maps columnID → unitID for multi-unit columns. Returns the resulting filtered count and pagination. Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "sortColumnID":  { "type": "string", "description": "Column id to sort by." },
            "sortAscending": { "type": "boolean", "description": "Sort direction (default true when sortColumnID is set)." },
            "clearSort":     { "type": "boolean", "description": "Remove sorting." },
            "filters":       { "type": "object", "additionalProperties": { "type": "string" }, "description": "columnID → filter text; empty string clears that column." },
            "clearFilters":  { "type": "boolean", "description": "Remove every column filter." },
            "page":          { "type": "integer", "minimum": 0, "description": "0-based page to show." },
            "rowsPerPage":   { "type": "integer", "enum": [50, 100, 500, 0], "description": "Rows per page; 0 = all (capped at 2000)." },
            "visibleColumns": { "type": "array", "items": { "type": "string" }, "description": "Exact set of visible column ids." },
            "resetColumnVisibility": { "type": "boolean", "description": "Restore default column visibility." },
            "columnUnits":   { "type": "object", "additionalProperties": { "type": "string" }, "description": "columnID → unitID for multi-unit columns." }
          },
          "additionalProperties": false
        }
        """#
    )

    let apply: @Sendable (Args) async -> ApplyResult

    func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
        let args: Args
        do {
            args = try JSONDecoder().decode(Args.self, from: arguments)
        } catch {
            return .failed(.invalidArgument(ArgumentProblem.said(error)))
        }
        switch await apply(args.withColumnIDs()) {
        case .rejected(let message):
            return .failed(.invalidArgument(message))
        case .applied(let summary):
            do {
                let bytes = try JSONEncoder().encode(Output(
                    applied: true,
                    filteredCount: summary.filteredCount,
                    currentPage: summary.currentPage,
                    totalPages: summary.totalPages,
                    note: summary.note))
                return .data(bytes)
            } catch {
                return .failed(.backendError(errorWords(error)))
            }
        }
    }
}

extension SetResultsViewTool.Args {
    /// The same arguments with each column id as the table has it: the
    /// corrected spelling of a position column becomes the table's own
    /// (`ra(j2000)` → `ra(j20000)`, plan 36 1.6).
    func withColumnIDs() -> Self {
        func own(_ id: String) -> String { SearchResultColumns.aliases[id] ?? id }
        var copy = self
        copy.sortColumnID = sortColumnID.map(own)
        copy.visibleColumns = visibleColumns?.map(own)
        copy.filters = filters.map { Dictionary($0.map { (own($0.key), $0.value) }, uniquingKeysWith: { _, last in last }) }
        copy.columnUnits = columnUnits.map { Dictionary($0.map { (own($0.key), $0.value) }, uniquingKeysWith: { _, last in last }) }
        return copy
    }
}

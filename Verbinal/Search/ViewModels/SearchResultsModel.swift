// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation

/// Manages search-results state: filtering, sorting, pagination, column visibility, and export.
///
/// **Pipeline**: the model maintains *stored* `displayedRows`, `filteredCount`, and
/// `totalPages` that are recomputed exactly once on any state mutation via
/// ``refresh(resettingPage:)``. This avoids the recomputation storm of the previous
/// design where each view read (info bar, header, body) triggered a full
/// filter + sort pass through chained computed properties.
///
/// **Filter contract**: `columnFilters` are matched (case-insensitive substring)
/// against a per-row, per-column `searchIndex` built at load time that contains
/// both the raw CSV value and its formatted display string. A user typing
/// `"Cal"` in the `callev` filter matches rows whose raw value is `"1"`.
///
/// **Sort contract**: comparator is chosen by ``SearchResultColumn/kind`` (inferred
/// from samples at load, with overrides for known column ids). Numeric columns
/// reject non-finite values (NaN/Inf) and fall back to the row id for
/// deterministic tie-breaking.
@Observable
@MainActor
final class SearchResultsModel {
    // MARK: - Source data

    /// All loaded rows, in server order.
    private(set) var results: [SearchResult] = []

    /// The loaded row of an observation, by its publisher ID.
    func result(publisherID: String) -> SearchResult? {
        let wanted = publisherID.trimmingCharacters(in: .whitespacesAndNewlines)
        return results.first { columns.publisherID(in: $0) == wanted }
    }
    /// Column metadata — owns id→index lookup and visibility.
    var columns: SearchResultColumns = SearchResultColumns()
    /// User-selected display unit per column (only meaningful for multi-unit
    /// columns registered in ``CellFormatterRegistry/sets``). Absent entries
    /// mean "use the formatter's default unit".
    private(set) var selectedUnits: [String: String] = [:]
    /// Persistence backend for unit selections. Extracted as a protocol so
    /// tests inject an in-memory store instead of leaking to UserDefaults.
    private let unitStore: any ColumnUnitStore
    /// Total number of rows loaded (= `results.count`; retained for test compat).
    private(set) var totalRows: Int = 0
    /// True when the server capped the response at `maxRec`.
    private(set) var maxRecordReached = false
    /// Original ADQL query used to populate the model — consumed by URL export.
    /// Readable/writeable: ``SearchRootView`` copies a saved query's ADQL here
    /// to prefill the ADQL editor tab without re-running the search.
    var adqlQuery = ""
    /// Why the loaded rows have no publisher ID, when their query said
    /// (plan 54 C3); shown above the table.
    private(set) var identifierGap: ADQLIdentifier.Gap?

    // MARK: - Derived state (updated only via `refresh`)

    /// The slice currently rendered by the view: filtered + sorted + paginated.
    private(set) var displayedRows: [SearchResult] = []
    /// Number of rows matching the active filter (before pagination).
    private(set) var filteredCount: Int = 0
    /// Number of pages in the current filtered result given `rowsPerPage`.
    private(set) var totalPages: Int = 1

    // MARK: - Agent detail-request bridge

    /// Pending "open this row's detail sheet" request from the
    /// `open_observation_detail` agent tool. Same shape as the AppState
    /// pending bridges: the sheet is `@State` local to `SearchResultsView`,
    /// so the view consumes this via `.task(id:)`. The `id` keeps repeat
    /// requests for the same row re-firing.
    struct PendingDetailRequest: Equatable {
        let id = UUID()
        let rowID: String
    }
    var pendingDetailRequest: PendingDetailRequest?
    /// The row whose detail sheet is open, as the view reports it — the
    /// sheet is its @State, and `get_current_view` must still see it.
    var openDetailRowID: String?

    /// Look up a loaded row by its stable id (obsid / publisherID / synthetic).
    func result(forID id: String) -> SearchResult? {
        results.first { $0.id == id }
    }

    // MARK: - Filter, sort, pagination state

    /// Per-column filter text. Empty entries are removed eagerly to keep the map tight.
    var columnFilters: [String: String] = [:] {
        didSet { refresh(resettingPage: true) }
    }

    var sortColumnID: String? {
        didSet { refresh(resettingPage: true) }
    }

    var sortAscending: Bool = true {
        didSet { refresh(resettingPage: true) }
    }

    /// Rows per page. `0` means "all" but is capped by `maxRowsForAll`.
    var rowsPerPage: Int = 100 {
        didSet { refresh(resettingPage: false) }
    }

    /// Zero-based page index. Clamped in ``refresh(resettingPage:)``.
    ///
    /// When ``refresh(resettingPage:)`` drives the change, the didSet is
    /// suppressed (see ``suppressPageDidSet``): the refresh itself will
    /// paginate and assign `displayedRows` exactly once, so running the
    /// light-weight rebuild here too would recompute filter+sort a second
    /// time for no reason.
    var currentPage: Int = 0 {
        didSet {
            if suppressPageDidSet { return }
            if currentPage != oldValue { rebuildDisplayedRows() }
        }
    }

    /// Gate that lets ``refresh(resettingPage:)`` mutate `currentPage` without
    /// triggering the standalone rebuild path.
    private var suppressPageDidSet = false

    /// Set while `changeTogether` runs: what the refresh it owes must reset.
    @ObservationIgnored private var owedRefresh: (holding: Bool, reset: Bool?) = (false, nil)

    /// Several changes to sort, filters or page size, filtered and sorted once.
    func changeTogether(_ changes: () -> Void) {
        owedRefresh.holding = true
        changes()
        let reset = owedRefresh.reset
        owedRefresh = (false, nil)
        if let reset { refresh(resettingPage: reset) }
    }

    /// Upper bound when `rowsPerPage == 0` (the "All" option). LazyVStack cannot
    /// safely render unbounded rows; this is a defensive cap until Phase 6
    /// migrates to native `Table` with row virtualization.
    static let maxRowsForAll = 2000

    static let rowsPerPageOptions: [Int] = [50, 100, 500, 0]

    // MARK: - Init

    init(unitStore: any ColumnUnitStore = UserDefaultsColumnUnitStore()) {
        self.unitStore = unitStore
    }

    // MARK: - Loading

    /// Replace the loaded rows. Resets sort, filter, and pagination state.
    func loadResults(headers: [String], rows: [[String]], query: String, maxRec: Int,
                     gap: ADQLIdentifier.Gap? = nil) {
        adqlQuery = query
        identifierGap = gap
        columnFilters = [:]          // didSet triggers refresh — we'll rebuild everything below
        sortColumnID = nil
        currentPage = 0

        columns = SearchResultColumns(headers: headers, sampleRows: rows)
        columns.applyPersistedVisibility()

        // Hydrate per-column unit selections from persistence — only for the
        // columns the current result set actually contains. Keeps `selectedUnits`
        // from leaking stale entries across searches with different schemas.
        selectedUnits = [:]
        for col in columns.list {
            if CellFormatterRegistry.availableUnits(for: col.id) == nil { continue }
            if let stored = unitStore.selectedUnit(forColumnID: col.id) {
                selectedUnits[col.id] = stored
            }
        }

        // Each row its own id: a second row with the same one is numbered.
        var taken: [String: Int] = [:]
        results = rows.enumerated().map { rowIndex, row in
            let base = Self.rowID(row, columns: columns, rowIndex: rowIndex)
            let seen = (taken[base] ?? 0) + 1
            taken[base] = seen
            return Self.buildResult(
                row: row,
                id: seen == 1 ? base : "\(base)#\(seen)",
                columns: columns,
                selectedUnits: selectedUnits
            )
        }

        totalRows = results.count
        maxRecordReached = totalRows >= maxRec

        refresh(resettingPage: true)
    }

    /// A row's id: its plane's publisher ID, which names one calibration
    /// level of one observation — the observation ID is shared by all of
    /// them (QA M1: `oezt010e0` at levels 1, 2 and 3 was one id) — or, in
    /// results of observations, its URI (plan 54); else the observation ID,
    /// else its place.
    static func rowID(_ row: [String], columns: SearchResultColumns, rowIndex: Int) -> String {
        var raw = row
        while raw.count < columns.count { raw.append("") }
        let pub = columns.identifier.map { obtain(rawValue: raw, id: $0.id, columns: columns) } ?? ""
        if !pub.isEmpty { return pub }
        let obsid = obtain(rawValue: raw, id: "obsid", columns: columns)
        return obsid.isEmpty ? "row_\(rowIndex)" : obsid
    }

    /// Construct a ``SearchResult`` from a single CSV row and its id,
    /// building its per-column search haystack.
    private static func buildResult(
        row: [String],
        id: String,
        columns: SearchResultColumns,
        selectedUnits: [String: String]
    ) -> SearchResult {
        // rawValues is the positional row; pad shorter rows so indexing is safe.
        var raw = row
        while raw.count < columns.count { raw.append("") }

        // Per-column lowercased haystack (raw + formatted), built once using
        // the column's currently-selected unit if any. Unit changes trigger
        // a targeted index rebuild via `rebuildSearchIndex(for:)`.
        var searchIndex: [String] = []
        searchIndex.reserveCapacity(columns.count)
        for col in columns.list {
            let rawCell = raw[col.index]
            let formatted = CellFormatterRegistry.format(
                id: col.id,
                raw: rawCell,
                unitID: selectedUnits[col.id]
            )
            if rawCell == formatted {
                searchIndex.append(rawCell.lowercased())
            } else {
                searchIndex.append(rawCell.lowercased() + "\u{1F} " + formatted.lowercased())
            }
        }

        return SearchResult(id: id, rawValues: raw, searchIndex: searchIndex)
    }

    private static func obtain(rawValue: [String], id: String, columns: SearchResultColumns) -> String {
        guard let col = columns.column(id: id), rawValue.indices.contains(col.index) else { return "" }
        return rawValue[col.index]
    }

    // MARK: - Mutations

    /// Apply a filter to a column; empty strings remove the entry.
    func setFilter(_ columnID: String, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            columnFilters.removeValue(forKey: columnID)
        } else {
            columnFilters[columnID] = trimmed
        }
    }

    /// Toggle sort. Same column flips direction; different column starts ascending.
    func toggleSort(_ columnID: String) {
        if sortColumnID == columnID {
            sortAscending.toggle()
        } else {
            sortAscending = true
            sortColumnID = columnID
        }
    }

    /// Select a display unit for a multi-unit column. Rebuilds the column's
    /// search haystack so filter matching stays consistent with what the
    /// user sees, persists the selection, and re-runs the refresh pipeline.
    ///
    /// No-op (and logs) when:
    ///  • the column doesn't exist in the current result set,
    ///  • the column doesn't have a multi-unit `ColumnFormatSet`, or
    ///  • `unitID` isn't one of the choices registered on that set.
    /// This keeps stale or spoofed unit ids from landing in the persistence
    /// store and from polluting the in-memory `selectedUnits` dictionary.
    func setUnit(columnID: String, unitID: String) {
        guard let availableUnits = CellFormatterRegistry.availableUnits(for: columnID) else {
            return
        }
        guard availableUnits.contains(where: { $0.unitID == unitID }) else {
            return
        }
        guard let col = columns.column(id: columnID) else { return }

        selectedUnits[columnID] = unitID
        unitStore.setSelectedUnit(unitID, forColumnID: columnID)
        rebuildSearchIndex(for: col)
        refresh(resettingPage: false)
    }

    /// The selected unit for a column, falling back to the formatter's
    /// default if the user hasn't chosen one.
    func selectedUnit(for columnID: String) -> String? {
        selectedUnits[columnID] ?? CellFormatterRegistry.defaultUnitID(for: columnID)
    }

    /// Recompute `searchIndex[col.index]` for every row using the currently
    /// selected unit. O(rows) in the single column — cheap for typical MAXREC
    /// response sizes.
    private func rebuildSearchIndex(for col: SearchResultColumn) {
        let unit = selectedUnits[col.id]
        results = results.map { row in
            guard row.rawValues.indices.contains(col.index),
                  row.searchIndex.indices.contains(col.index) else { return row }
            let rawCell = row.rawValues[col.index]
            let formatted = CellFormatterRegistry.format(id: col.id, raw: rawCell, unitID: unit)
            var updated = row.searchIndex
            if rawCell == formatted {
                updated[col.index] = rawCell.lowercased()
            } else {
                updated[col.index] = rawCell.lowercased() + "\u{1F} " + formatted.lowercased()
            }
            return SearchResult(id: row.id, rawValues: row.rawValues, searchIndex: updated)
        }
    }

    /// Toggle visibility of a column by id. Persists across sessions.
    func toggleColumnVisibility(_ columnID: String) {
        columns.toggleVisibility(id: columnID)
        columns.persistVisibility()
    }

    /// Reset column visibility to the default-visible policy and clear any
    /// stored overrides so the default policy applies on next session too.
    func resetColumnVisibility() {
        columns.resetVisibilityToDefault()
        SearchResultColumns.clearPersistedVisibility()
    }

    /// Show or hide every column in one pass. Persists across sessions.
    func setAllColumnsVisible(_ visible: Bool) {
        for col in columns.list {
            columns.setVisibility(id: col.id, visible: visible)
        }
        columns.persistVisibility()
    }

    // MARK: - Refresh pipeline

    /// Run the full filter → sort → paginate pipeline once. The only entry
    /// point that mutates `displayedRows`, `filteredCount`, `totalPages`,
    /// and that clamps `currentPage`. The currentPage assignment is wrapped
    /// in ``suppressPageDidSet`` so the standalone rebuild doesn't fire —
    /// the pipeline would then run twice.
    private func refresh(resettingPage: Bool) {
        if owedRefresh.holding {
            owedRefresh.reset = (owedRefresh.reset ?? false) || resettingPage
            return
        }
        suppressPageDidSet = true
        defer { suppressPageDidSet = false }

        let filtered = applyFilter(results)
        let sorted = applySort(filtered)

        filteredCount = sorted.count
        totalPages = computeTotalPages(rowCount: sorted.count)

        if resettingPage {
            currentPage = 0
        } else {
            currentPage = max(0, min(currentPage, totalPages - 1))
        }

        displayedRows = paginate(sorted)
    }

    /// Recompute just the paginated slice from the last filter+sort result.
    /// Used when only `currentPage` changed — skips the full pipeline.
    ///
    /// We intentionally keep this lean: it re-derives filter+sort because we
    /// don't cache the sorted array. For the row sizes this app sees
    /// (typically ≤ MAXREC 30k) this is fast enough in practice; if that
    /// becomes a bottleneck we can cache `sorted` under a dependency hash.
    private func rebuildDisplayedRows() {
        let filtered = applyFilter(results)
        let sorted = applySort(filtered)
        displayedRows = paginate(sorted)
    }

    /// A resolved filter predicate bound to a concrete column index.
    ///
    /// Numeric predicates compare the cell's raw value as a `Double` (finite
    /// only); substring predicates match against the precomputed haystack in
    /// `row.searchIndex[i]`.
    private struct ResolvedPredicate {
        let index: Int
        let expression: FilterExpression
    }

    private func applyFilter(_ rows: [SearchResult]) -> [SearchResult] {
        guard !columnFilters.isEmpty else { return rows }

        // Resolve each filter once before the hot loop.
        let predicates: [ResolvedPredicate] = columnFilters.compactMap { id, query in
            guard let col = columns.column(id: id) else { return nil }
            let numericEligible = Self.isNumericKind(col.kind)
            guard let expr = FilterExpression.parse(query, numericEligible: numericEligible) else {
                return nil
            }
            return ResolvedPredicate(index: col.index, expression: expr)
        }
        guard !predicates.isEmpty else { return rows }

        return rows.filter { row in
            for p in predicates {
                if !Self.matches(row: row, predicate: p) { return false }
            }
            return true
        }
    }

    /// Evaluate a resolved predicate against a row.
    private static func matches(row: SearchResult, predicate: ResolvedPredicate) -> Bool {
        switch predicate.expression {
        case .numeric(let op, let threshold):
            guard row.rawValues.indices.contains(predicate.index),
                  let value = finiteDouble(row.rawValues[predicate.index]) else {
                return false
            }
            return op.matches(value, against: threshold)
        case .substring(let needle):
            guard row.searchIndex.indices.contains(predicate.index) else { return false }
            return row.searchIndex[predicate.index].contains(needle)
        }
    }

    /// Whether operator-based numeric filtering is valid for the kind. Date
    /// columns use MJD under the hood (numeric) but as-typed user input
    /// should substring-match the *formatted* text, so they route through
    /// the substring path.
    private static func isNumericKind(_ kind: ColumnKind) -> Bool {
        switch kind {
        case .number, .integer: return true
        case .text, .mjdDate, .isoDate, .boolean: return false
        }
    }

    private func applySort(_ rows: [SearchResult]) -> [SearchResult] {
        guard let id = sortColumnID, let col = columns.column(id: id) else { return rows }

        let ascending = sortAscending
        let kind = col.kind
        let idx = col.index

        return rows.sorted { a, b in
            guard a.rawValues.indices.contains(idx), b.rawValues.indices.contains(idx) else {
                return a.id < b.id
            }
            let order = Self.compare(a.rawValues[idx], b.rawValues[idx], kind: kind)
            if order != .orderedSame {
                return ascending ? (order == .orderedAscending) : (order == .orderedDescending)
            }
            // Deterministic tiebreaker on stable id — keeps sort stable across toggles.
            return a.id < b.id
        }
    }

    /// Core comparator — pure, testable. Non-finite numbers (NaN/Inf) and
    /// missing parses sort *after* valid values.
    static func compare(_ a: String, _ b: String, kind: ColumnKind) -> ComparisonResult {
        switch kind {
        case .text:
            return a.localizedCaseInsensitiveCompare(b)

        case .integer:
            let pa = Int(a)
            let pb = Int(b)
            return compareOptionals(pa, pb, stringA: a, stringB: b)

        case .number, .mjdDate:
            // `finiteDouble` is the single canonical numeric guard used
            // across formatters and the comparator — non-finite sorts last.
            let pa = finiteDouble(a)
            let pb = finiteDouble(b)
            return compareOptionals(pa, pb, stringA: a, stringB: b)

        case .isoDate:
            let pa = Self.iso8601.date(from: a) ?? Self.iso8601Fractional.date(from: a)
            let pb = Self.iso8601.date(from: b) ?? Self.iso8601Fractional.date(from: b)
            return compareOptionals(pa.map(\.timeIntervalSince1970),
                                    pb.map(\.timeIntervalSince1970),
                                    stringA: a, stringB: b)

        case .boolean:
            let pa = BooleanValue.parse(a)
            let pb = BooleanValue.parse(b)
            return compareOptionals(pa.map { $0 ? 1 : 0 },
                                    pb.map { $0 ? 1 : 0 },
                                    stringA: a, stringB: b)
        }
    }

    private static func compareOptionals<T: Comparable>(
        _ a: T?,
        _ b: T?,
        stringA: String,
        stringB: String
    ) -> ComparisonResult {
        switch (a, b) {
        case let (x?, y?):
            if x == y { return .orderedSame }
            return x < y ? .orderedAscending : .orderedDescending
        case (nil, _?):
            return .orderedDescending  // nulls last
        case (_?, nil):
            return .orderedAscending
        case (nil, nil):
            return stringA.compare(stringB)
        }
    }

    private static let iso8601: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let iso8601Fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private func computeTotalPages(rowCount: Int) -> Int {
        guard rowCount > 0 else { return 1 }
        guard rowsPerPage > 0 else { return 1 }
        return max(1, (rowCount + rowsPerPage - 1) / rowsPerPage)
    }

    private func paginate(_ rows: [SearchResult]) -> [SearchResult] {
        // `rowsPerPage == 0` = "All" but capped for LazyVStack safety.
        if rowsPerPage <= 0 {
            return rows.count > Self.maxRowsForAll
                ? Array(rows.prefix(Self.maxRowsForAll))
                : rows
        }
        let start = currentPage * rowsPerPage
        guard start < rows.count else { return [] }
        let end = min(start + rowsPerPage, rows.count)
        return Array(rows[start..<end])
    }

    // MARK: - Export (server-side)

    /// Build a TAP URL that re-runs the original query server-side. Reflects
    /// the *raw* result, not client filters or column visibility.
    func exportURL(format: String) -> URL? {
        guard !adqlQuery.isEmpty else { return nil }
        return Self.tapExportURL(format: format, adql: adqlQuery, maxRecords: TAPConfig.maxRecords)
    }

    nonisolated static func tapExportURL(format: String, adql: String, maxRecords: Int) -> URL? {
        var components = URLComponents(string: TAPConfig.syncURL)
        components?.setQueryItemsEncodingPlus([
            URLQueryItem(name: "LANG", value: "ADQL"),
            URLQueryItem(name: "FORMAT", value: format),
            URLQueryItem(name: "QUERY", value: adql),
            URLQueryItem(name: "MAXREC", value: String(maxRecords)),
        ])
        return components?.url
    }

    // MARK: - Export (client-side)

    /// Rows currently matching the filter + sort, ignoring pagination.
    /// Used by the client-side exporter so export is consistent whether the
    /// user is on page 1 or page 17.
    var fullFilteredSortedResults: [SearchResult] {
        applySort(applyFilter(results))
    }
}

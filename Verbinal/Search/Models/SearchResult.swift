// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os

/// A single observation row from a TAP search query result.
///
/// Values are stored positionally (matching the column order at load time)
/// and accessed by cleaned column id through ``SearchResultColumns``. This
/// avoids per-row dictionary overhead for large result sets.
///
/// The row also carries pre-computed lowercased haystacks (raw + formatted)
/// per column, so filtering matches whatever the user *sees* as well as the
/// underlying raw value — resolving the long-standing filter/display
/// mismatch (users saw `2024-03-15` but had to type the MJD `60384.x`).
struct SearchResult: Identifiable {
    /// Stable identifier — the plane's publisherID, else `obsid`, else the
    /// row's place; unique in its result set (``SearchResultsModel/rowID(_:columns:rowIndex:)``).
    let id: String

    /// Raw CSV values, positional. Index matches ``SearchResultColumns/list``.
    let rawValues: [String]

    /// Lowercased `rawValue + " " + formattedValue` per column. Searched by filters.
    let searchIndex: [String]
}

// MARK: - Column metadata

/// Inferred content kind for a column — drives sort comparator selection.
///
/// Inference is done once at load time by sampling a handful of non-empty
/// cells; columns whose cells don't parse as a consistent kind fall to
/// ``ColumnKind/text``. Sort order depends on this classification, not on
/// per-cell parsing, so fields like `targetName` containing `"NGC1e3"` are
/// sorted lexicographically rather than numerically.
enum ColumnKind: Sendable, Equatable {
    case text
    case integer
    case number     // double-convertible
    case mjdDate    // MJD float
    case isoDate    // ISO-8601 timestamp
    case boolean
}

/// Column metadata for search-results display.
struct SearchResultColumn: Identifiable, Equatable {
    /// Cleaned key (unique within a ``SearchResultColumns`` collection).
    let id: String
    /// Display name from the CSV header.
    let label: String
    /// Zero-based index into ``SearchResult/rawValues``.
    let index: Int
    /// Inferred content kind — drives sort comparator selection.
    var kind: ColumnKind
    /// Whether the column is shown in the table.
    var visible: Bool
    /// Ideal render width in points. Id-specific overrides win; otherwise a
    /// sensible default is chosen per ``ColumnKind`` (coordinates are narrower
    /// than free-text; booleans narrower still). Views should treat this as
    /// an *ideal* hint and allow the column to grow if layout permits.
    let idealWidth: CGFloat

    static let defaultVisibleKeys: Set<String> = [
        "collection", "targetname", "ra(j20000)", "dec(j20000)",
        "startdate", "instrument", "filter", "callev",
        "obstype", "proposalid", "piname", "obsid",
    ]
}

/// Ordered collection of columns with O(1) id→index lookup.
///
/// Responsible for:
///  • building a unique-id list from CSV headers (disambiguating collisions);
///  • inferring ``ColumnKind`` per column by sampling rows;
///  • providing safe, logged value access by id;
///  • toggling per-column visibility.
struct SearchResultColumns {
    private(set) var list: [SearchResultColumn]
    private var indexByID: [String: Int]
    /// The column whose value identifies each row, and what it identifies:
    /// a product's publisher ID first, else an observation's URI, whatever
    /// the query called it (plan 54 C1).
    private(set) var identifier: (id: String, identifies: ResultIdentifier)?

    init() {
        self.list = []
        self.indexByID = [:]
    }

    /// Build columns from CSV headers, disambiguating duplicate cleaned keys
    /// by suffixing `_2`, `_3`, …, and inferring kinds from sample rows.
    init(headers: [String], sampleRows: [[String]]) {
        var list: [SearchResultColumn] = []
        var indexByID: [String: Int] = [:]

        for (i, header) in headers.enumerated() {
            let base = CSVParser.cleanHeader(header)
            // A suffixed id can itself be a header ("foo_2"): count until one is free.
            var id = base
            var n = 1
            while indexByID[id] != nil {
                n += 1
                id = "\(base)_\(n)"
            }
            if id != base {
                Self.logger.warning("Duplicate header id after cleanHeader: \(base, privacy: .public) → disambiguated as \(id, privacy: .public)")
            }

            let label = header
                .replacingOccurrences(of: "\"", with: "")
                .trimmingCharacters(in: .whitespaces)

            let kind = Self.inferKind(id: id, columnIndex: i, sampleRows: sampleRows)
            let idealWidth = Self.idealWidth(forID: id, kind: kind)

            list.append(SearchResultColumn(
                id: id,
                label: label,
                index: i,
                kind: kind,
                visible: SearchResultColumn.defaultVisibleKeys.contains(id),
                idealWidth: idealWidth
            ))
            indexByID[id] = i
        }

        // A query of its own (the ADQL tab) has none of the standard search's columns: the ones it
        // asked for are shown. Hidden by the standard search's choice, its table was blank (live, 2026-11-14).
        if !list.contains(where: \.visible) {
            for i in list.indices { list[i].visible = true }
        }
        self.list = list
        self.indexByID = indexByID
        let identifiers = zip(list, headers).compactMap { column, header in
            ResultIdentifier.of(header: header).map { (id: column.id, identifies: $0) }
        }
        self.identifier = identifiers.first { $0.identifies == .product } ?? identifiers.first
    }

    /// The row's publisher ID — what DataLink, previews and downloads take —
    /// or "" when the results have none.
    func publisherID(in row: SearchResult) -> String {
        guard let identifier, identifier.identifies == .product else { return "" }
        return value(in: row, forID: identifier.id)
    }

    /// What CAOM-2 metadata takes for the row: its publisher ID, else its
    /// observation's URI; "" when the results have neither.
    func metadataID(in row: SearchResult) -> String {
        identifier.map { value(in: row, forID: $0.id) } ?? ""
    }

    /// Column count.
    var count: Int { list.count }

    /// All columns flagged visible, in original order.
    var visible: [SearchResultColumn] { list.filter(\.visible) }

    /// Column by id, or nil. The position columns' ids keep their old
    /// spelling, `ra(j20000)`; the corrected one finds them too (plan 36 1.6).
    func column(id: String) -> SearchResultColumn? {
        guard let i = indexByID[id] ?? indexByID[Self.aliases[id] ?? ""], list.indices.contains(i) else { return nil }
        return list[i]
    }

    static let aliases = ["ra(j2000)": "ra(j20000)", "dec(j2000)": "dec(j20000)"]

    /// Raw value for a cell — nil if the column id is unknown or the row is short.
    func rawValue(in row: SearchResult, forID id: String) -> String? {
        guard let i = indexByID[id], row.rawValues.indices.contains(i) else { return nil }
        return row.rawValues[i]
    }

    /// Raw value convenience that returns "" rather than nil. Views should
    /// prefer this to avoid branching on optional for missing columns.
    func value(in row: SearchResult, forID id: String) -> String {
        rawValue(in: row, forID: id) ?? ""
    }

    /// Toggle a column's visibility in place.
    mutating func toggleVisibility(id: String) {
        guard let i = indexByID[id], list.indices.contains(i) else { return }
        list[i].visible.toggle()
    }

    /// Set a column's visibility explicitly.
    mutating func setVisibility(id: String, visible: Bool) {
        guard let i = indexByID[id], list.indices.contains(i) else { return }
        list[i].visible = visible
    }

    /// Reset all columns to the default visibility policy: the standard
    /// search's columns, or all of a query of its own.
    mutating func resetVisibilityToDefault() {
        let standard = list.contains { SearchResultColumn.defaultVisibleKeys.contains($0.id) }
        for i in list.indices {
            list[i].visible = !standard || SearchResultColumn.defaultVisibleKeys.contains(list[i].id)
        }
    }

    /// Apply saved visibility overrides from `store`. Columns without a stored
    /// override are left at their default-computed visibility, so newly-added
    /// columns respect the default policy.
    mutating func applyPersistedVisibility(store: any ColumnVisibilityStore) {
        for i in list.indices {
            if let visible = store.visibility(forID: list[i].id) { list[i].visible = visible }
        }
    }

    /// Persist the current visibility state for each known column id.
    func persistVisibility(store: any ColumnVisibilityStore) {
        for col in list {
            store.setVisible(col.visible, forID: col.id)
        }
    }

    /// Clear all saved visibility overrides — restores default-visible policy
    /// on next load.
    static func clearPersistedVisibility(store: any ColumnVisibilityStore) {
        store.clearAll()
    }

    // MARK: - Kind inference

    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "SearchResultColumns")

    /// Known-kind overrides — take precedence over sample-based inference.
    ///
    /// **Extension point**: new schema-specific columns should be registered
    /// here rather than relying on inference. Inference is a best-effort
    /// fallback for unknown/user-defined columns. We deliberately don't
    /// abstract this into a strategy-pattern protocol — the switch / map
    /// grows one line per column and keeps all schema knowledge in one
    /// legible place.
    private static let kindOverrides: [String: ColumnKind] = [
        "startdate": .mjdDate,
        "enddate": .mjdDate,
        "datarelease": .isoDate,
        "provlastexecuted": .isoDate,
        "provelastexecuted": .isoDate,
        // isDownloadable(Plane.publisherID): the publisher ID when the plane can be downloaded.
        "download": .text,
        // HST's are numbers, Gemini's GN-2011A-Q-1, CFHT's 23AC01 (QA L1).
        "proposalid": .text,
        "movingtarget": .boolean,
        "ra(j20000)": .number,
        "dec(j20000)": .number,
        "inttime": .number,
        "callev": .integer,
        "minwavelength": .number,
        "maxwavelength": .number,
        "restframeenergy": .number,
        "rest-frameenergy": .number,
        "pixelscale": .number,
        "fieldofview": .number,
    ]

    private static let sampleLimit = 25

    /// Predicates used to decide whether a sample "looks like" a given kind.
    /// Evaluated in ``inferencePriority`` — first kind where *every* non-empty
    /// sample matches wins. Adding a kind is one entry here + one in the
    /// priority list + the new `ColumnKind` case.
    ///
    /// Integer ⊂ Number and Boolean ⊂ Integer (for "0"/"1"), so priority
    /// decides which win when samples are ambiguous — narrower / semantically
    /// richer kinds come first.
    // `[ColumnKind: (String) -> Bool]` would carry non-`@Sendable`
    // function values, which strict-concurrency mode flags on a
    // static. The underlying predicates are pure (capture nothing),
    // so wrapping in explicit `@Sendable` closures is correct and
    // free.
    private static let kindPredicates: [ColumnKind: @Sendable (String) -> Bool] = [
        .isoDate: { looksLikeISO8601($0) },
        .boolean: { BooleanValue.looksBoolean($0) },
        .integer: { Int($0) != nil },
        .number: { Double($0) != nil },   // NaN/Inf pass here — comparator rejects at sort time
    ]

    /// Inference order — most-specific kinds first so `[1,1,1]` becomes
    /// `.boolean` (narrowest) rather than `.integer`.
    private static let inferencePriority: [ColumnKind] = [.isoDate, .boolean, .integer, .number]

    /// Infer column kind by sampling up to `sampleLimit` non-empty cells.
    /// Mixed-kind columns fall through to `.text`.
    private static func inferKind(id: String, columnIndex: Int, sampleRows: [[String]]) -> ColumnKind {
        if let forced = kindOverrides[id] { return forced }

        var samples: [String] = []
        // Past the empty cells: rows come grouped, so a column can start with many.
        for row in sampleRows where row.indices.contains(columnIndex) {
            let raw = row[columnIndex].trimmingCharacters(in: .whitespaces)
            guard !raw.isEmpty else { continue }
            samples.append(raw)
            if samples.count == sampleLimit { break }
        }
        guard !samples.isEmpty else { return .text }

        for kind in inferencePriority {
            guard let predicate = kindPredicates[kind] else { continue }
            if samples.allSatisfy(predicate) { return kind }
        }
        return .text
    }

    /// Minimal ISO-8601 "looks like a date" check: YYYY-MM-DD, alone or with
    /// a time after `T` or a space. Strict parsing happens later, only if the
    /// column actually sorts; this is just classification.
    private static func looksLikeISO8601(_ s: String) -> Bool {
        let bytes = Array(s.utf8.prefix(11))
        guard bytes.count >= 10, bytes[4] == UInt8(ascii: "-"), bytes[7] == UInt8(ascii: "-") else { return false }
        func number(_ range: Range<Int>) -> Int? {
            range.reduce(Optional(0)) { sum, i in
                guard let sum, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(bytes[i]) else { return nil }
                return sum * 10 + Int(bytes[i] - UInt8(ascii: "0"))
            }
        }
        guard number(0..<4) != nil,
              let month = number(5..<7), (1...12).contains(month),
              let day = number(8..<10), (1...31).contains(day) else { return false }
        return bytes.count == 10 || "Tt ".utf8.contains(bytes[10])
    }

    // MARK: - Ideal width

    /// Id-specific ideal render widths (points). These were tuned against the
    /// CAOM2 schema's typical cell contents; new overrides register here.
    private static let idealWidthByID: [String: CGFloat] = [
        "collection": 80,
        "targetname": 110,
        "ra(j20000)": 90,
        "dec(j20000)": 90,
        "startdate": 90,
        "enddate": 90,
        "instrument": 90,
        "filter": 60,
        "callev": 60,
        "obstype": 70,
        "datatype": 70,
        "proposalid": 100,
        "piname": 100,
        "obsid": 120,
        "inttime": 60,
        "band": 60,
    ]

    /// Per-``ColumnKind`` fallback widths when no id-specific override exists.
    /// Kind-defaults are deliberately generous — readability over density.
    private static let idealWidthByKind: [ColumnKind: CGFloat] = [
        .boolean: 50,
        .integer: 70,
        .number: 80,
        .mjdDate: 90,
        .isoDate: 140,
        .text: 110,
    ]

    /// Resolve the ideal width for a column: id override → kind default → 100.
    static func idealWidth(forID id: String, kind: ColumnKind) -> CGFloat {
        if let w = idealWidthByID[id] { return w }
        if let w = idealWidthByKind[kind] { return w }
        return 100
    }
}

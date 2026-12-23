// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - describe_tap_schema

/// The archive's own TAP_SCHEMA — so an agent writes ADQL from the real
/// columns instead of guessing them.
struct DescribeTapSchemaTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        var table: String?
        var search: String?
    }

    struct ColumnView: Encodable, Sendable {
        let name: String
        let datatype: String
        let description: String?
        let unit: String?
        let ucd: String?

        init(_ c: TapSchema.Column) {
            name = c.name
            datatype = c.datatype
            description = c.description.isEmpty ? nil : c.description
            unit = c.unit.isEmpty ? nil : c.unit
            ucd = c.ucd.isEmpty ? nil : c.ucd
        }
    }

    /// `columns` is nil in the listing and filled for one table or a search.
    struct TableView: Encodable, Sendable {
        let name: String
        let description: String?
        let columnCount: Int
        let columns: [ColumnView]?
        /// The column that identifies a row (plan 54 D4), and what it
        /// identifies: `product` or `observation`.
        let identifierColumn: String?
        let identifies: String?

        init(_ table: TapSchema.Table, in schema: TapSchema, columns: [ColumnView]?) {
            name = table.name
            description = table.description.isEmpty ? nil : table.description
            columnCount = table.columns.count
            self.columns = columns
            let identifier = ResultIdentifier.column(of: table.name, schema: schema)
            identifierColumn = identifier?.name
            identifies = identifier?.identifies.rawValue
        }
    }

    struct KeyView: Encodable, Sendable {
        let fromTable: String
        let fromColumn: String
        let targetTable: String
        let targetColumn: String
        let description: String?

        init(_ k: TapSchema.Key) {
            fromTable = k.fromTable
            fromColumn = k.fromColumn
            targetTable = k.targetTable
            targetColumn = k.targetColumn
            description = k.description.isEmpty ? nil : k.description
        }
    }

    struct Output: Encodable, Sendable {
        let tables: [TableView]
        let keys: [KeyView]
        let totalTables: Int
        let truncated: Bool
    }

    static let maxMatches = 60


    let definition = AIToolDefinition.withStaticSchema(
        name: "describe_tap_schema",
        description: "Read the CADC TAP service's own schema: its tables, what each column means (units, IVOA UCDs) and the joins the service declares. Call this BEFORE writing ADQL instead of guessing column names — the usual mistakes are ObsCore spellings on a CAOM2 table and a column that lives on the other side of a join. ADQL notes: `SELECT TOP n`, not LIMIT; geometry predicates compare to 1 (`CONTAINS(...) = 1`). No arguments lists the tables and joins; `table` gives one table's columns; `search` finds columns by name, description or UCD across every table. Each table names its `identifierColumn`: a product's publisher ID (caom2.Plane.publisherID, ivoa.ObsCore.obs_publisher_did), which DataLink, previews, metadata and downloads take, or an observation's URI (caom2.Observation.observationURI), which metadata takes. A query of products always returns it: Verbinal adds it when the query does not select it.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "table": { "type": "string", "description": "One table's full column list, e.g. caom2.Plane." },
            "search": { "type": "string", "description": "Columns whose name, description or UCD contains this." }
          },
          "additionalProperties": false
        }
        """#
    )

    let schema: @Sendable () async throws -> TapSchema

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        let schema = try await schema()
        guard !schema.isEmpty else { throw ToolFailureReason.backendError("the service returned no TAP_SCHEMA tables") }

        let name = args.table?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let needle = args.search?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !name.isEmpty, !needle.isEmpty {
            throw ToolFailureReason.invalidArgument("Pass table or search, not both")
        }

        if !name.isEmpty {
            guard let table = schema.table(name) else {
                throw ToolFailureReason.unknownTarget(
                    "no table '\(name)'. Tables: \(schema.tables.prefix(25).map(\.name).joined(separator: ", "))")
            }
            return Output(
                tables: [TableView(table, in: schema, columns: table.columns.map(ColumnView.init))],
                keys: schema.keys(touching: table.name).map(KeyView.init),
                totalTables: schema.tables.count, truncated: false)
        }

        if !needle.isEmpty {
            // `maxMatches` columns in all, not for each table.
            var remaining = Self.maxMatches
            var dropped = false
            let tables: [TableView] = schema.tables.compactMap { table in
                let hits = table.columns.filter {
                    $0.name.localizedCaseInsensitiveContains(needle) || $0.description.localizedCaseInsensitiveContains(needle)
                        || $0.ucd.localizedCaseInsensitiveContains(needle)
                }
                let shown = hits.prefix(remaining)
                remaining -= shown.count
                dropped = dropped || shown.count < hits.count
                guard !shown.isEmpty else { return nil }
                return TableView(table, in: schema, columns: shown.map(ColumnView.init))
            }
            return Output(tables: tables, keys: [], totalTables: schema.tables.count, truncated: dropped)
        }

        // The listing: tables and joins; ~400 columns left out on purpose.
        return Output(
            tables: schema.tables.map { TableView($0, in: schema, columns: nil) },
            keys: schema.keys.map(KeyView.init), totalTables: schema.tables.count, truncated: false)
    }
}

// MARK: - validate_adql_query

/// Check a query against the schema without spending a round trip on one
/// that cannot work — the same check the ADQL editor runs as you type.
struct ValidateADQLQueryTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        /// Without it, the ADQL editor's text: a query generated from the form
        /// ran to 2885 characters, too long to send back (QA 76 S8).
        let adql: String?
    }

    struct ProblemView: Encodable, Sendable {
        /// The offending text, quoted back.
        let text: String
        let message: String
        let fix: String?
        let start: Int
        let end: Int
    }

    struct Output: Encodable, Sendable {
        let valid: Bool
        let schemaLoaded: Bool
        let problems: [ProblemView]
        /// Its publisher ID as it would run: there, added, or why not (plan 54 D2).
        let identifier: IdentifierReport
        /// A `TOP n` above what a search returns, and what each returns (plan 74 S-B6:
        /// TOP 10000000 was valid, and the cap unsaid).
        let rows: String?
        /// True when the ADQL editor's text was checked.
        let editor: Bool?
        /// Why the schema was not read, when `schemaLoaded` is false for that.
        let schemaError: String?
    }

    /// What a search returns of `top` rows, when it is fewer.
    static func rowCap(top: Int?, search: Int = TAPConfig.maxRecords) -> String? {
        guard let top, top > SearchObservationsTool.maxRec else { return nil }
        return top > search
            ? "TOP \(top) is more than a search returns: Search keeps at most \(search) rows, search_observations at most \(SearchObservationsTool.maxRec) (maxRec)"
            : "TOP \(top): search_observations returns at most \(SearchObservationsTool.maxRec) rows (maxRec); Search keeps all \(top)"
    }


    let definition = AIToolDefinition.withStaticSchema(
        name: "validate_adql_query",
        description: "Check an ADQL query against the archive's own schema WITHOUT running it — the check the ADQL editor runs as the user types: LIMIT (ADQL writes SELECT TOP n), unknown tables, columns a table does not have, the qualifier CADC rejects as ambiguous (`Plane.obsID` when both joined tables have obsID), a second statement after `;` (a query is one SELECT), and a CIRCLE radius CADC refuses (above 0 and at most 90 degrees). `rows` says when a `TOP n` is more than a search returns. Each problem quotes the text and, when there is one obvious answer, what to write. `valid: true` means nothing could be shown wrong — not a promise the query is right; subqueries and functions are left alone rather than guessed at. `identifier` says what a run would do about its publisher ID: there already, `added` (the select item), or a `note` on why its rows have none, with the `join` that gives them one. Without `adql`, the ADQL editor's text is checked, as the editor checks it (`editor: true`): a query generated from the form need not be sent back.",
        schema: #"""
        {
          "type": "object",
          "properties": { "adql": { "type": "string", "minLength": 1, "description": "The query. Leave it out to check the ADQL editor's text." } },
          "additionalProperties": false
        }
        """#
    )

    let schema: @Sendable () async throws -> TapSchema
    /// The ADQL editor's text.
    var editorText: @Sendable () async -> String = { "" }

    func handle(_ args: Args, context: AIToolContext) async throws -> Output {
        let adql = if let given = args.adql { given } else { await editorText() }
        guard !adql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolFailureReason.invalidArgument(args.adql == nil
                ? "the ADQL editor is empty: give adql, or fill the editor with set_adql_editor"
                : "adql is empty: give the query, or leave adql out to check the ADQL editor's text")
        }
        let loaded: TapSchema?
        var schemaError: String?
        do {
            loaded = try await self.schema()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            loaded = nil
            schemaError = errorWords(error)
        }
        let schema = loaded
        let problems = ADQLValidator.problems(in: adql, schema: schema)
        return Output(
            valid: problems.isEmpty,
            schemaLoaded: !(schema?.isEmpty ?? true),
            problems: problems.map {
                ProblemView(text: $0.text(in: adql), message: $0.message, fix: $0.fix,
                            start: $0.range.lowerBound, end: $0.range.upperBound)
            },
            identifier: IdentifierReport(ADQLIdentifier.ensure(adql, schema: schema)),
            rows: Self.rowCap(top: ADQLValidator.top(adql)),
            editor: args.adql == nil ? true : nil,
            schemaError: schemaError)
    }
}

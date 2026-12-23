// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What a TAP service says about itself in `TAP_SCHEMA`: its tables, what
/// each column means, and the joins it declares.
struct TapSchema: Sendable, Equatable {

    struct Column: Sendable, Equatable {
        let name: String
        let datatype: String
        let description: String
        let unit: String
        /// IVOA UCD — what the number means, whatever the column is called.
        let ucd: String
        /// The data model's name for it (`caom2:Plane.publisherID`): which
        /// column identifies a row, whatever the table calls it (plan 54 A1).
        var utype: String = ""
    }

    struct Table: Sendable, Equatable {
        let name: String
        let description: String
        var columns: [Column]

        func column(_ name: String) -> Column? {
            columns.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        }
    }

    /// A join the service itself declares.
    struct Key: Sendable, Equatable {
        let fromTable: String
        let targetTable: String
        let fromColumn: String
        let targetColumn: String
        let description: String
    }

    var tables: [Table] = []
    var keys: [Key] = []

    var isEmpty: Bool { tables.isEmpty }

    /// ADQL identifiers are case-insensitive unless quoted.
    func table(_ name: String) -> Table? {
        tables.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    func keys(touching table: String) -> [Key] {
        keys.filter {
            $0.fromTable.caseInsensitiveCompare(table) == .orderedSame
                || $0.targetTable.caseInsensitiveCompare(table) == .orderedSame
        }
    }

    /// One result set of a TAP query: header names and rows of strings.
    typealias Rows = (headers: [String], rows: [[String]])

    /// Assembles the three `TAP_SCHEMA` queries into one schema. Fields are
    /// read by name (exact, then any case), so a service that orders or
    /// cases them differently — or omits one, such as `ucd` — costs that
    /// field, not the schema.
    static func build(tables: Rows, columns: Rows, keys: Rows) -> TapSchema {
        var schema = TapSchema()
        // By lowercased name: ADQL identifiers are case-insensitive.
        var indexByName: [String: Int] = [:]
        let tableField = reader(tables.headers)
        for row in tables.rows {
            let name = tableField(row, "table_name")
            if indexByName[name.lowercased()] == nil { indexByName[name.lowercased()] = schema.tables.count }
            schema.tables.append(Table(name: name, description: tableField(row, "description"), columns: []))
        }
        let columnField = reader(columns.headers)
        for row in columns.rows {
            let owner = columnField(row, "table_name")
            let column = Column(name: columnField(row, "column_name"), datatype: columnField(row, "datatype"),
                                description: columnField(row, "description"), unit: columnField(row, "unit"),
                                ucd: columnField(row, "ucd"), utype: columnField(row, "utype"))
            if let index = indexByName[owner.lowercased()] {
                schema.tables[index].columns.append(column)
            } else {
                // A column whose table was not listed still belongs somewhere.
                indexByName[owner.lowercased()] = schema.tables.count
                schema.tables.append(Table(name: owner, description: "", columns: [column]))
            }
        }
        let keyField = reader(keys.headers)
        for row in keys.rows {
            schema.keys.append(Key(fromTable: keyField(row, "from_table"), targetTable: keyField(row, "target_table"),
                                   fromColumn: keyField(row, "from_column"), targetColumn: keyField(row, "target_column"),
                                   description: keyField(row, "description")))
        }
        return schema
    }

    private static func reader(_ headers: [String]) -> ([String], String) -> String {
        let trimmed = headers.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) }
        let exact = Dictionary(trimmed.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let anyCase = Dictionary(trimmed.enumerated().map { ($1.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        return { row, name in
            guard let index = exact[name] ?? anyCase[name.lowercased()], row.indices.contains(index) else { return "" }
            return row[index]
        }
    }
}

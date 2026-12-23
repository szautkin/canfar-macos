// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Build WHERE clauses for observation text constraint fields.
///
/// Wild fields (PI, proposal ID/title/keywords): `lower(col) LIKE '%value%'`
/// Exact fields (observation ID): `lower(col) = 'value'` (with `*` → `%` for wildcards)
enum ObservationBuilder {

    static func buildWhere(values: [String: String]) -> [String] {
        var clauses: [String] = []

        // In the fields' order, not the dictionary's: one form, one query.
        for field in ADQL.observationTextFields {
            let trimmed = values[field.utype]?.trimmingCharacters(in: .whitespaces) ?? ""
            guard !trimmed.isEmpty else { continue }

            // A `%` or `_` typed stays LIKE's wildcard: ADQL's LIKE has no ESCAPE
            // clause, and what it lets through only widens the search.
            let column = field.column
            let escaped = escapeSql(trimmed.lowercased())

            if field.matchesPart {
                clauses.append("lower(\(column)) LIKE '%\(escaped)%'")
            } else if trimmed.contains("*") {
                let pattern = escaped.replacingOccurrences(of: "*", with: "%")
                clauses.append("lower(\(column)) LIKE '\(pattern)'")
            } else {
                clauses.append("lower(\(column)) = '\(escaped)'")
            }
        }

        return clauses
    }
}

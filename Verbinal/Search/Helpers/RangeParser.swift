// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

private let rangeSeparator = ".."

/// Comparison prefixes, two characters before one.
private let comparisons: [(prefix: String, make: @Sendable (String) -> ParsedRangeRaw)] = [
    ("<=", { .lessThanEquals($0) }),
    (">=", { .greaterThanEquals($0) }),
    ("<", { .lessThan($0) }),
    (">", { .greaterThan($0) }),
]

/// Parse a range/comparison from user input, keeping raw string sides so
/// each builder converts them (numbers, dates like "2018-09-22 21:45", …).
/// Returns nil if input is empty, or an operator or `..` lacks a side ("<",
/// "20..", "1..2..3"): no side is ever empty.
///
/// Examples:
///   "25"       → `.equals("25")`
///   "< 25"     → `.lessThan("25")`
///   ">= 25"    → `.greaterThanEquals("25")`
///   "20..30"   → `.range("20", "30")`
func parseRangeRaw(_ input: String) -> ParsedRangeRaw? {
    let trimmed = input.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return nil }

    // Range: "20..30" or "2018-09-22..2018-09-23"
    if trimmed.contains(rangeSeparator) {
        let sides = trimmed.components(separatedBy: rangeSeparator).map { $0.trimmingCharacters(in: .whitespaces) }
        guard sides.count == 2, !sides[0].isEmpty, !sides[1].isEmpty else { return nil }
        return .range(sides[0], sides[1])
    }

    for (prefix, make) in comparisons where trimmed.hasPrefix(prefix) {
        let value = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : make(value)
    }

    // Plain value → EQUALS
    return .equals(trimmed)
}

/// The clause of a numeric constraint on `column`; nil when a side does not
/// read as a finite number. A range is put in order, and a unit written on
/// one of its sides is the other's too.
func numericRangeClause(
    _ raw: ParsedRangeRaw, column: String,
    suffix: (String) -> String? = { _ in nil },
    value: (_ text: String, _ inheritedSuffix: String?) throws -> Double
) -> String? {
    func read(_ text: String, _ inherited: String? = nil) -> Double? {
        guard let number = try? value(text, inherited), number.isFinite else { return nil }
        return number
    }
    switch raw {
    case .range(let lower, let upper):
        let inherited = suffix(lower) ?? suffix(upper)
        guard let a = read(lower, inherited), let b = read(upper, inherited) else { return nil }
        return "\(column) >= \(min(a, b)) AND \(column) <= \(max(a, b))"
    case .lessThan(let bound): return read(bound).map { "\(column) < \($0)" }
    case .lessThanEquals(let bound): return read(bound).map { "\(column) <= \($0)" }
    case .greaterThan(let bound): return read(bound).map { "\(column) > \($0)" }
    case .greaterThanEquals(let bound): return read(bound).map { "\(column) >= \($0)" }
    case .equals(let text): return read(text).map { "\(column) = \($0)" }
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

private let rangeSeparator = ".."

/// Comparison prefixes, two characters before one.
private let comparisons: [(prefix: String, operand: Operand)] = [
    ("<=", .lessThanEquals),
    (">=", .greaterThanEquals),
    ("<", .lessThan),
    (">", .greaterThan),
]

/// Parse a range/comparison from user input, keeping raw string sides so
/// each builder converts them (numbers, dates like "2018-09-22 21:45", …).
/// Returns nil if input is empty, or an operator or `..` lacks a side ("<",
/// "20..", "1..2..3"): no side is ever empty.
///
/// Examples:
///   "25"       → valueRaw "25", `.equals`
///   "< 25"     → upperRaw "25", `.lessThan`
///   ">= 25"    → lowerRaw "25", `.greaterThanEquals`
///   "20..30"   → lowerRaw "20", upperRaw "30", `.range`
func parseRangeRaw(_ input: String) -> ParsedRangeRaw? {
    let trimmed = input.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return nil }

    // Range: "20..30" or "2018-09-22..2018-09-23"
    if trimmed.contains(rangeSeparator) {
        let sides = trimmed.components(separatedBy: rangeSeparator).map { $0.trimmingCharacters(in: .whitespaces) }
        guard sides.count == 2, !sides[0].isEmpty, !sides[1].isEmpty else { return nil }
        return ParsedRangeRaw(lowerRaw: sides[0], upperRaw: sides[1], operand: .range)
    }

    for (prefix, operand) in comparisons where trimmed.hasPrefix(prefix) {
        let value = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return nil }
        if operand == .greaterThan || operand == .greaterThanEquals {
            return ParsedRangeRaw(lowerRaw: value, operand: operand)
        }
        return ParsedRangeRaw(upperRaw: value, operand: operand)
    }

    // Plain value → EQUALS
    return ParsedRangeRaw(valueRaw: trimmed, operand: .equals)
}

/// The clause of a numeric constraint on `column`; nil when a side does not
/// read as a finite number. A range is put in order, and a unit written on
/// one of its sides is the other's too.
func numericRangeClause(
    _ raw: ParsedRangeRaw, column: String,
    suffix: (String) -> String? = { _ in nil },
    value: (_ text: String, _ inheritedSuffix: String?) throws -> Double
) -> String? {
    func read(_ text: String?, _ inherited: String? = nil) -> Double? {
        guard let text, let number = try? value(text, inherited), number.isFinite else { return nil }
        return number
    }
    switch raw.operand {
    case .range:
        guard let lower = raw.lowerRaw, let upper = raw.upperRaw else { return nil }
        let inherited = suffix(lower) ?? suffix(upper)
        guard let a = read(lower, inherited), let b = read(upper, inherited) else { return nil }
        return "\(column) >= \(min(a, b)) AND \(column) <= \(max(a, b))"
    case .lessThan: return read(raw.upperRaw).map { "\(column) < \($0)" }
    case .lessThanEquals: return read(raw.upperRaw).map { "\(column) <= \($0)" }
    case .greaterThan: return read(raw.lowerRaw).map { "\(column) > \($0)" }
    case .greaterThanEquals: return read(raw.lowerRaw).map { "\(column) >= \($0)" }
    case .equals: return read(raw.valueRaw).map { "\(column) = \($0)" }
    }
}

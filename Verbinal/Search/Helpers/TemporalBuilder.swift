// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Build ADQL WHERE clauses for temporal constraints.
///
/// Date clause:  `INTERSECTS( INTERVAL( <mjdLower>, <mjdUpper> ), Plane.time_bounds_samples ) = 1`
/// Time clause:  `Plane.time_exposure >= <lower> AND Plane.time_exposure <= <upper>`
enum TemporalBuilder {

    /// Build all temporal WHERE clauses from form params.
    static func buildWhere(
        date: String,
        preset: DatePresetValue,
        exposure: String,
        timeSpan: String
    ) -> [String] {
        var clauses: [String] = []

        if let dateClause = buildDateClause(dateValue: date, preset: preset) {
            clauses.append(dateClause)
        }

        if let exposureClause = buildTimeClause(value: exposure, utype: .exposure) {
            clauses.append(exposureClause)
        }

        if let widthClause = buildTimeClause(value: timeSpan, utype: .boundsWidth) {
            clauses.append(widthClause)
        }

        return clauses
    }

    // MARK: - What is typed

    /// Why a typed observation date is not searched as written, in the
    /// person's words and in English. Such a date was dropped from the query
    /// unsaid, or rolled over (2023-02-29 searched 1–2 March), and a range
    /// written backwards went to CADC backwards (QA 79, 79-S-2, 79-S-3).
    struct DateProblem: Equatable {
        let said: String
        let english: String
    }

    static func dateProblem(_ text: String) -> DateProblem? {
        let input = text.trimmingCharacters(in: .whitespaces)
        guard !input.isEmpty else { return nil }
        let notADate = DateProblem(
            said: String(localized: "“\(input)” is not a date: write a day as 2020-01-01, a range as 2020..2021, or a bound as > 2019"),
            english: "“\(input)” is not a date: write a day as 2020-01-01, a range as 2020..2021, or a bound as > 2019")
        guard let raw = parseRangeRaw(input) else { return notADate }
        let parts = switch raw {
        case .equals(let part), .lessThan(let part), .lessThanEquals(let part),
             .greaterThan(let part), .greaterThanEquals(let part): [part]
        case .range(let low, let high): [low, high]
        }
        do {
            for part in parts { _ = try parseSingleDate(part) }
        } catch let missing as NoSuchDate {
            return DateProblem(said: String(localized: "The calendar has no \(missing.written): check the day and the month"),
                               english: "The calendar has no \(missing.written): check the day and the month")
        } catch {
            return notADate
        }
        if case .range(let low, let high) = raw,
           let from = try? dateToMJDValue(low), let to = try? dateToMJDValue(high), from > to {
            return DateProblem(said: String(localized: "“\(input)” runs backwards: give the earlier date first, \(high)..\(low)"),
                               english: "“\(input)” runs backwards: give the earlier date first, \(high)..\(low)")
        }
        return nil
    }

    // MARK: - Date Clause

    private enum TimeUtype {
        case exposure
        case boundsWidth

        var column: String {
            switch self {
            case .exposure: return TemporalTAPColumns.timeExposure
            case .boundsWidth: return TemporalTAPColumns.timeBoundsWidth
            }
        }

        var defaultUnit: TimeUnit {
            switch self {
            case .exposure: return .seconds
            case .boundsWidth: return .days
            }
        }
    }

    private static func buildDateClause(dateValue: String, preset: DatePresetValue) -> String? {
        let effectiveInput = dateValue.trimmingCharacters(in: .whitespaces)
        var inputToProcess: String?

        if !effectiveInput.isEmpty {
            inputToProcess = effectiveInput
        } else if let presetRange = expandDatePreset(preset) {
            inputToProcess = presetRange
        }

        guard let input = inputToProcess else { return nil }

        let column = TemporalTAPColumns.timeBoundsSamples
        guard let raw = parseRangeRaw(input) else { return nil }

        guard let (lower, upper) = try? mjdBounds(of: raw) else { return nil }

        return "INTERSECTS( INTERVAL( \(lower), \(upper) ), \(column) ) = 1"
    }

    /// The MJDs a typed date constraint takes in: the whole of each day,
    /// month or year named. Nil when a range runs backwards.
    private static func mjdBounds(of raw: ParsedRangeRaw) throws -> (lower: Double, upper: Double)? {
        let farFuture = 1e8
        switch raw {
        case .range(let first, let last):
            guard try dateToMJDValue(first) <= dateToMJDValue(last) else { return nil }
            return (try expandSingleDateToRange(first).lower, try expandSingleDateToRange(last).upper)
        case .lessThan(let bound):
            let upper = try expandSingleDateToRange(bound).lower
            return (min(0, upper), upper)
        case .lessThanEquals(let bound):
            let upper = try expandSingleDateToRange(bound).upper
            return (min(0, upper), upper)
        case .greaterThan(let bound):
            return (try expandSingleDateToRange(bound).upper, farFuture)
        case .greaterThanEquals(let bound):
            return (try expandSingleDateToRange(bound).lower, farFuture)
        case .equals(let date):
            let day = try expandSingleDateToRange(date)
            return (day.lower, day.upper)
        }
    }

    // MARK: - Time Clause

    private static func buildTimeClause(value: String, utype: TimeUtype) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        let defaultUnit = utype.defaultUnit
        guard let raw = parseRangeRaw(trimmed) else { return nil }
        return numericRangeClause(raw, column: utype.column, suffix: { extractTimeSuffix($0).suffix }) { text, inherited in
            try normalizeTimeValue(text, defaultUnit: defaultUnit, inheritedSuffix: inherited)
        }
    }
}

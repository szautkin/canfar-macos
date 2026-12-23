// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

// MARK: - Constants

/// Julian Date threshold: values above this are JD, below are MJD
private let jdThreshold = 2400000.5

/// MJD epoch offset (Unix epoch 1970-01-01 in MJD)
private let mjdUnixEpoch = 40587.0

/// Seconds per day
private let secondsPerDay = 86400.0

// MARK: - ISO Patterns (ordered by specificity — most specific first)

private let isoPatterns: [(pattern: NSRegularExpression, granularity: DateGranularity)] = {
    let defs: [(String, DateGranularity)] = [
        (#"^\d{4}-\d{2}-\d{2}[T ]\d{1,2}:\d{2}:\d{2}\.\d+$"#, .millisecond),
        (#"^\d{4}-\d{2}-\d{2}[T ]\d{1,2}:\d{2}:\d{2}$"#, .second),
        (#"^\d{4}-\d{2}-\d{2}[T ]\d{1,2}:\d{2}$"#, .minute),
        (#"^\d{4}-\d{2}-\d{2}[T ]\d{1,2}$"#, .hour),
        (#"^\d{4}-\d{2}-\d{2}$"#, .day),
        (#"^\d{4}-\d{2}$"#, .month),
        (#"^\d{4}$"#, .year),
    ]
    return defs.map { (try! NSRegularExpression(pattern: $0.0), $0.1) }
}()

/// Gregorian, in UTC: the calendar every date here is read in.
private let utcCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()

/// A time of day written with `Z`, which says what is assumed anyway: UTC.
private let zuluPattern = try! NSRegularExpression(pattern: #"[T ][0-9:.]+Z$"#)

/// Strict numeric pattern for JD/MJD detection
private let numericPattern = try! NSRegularExpression(
    pattern: #"^[+-]?(\d+\.?\d*|\d*\.?\d+)([eE][+-]?\d+)?$"#
)

// MARK: - Public API

/// Parse a single date string and detect its format (JD, MJD, or ISO).
func parseSingleDate(_ input: String) throws -> ParsedDate {
    var trimmed = input.trimmingCharacters(in: .whitespaces)
    if zuluPattern.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) != nil {
        trimmed.removeLast()
    }
    let nsRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)

    // Try ISO patterns first (most specific first)
    for (pattern, granularity) in isoPatterns {
        if pattern.firstMatch(in: trimmed, range: nsRange) != nil {
            let date = try parseISO(trimmed, granularity: granularity)
            return ParsedDate(date: date, format: .iso, granularity: granularity)
        }
    }

    // Try numeric: JD or MJD
    if let numeric = Double(trimmed), numeric.isFinite,
       numericPattern.firstMatch(in: trimmed, range: nsRange) != nil {
        if numeric > jdThreshold {
            let mjd = numeric - jdThreshold
            return ParsedDate(date: mjdToDate(mjd), format: .jd, granularity: .millisecond)
        }
        return ParsedDate(date: mjdToDate(numeric), format: .mjd, granularity: .millisecond)
    }

    throw SearchError.parseError("Cannot parse date: \"\(trimmed)\"")
}

/// Parse a single date string and return its MJD value.
func dateToMJDValue(_ input: String) throws -> Double {
    let parsed = try parseSingleDate(input)
    // A JD or MJD is the number typed, not its trip through a Date.
    guard parsed.format != .iso, let typed = Double(input.trimmingCharacters(in: .whitespaces)) else {
        return dateToMJD(parsed.date)
    }
    return parsed.format == .jd ? typed - jdThreshold : typed
}

/// Expand a single date to an MJD range covering the full granularity.
/// E.g. "2018" → (lower: MJD(2018-01-01), upper: MJD(2019-01-01))
func expandSingleDateToRange(_ input: String) throws -> (lower: Double, upper: Double) {
    let parsed = try parseSingleDate(input)

    // Numeric dates are point values — no expansion
    if parsed.format == .jd || parsed.format == .mjd {
        let mjd = try dateToMJDValue(input)
        return (lower: mjd, upper: mjd)
    }

    let lower = dateToMJD(parsed.date)
    let upper = dateToMJD(try addGranularity(parsed.date, granularity: parsed.granularity))
    return (lower: lower, upper: upper)
}

/// Expand a date preset to an MJD range string relative to now.
func expandDatePreset(_ preset: DatePresetValue) -> String? {
    guard preset != .none else { return nil }

    let now = Date()
    let upperMJD = dateToMJD(now)

    let step: (Calendar.Component, Int)
    switch preset {
    case .past24Hours: step = (.hour, -24)
    case .pastWeek: step = (.day, -7)
    case .pastMonth: step = (.month, -1)
    case .none: return nil
    }
    guard let past = utcCalendar.date(byAdding: step.0, value: step.1, to: now) else { return nil }

    let lowerMJD = dateToMJD(past)
    return "\(lowerMJD)..\(upperMJD)"
}

// MARK: - Conversion Utilities

/// Convert a Date to MJD value.
func dateToMJD(_ date: Date) -> Double {
    return date.timeIntervalSince1970 / secondsPerDay + mjdUnixEpoch
}

/// Convert MJD to a Date (UTC).
func mjdToDate(_ mjd: Double) -> Date {
    return Date(timeIntervalSince1970: (mjd - mjdUnixEpoch) * secondsPerDay)
}

/// Parse an ISO date string to a UTC Date, normalizing partial formats.
private func parseISO(_ input: String, granularity: DateGranularity) throws -> Date {
    var normalized = input.replacingOccurrences(of: " ", with: "T")

    // Pad a single-digit hour ("T9:" → "T09:", and an hour alone).
    normalized = normalized.replacingOccurrences(of: "T(\\d)(?=:|$)", with: "T0$1", options: .regularExpression)

    switch granularity {
    case .year:
        normalized = "\(normalized)-01-01T00:00:00.000Z"
    case .month:
        normalized = "\(normalized)-01T00:00:00.000Z"
    case .day:
        normalized = "\(normalized)T00:00:00.000Z"
    case .hour:
        normalized = "\(normalized):00:00.000Z"
    case .minute:
        normalized = "\(normalized):00.000Z"
    case .second:
        normalized = "\(normalized).000Z"
    case .millisecond:
        normalized = "\(normalized)Z"
    }

    guard let date = SharedFormatters.iso8601Fractional.date(from: normalized) else {
        throw SearchError.parseError("Invalid ISO date: \"\(input)\"")
    }
    // The formatter rolls a day the calendar has not over: "2023-02-29" was
    // searched as 1–2 March (QA 79, 79-S-2). The date read is the one written.
    let read = utcCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    let readParts = [read.year, read.month, read.day, read.hour, read.minute, read.second].compactMap { $0 }
    let written = input.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }.prefix(6)
    guard Array(readParts.prefix(written.count)) == Array(written) else { throw NoSuchDate(written: input) }
    return date
}

/// A date written in the right form that the calendar has not: `2023-02-29`.
struct NoSuchDate: Error, Equatable {
    let written: String
}

/// Add one unit of granularity to a Date (UTC).
private func addGranularity(_ date: Date, granularity: DateGranularity) throws -> Date {
    let component: Calendar.Component
    switch granularity {
    case .year: component = .year
    case .month: component = .month
    case .day: component = .day
    case .hour: component = .hour
    case .minute: component = .minute
    case .second: component = .second
    case .millisecond: return date.addingTimeInterval(0.001)
    }
    guard let next = utcCalendar.date(byAdding: component, value: 1, to: date) else {
        throw SearchError.parseError("No date follows \(date)")
    }
    return next
}

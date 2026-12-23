// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Build ADQL WHERE clauses for miscellaneous constraints:
/// intent, public-only, data release date.
enum MiscBuilder {

    /// Build intent clause: `Observation.intent = 'science' | 'calibration'`
    static func buildIntentClause(_ intent: IntentValue) -> String? {
        switch intent {
        case .science:
            return "Observation.intent = 'science'"
        case .calibration:
            return "Observation.intent = 'calibration'"
        case .any:
            return nil
        }
    }

    /// Build public-only clause: `Plane.dataRelease <= '<today ISO>'`
    static func buildPublicOnlyClause(_ publicOnly: Bool, now: Date = Date()) -> String? {
        guard publicOnly else { return nil }
        let today = SharedFormatters.yyyyMMddUTC.string(from: now)
        return "Plane.dataRelease <= '\(today)'"
    }

    /// Build data release date clause. A year, a month or a day is the whole
    /// of it, as for the observation date: `<= 2020` takes all of 2020.
    static func buildDataReleaseClause(_ value: String) -> String? {
        let column = "Plane.dataRelease"
        guard let raw = parseRangeRaw(value) else { return nil }

        switch raw.operand {
        case .range:
            guard let lowerRaw = raw.lowerRaw, let upperRaw = raw.upperRaw else { return nil }
            return "\(column) >= '\(period(lowerRaw).first)' AND \(column) <= '\(period(upperRaw).last)'"

        case .lessThan:
            guard let upperRaw = raw.upperRaw else { return nil }
            return "\(column) < '\(period(upperRaw).first)'"

        case .lessThanEquals:
            guard let upperRaw = raw.upperRaw else { return nil }
            return "\(column) <= '\(period(upperRaw).last)'"

        case .greaterThan:
            guard let lowerRaw = raw.lowerRaw else { return nil }
            return "\(column) > '\(period(lowerRaw).last)'"

        case .greaterThanEquals:
            guard let lowerRaw = raw.lowerRaw else { return nil }
            return "\(column) >= '\(period(lowerRaw).first)'"

        case .equals:
            guard let valueRaw = raw.valueRaw else { return nil }
            let day = period(valueRaw)
            return "\(column) >= '\(day.first)' AND \(column) <= '\(day.last)'"
        }
    }

    // MARK: - Private

    /// What a typed date stands for, as literals ready to quote: an ISO date
    /// from its first millisecond to its last, a JD or MJD one instant. What is not
    /// a date (the form and its tool refuse it) is escaped and sent as typed,
    /// for CADC to answer.
    private static func period(_ text: String) -> (first: String, last: String) {
        guard let parsed = try? parseSingleDate(text), let range = try? expandSingleDateToRange(text) else {
            let typed = escapeSql(text)
            return (typed, typed)
        }
        func literal(_ mjd: Double, before: TimeInterval = 0) -> String {
            // To the millisecond: the trip through MJD can land just under it.
            let millis = (mjdToDate(mjd).timeIntervalSince1970 * 1000).rounded()
            return formatISO(Date(timeIntervalSince1970: (millis + 0.1) / 1000 - before))
        }
        // An ISO period ends where the next begins: its last instant is just before.
        let step = parsed.format == .iso ? 0.001 : 0
        return (literal(range.lower), literal(range.upper, before: step))
    }

    /// ADQL timestamp literal. POSIX locale: a fixed format must not
    /// follow the user's calendar (a Buddhist-calendar Mac would emit 2569).
    private static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private static func formatISO(_ date: Date) -> String {
        isoFormatter.string(from: date)
    }
}

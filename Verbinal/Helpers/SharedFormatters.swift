// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// App-wide shared formatters.
///
/// Background: a quality audit found 11+ ad-hoc `DateFormatter` declarations
/// (some static, some instantiated per call) and 6 `ByteCountFormatter` call
/// sites scattered across modules. Apart from the obvious DRY problem,
/// instantiating a `DateFormatter` per cell render allocates noticeably
/// during scrolls. This namespace hosts the canonical instances so call
/// sites just reference `SharedFormatters.iso.date(from: …)` etc.
///
/// None is reached into after construction. `DateFormatter` is documented
/// thread-safe; the others are not, so each is used through `OneAtATime`.
enum SharedFormatters {

    // MARK: - Dates

    /// A formatter Apple promises no thread safety for, shared across actors
    /// by taking one call at a time.
    final class OneAtATime<Wrapped: Formatter>: @unchecked Sendable {
        private let lock = NSLock()
        private let formatter: Wrapped

        init(_ formatter: Wrapped) { self.formatter = formatter }

        func use<T>(_ body: (Wrapped) -> T) -> T {
            lock.withLock { body(formatter) }
        }
    }

    /// ISO-8601 with internet date-time + fractional seconds, e.g.
    /// `2024-03-15T10:30:45.123Z`. Use for parsing CADC/CAOM2 timestamps.
    static let iso8601Fractional: OneAtATime<ISO8601DateFormatter> = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return OneAtATime(f)
    }()

    /// ISO-8601 with internet date-time, no fractional seconds.
    static let iso8601: OneAtATime<ISO8601DateFormatter> = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return OneAtATime(f)
    }()

    /// An ISO-8601 time with or without fractional seconds — as the
    /// platform and the compute watcher write them.
    static func isoDate(_ text: String) -> Date? {
        iso8601.date(from: text) ?? iso8601Fractional.date(from: text)
    }

    /// How long ago `date` was, for the person: "5 minutes ago", "yesterday",
    /// and "now" for this very second. A view's `now` can be older than what
    /// it tells of — a call answered since its last tick — and what has
    /// happened is never "in 5 seconds" (QA 100, 100-1).
    static func ago(_ date: Date, now: Date = Date(), units: RelativeDateTimeFormatter.UnitsStyle = .full) -> String {
        relative.use {
            $0.unitsStyle = units
            return $0.localizedString(for: min(date, now), relativeTo: now)
        }
    }

    private static let relative: OneAtATime<RelativeDateTimeFormatter> = {
        let f = RelativeDateTimeFormatter()
        f.dateTimeStyle = .named
        return OneAtATime(f)
    }()

    /// `yyyy-MM-dd` UTC, no time-of-day. Use for date-only display.
    static let yyyyMMddUTC: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    /// `yyyy-MM-dd HH:mm:ss` UTC. Use for full observation timestamps.
    static let yyyyMMddHHmmssUTC: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    /// User-locale medium date + short time (e.g., "Apr 27, 2026 at 10:30 AM").
    static let userMediumDateShortTime: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    /// User-locale medium date + medium time (e.g., "Apr 27, 2026 at
    /// 10:30:45 AM"). For detail sheets where seconds matter.
    static let userMediumDateTime: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .medium
        return f
    }()

    /// `yyyyMMdd-HHmmss` in the local zone, POSIX locale — a sortable stamp
    /// for exported file names (e.g., `verbinal-results-20260923-143015.csv`).
    static let fileNameStamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    /// `HH:mm:ss` in the local zone, POSIX locale: a clock time in 24 hours,
    /// as the session cards and the session log show it. A twelve-hour
    /// locale's own pattern without its AM/PM read 19:18 as "07:18".
    static let clockTime: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    /// Compact month, day and 24-hour time — "Apr 27, 10:30", "27 avr., 10:30"
    /// — for the search side panels' rows (recent searches, saved queries),
    /// in the app's language. It was `en_US_POSIX`: English on a French Mac
    /// (QA 83).
    static let monthDayShortTime = monthDayShortTime(in: .current)

    static func monthDayShortTime(in locale: Locale) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        // The language's month and day, then the time: a template of both
        // says "Mar 15 at 10:30".
        let day = DateFormatter.dateFormat(fromTemplate: "MMMd", options: 0, locale: locale) ?? "MMM d"
        f.dateFormat = "\(day), HH:mm"
        return f
    }

    // MARK: - Bytes

    /// File-size byte-count formatter — used everywhere a cell shows a
    /// human-readable size (downloads, artifacts, VOSpace nodes).
    static let fileBytes: OneAtATime<ByteCountFormatter> = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        return OneAtATime(f)
    }()

    /// Convenience for `fileBytes.string(fromByteCount:)`.
    static func bytes(_ count: Int64) -> String {
        fileBytes.string(fromByteCount: count)
    }
}

extension SharedFormatters.OneAtATime where Wrapped == ISO8601DateFormatter {
    func date(from text: String) -> Date? { use { $0.date(from: text) } }
    func string(from date: Date) -> String { use { $0.string(from: date) } }
}

extension SharedFormatters.OneAtATime where Wrapped == ByteCountFormatter {
    func string(fromByteCount count: Int64) -> String { use { $0.string(fromByteCount: count) } }
}

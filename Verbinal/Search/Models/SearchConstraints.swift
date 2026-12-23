// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

// MARK: - Range Parsing

/// A range or comparison as typed: each side's text, none of them empty.
enum ParsedRangeRaw: Equatable {
    case equals(String)
    case lessThan(String)
    case lessThanEquals(String)
    case greaterThan(String)
    case greaterThanEquals(String)
    case range(String, String)
}

// MARK: - Resolver

enum ResolverValue: String, CaseIterable, Identifiable {
    case all = "ALL"
    case simbad = "SIMBAD"
    case ned = "NED"
    case vizier = "VIZIER"
    case none = "NONE"

    var id: String { rawValue }

    /// A service as anyone names it — `simbad`, `SIMBAD`, `Simbad` — or nil
    /// (plan 36 2.1: `resolve_target`'s `simbad` fell back to all).
    init?(named name: String) {
        self.init(rawValue: name.trimmingCharacters(in: .whitespaces).uppercased())
    }
}

// MARK: - Intent

enum IntentValue: String, CaseIterable, Identifiable {
    case any = ""
    case science = "science"
    case calibration = "calibration"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .any: return String(localized: "Science and Calibration")
        case .science: return String(localized: "Science only")
        case .calibration: return String(localized: "Calibration only")
        }
    }
}

// MARK: - Date Presets

enum DatePresetValue: String, CaseIterable, Identifiable {
    case none = ""
    case past24Hours = "PAST_24_HOURS"
    case pastWeek = "PAST_WEEK"
    case pastMonth = "PAST_MONTH"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: return String(localized: "None")
        case .past24Hours: return String(localized: "Past 24 hours")
        case .pastWeek: return String(localized: "Past week")
        case .pastMonth: return String(localized: "Past month")
        }
    }
}

// MARK: - Date Parsing

enum DateFormat {
    case jd
    case mjd
    case iso
}

enum DateGranularity {
    case year, month, day, hour, minute, second, millisecond
}

struct ParsedDate {
    let date: Date
    let format: DateFormat
    let granularity: DateGranularity
}

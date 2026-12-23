// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What the person and an assistant read of the sync: one source for Settings, the bar, exports and tools.
extension StorageKindCatalog {
    /// "Paused by you · Image package lists, 120 of 288".
    static func pausedLine(_ paused: StorageSyncState.Paused) -> String {
        let by = ActivitySummary.pausedBy(Initiator(rawValue: paused.by) ?? .person)
        let at: String? = switch (paused.kind, paused.done) {
        case (let kind?, let done?): "\(title(kind)), " + String(localized: "\(done) of \(paused.total ?? done)")
        case (let kind?, nil): title(kind)
        default: nil
        }
        return [by, at].compactMap { $0 }.joined(separator: " · ")
    }

    /// A kind as the person reads it.
    static func title(_ id: String) -> String {
        switch id {
        case "research": String(localized: "Research")
        case "marks": String(localized: "Marks on images")
        case "bookmarks": String(localized: "Sky bookmarks")
        case "workflows": String(localized: "Workflows")
        case "savedQueries": String(localized: "Saved queries")
        case "recentSearches": String(localized: "Recent searches")
        case "guides": String(localized: "Guides for assistants")
        case "computeHistory": String(localized: "Remote Compute history")
        case "jobHistory": String(localized: "Batch job history")
        case "userImages": String(localized: "Your added images")
        case "recentLaunches": String(localized: "Recent launches")
        case "portalDefaults": String(localized: "Portal launch defaults")
        case "results": String(localized: "Results: downloads, cutouts, search exports and figures")
        case "imagePackages": String(localized: "Image package lists")
        case "computeRuns": String(localized: "Remote Compute runs")
        case "stagedScripts": String(localized: "Batch job scripts")
        case "exports": String(localized: "Exports")
        default: id
        }
    }
}

extension SyncConflict {
    /// The other device, by its name.
    var otherName: String {
        otherDevice.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "another device")
    }

    /// "Saved queries: the query "M31 deep"".
    var heading: String {
        "\(StorageKindCatalog.title(kind)): \(title)"
    }

    var reasonLine: String {
        let other = otherName
        return switch reason {
        case .bothChanged:
            String(localized: "Changed differently on \(other) and on this Mac. The version in your storage is kept; this Mac's waits for you.")
        case .removedThere:
            String(localized: "Removed on \(other), but changed on this Mac: it stays, with this Mac's change.")
        case .removedHere:
            String(localized: "Removed on this Mac, but changed on \(other): it is back, with that change.")
        }
    }
}

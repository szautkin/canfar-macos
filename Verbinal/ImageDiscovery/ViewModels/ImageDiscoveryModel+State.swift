// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What the discovery sheet's footer says (plan 38): why the catalogue or
/// the person's last action did not go, else what a recovery found.
extension ImageDiscoveryModel {
    /// The problem to show: the last action's, else the catalogue's.
    var problem: Problem? { actions.problem ?? catalogue.problem }

    /// The person put the banner away.
    func dismissBanner() {
        actions.dismiss()
        catalogue.dismiss()
        recoveryNote = nil
    }

    /// Number of rows currently in the failed state. Drives the
    /// "Clear all errors (N)" button visibility / label in the
    /// sheet header.
    var failedCount: Int {
        rowStates.values.reduce(into: 0) { acc, state in
            if case .failed = state { acc += 1 }
        }
    }
}

extension ImageDiscoveryModel {
    // MARK: - UX helpers (timestamp + category labels)

    /// Short human label for a failure category. Used by the
    /// MatchingImagesPane row to render category-aware status
    /// chips ("Timed out" vs "Submit failed" vs "Auth"). Static
    /// so the View can call it without holding a model reference.
    /// Localisation hook lives here too — the View just renders
    /// the returned string.
    nonisolated static func categoryLabel(_ category: LastOutcome.FailureCategory) -> String {
        switch category {
        case .jobSubmitFailed:    return "Submit failed"
        case .jobTimedOut:        return "Timed out"
        case .jobFailed:          return "Job failed"
        case .manifestFetchFailed: return "No manifest"
        case .manifestParseFailed: return "Bad manifest"
        case .cancelled:          return "Cancelled"
        case .unknown:            return "Failed"
        }
    }

    /// Short relative-time label for an attempt or capture
    /// timestamp ("3 min ago", "yesterday", "May 14").
    /// Time-bounded to keep the row compact — anything older
    /// than 14 days falls back to a short absolute date so the
    /// user doesn't see "3 weeks ago" when "May 1" would fit
    /// the same width.
    nonisolated static func timeAgo(_ date: Date, now: Date = Date()) -> String {
        let elapsed = now.timeIntervalSince(date)
        // Future / clock skew → just show "now"
        if elapsed < 30 { return String(localized: "just now") }
        if elapsed < 60 { return String(localized: "\(Int(elapsed))s ago") }
        if elapsed < 3_600 {
            let m = Int(elapsed / 60)
            return String(localized: "\(m)m ago")
        }
        if elapsed < 86_400 {
            let h = Int(elapsed / 3_600)
            return String(localized: "\(h)h ago")
        }
        if elapsed < 14 * 86_400 {
            let d = Int(elapsed / 86_400)
            return String(localized: "\(d)d ago")
        }
        // Older than that: a short date, "Nov 24", "24 nov." (QA 83).
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// True when a failure with the given attempt time + category
    /// might still be recovered by the coordinator's background
    /// grace-poll task. The UI renders these rows with a "checking
    /// in background" hint instead of a hard "failed" pill — the
    /// manifest may yet land at VOSpace and flip the row green on
    /// the next sheet open.
    ///
    /// Conservative window: 10 minutes from the attempt timestamp,
    /// matching the coordinator's default `graceJobTimeout`. A
    /// fully accurate signal would require the model to know the
    /// coordinator's grace budget — overkill for now; the time-
    /// since-attempt heuristic is right ~always.
    nonisolated static func isLikelyStillRecovering(
        category: LastOutcome.FailureCategory,
        attemptedAt: Date,
        now: Date = Date()
    ) -> Bool {
        guard category == .jobTimedOut else { return false }
        return now.timeIntervalSince(attemptedAt) < 10 * 60
    }
}

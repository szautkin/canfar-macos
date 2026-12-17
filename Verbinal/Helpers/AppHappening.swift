// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 96's oracle O6 (AppSourcesOracleTests): read docs/oracles.md before changing it.

import Foundation
import VerbinalKit

/// What happens in the app beyond what the session log's sources hear, for assistants to be told as
/// events (plan 96 tier 4): the platform's sessions and jobs, Remote Compute, searches, the storage
/// sync, the screen and its viewers, Settings, the network, exports, and an idle session's end coming.
/// Each source tells `AppHappenings.shared` where its change happens, without knowing who listens; the
/// session log's hub hears them, and its feed makes them events. What a service said comes here raw
/// (a status); the feed keeps only the words the catalogue lists (E5).
enum AppHappening: Sendable, Equatable {
    /// A CANFAR session's status moved between two reads of the platform's list; `from` nil: it
    /// appeared; `to` nil: it is gone.
    case sessionStatus(session: String, type: String, from: String?, to: String?)
    case jobStatus(job: String, from: String?, to: String?)
    /// More jobs ended at once than are notified by name: one notification, one event.
    case jobsEnded(completed: Int, failed: Int)
    case computeState(from: ComputeState, to: ComputeState)
    /// A run of code on Remote Compute finished, by the watcher's verdict or the app's.
    case computeRunFinished(execution: String, status: String, exitCode: Int?)
    case searchFinished(search: Int, tab: SearchTab, outcome: SearchEnd, rows: Int?)
    /// A round of the storage sync ended, not paused.
    case syncFinished(imported: Int, sent: Int, failed: Bool, found: Int, toChoose: Int)
    /// Conflicts began waiting for the person in a collection: how many new, how many in all.
    case syncConflicts(collection: String, new: Int, waiting: Int)
    case screenChanged(mode: AppMode)
    case viewerOpened(Viewer, tab: UUID, index: Int)
    case viewerClosed(Viewer, tab: UUID)
    case settingsChanged(SettingsSection)
    case networkChanged(online: Bool?, interface: String)
    case exportFinished(bundle: String, modules: Int)
    /// An approved session will end for want of calls, in `secondsLeft`.
    case sessionEnding(session: UUID, secondsLeft: Int)

    enum SearchTab: String, CaseIterable, Sendable { case form, adql }
    enum SearchEnd: String, CaseIterable, Sendable { case completed, failed, cancelled, refused }
    enum Viewer: String, CaseIterable, Sendable { case fits, cube }
    enum SettingsSection: String, CaseIterable, Sendable { case aiAgent, aiCompute }
}

/// Where the app's sources tell what happens: one channel, heard by the session log's hub.
enum AppHappenings {
    static let shared = Observers<AppHappening>()
}

extension StatusTransitions {
    /// A status that moved between the two polls.
    struct Move: Equatable {
        let id: String
        /// Nil: it appeared.
        let from: String?
        /// Nil: it is gone.
        let to: String?
    }

    /// Each item whose status moved: appeared, changed, or gone, in id order. None on the first poll,
    /// as `changed` says: what stood before the app looked is not news.
    var moves: [Move] {
        guard let previous else { return [] }
        return Set(previous.keys).union(current.keys).sorted().compactMap { id in
            previous[id] == current[id] ? nil : Move(id: id, from: previous[id], to: current[id])
        }
    }
}

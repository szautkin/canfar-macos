// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What the sync says of itself: its status, how far it has got, and why it runs.
extension StorageSync {
    /// Where a collection stands (plan 38): not kept in storage, waiting
    /// for its first sync, syncing now, synced (when), or why not.
    enum CollectionState: Equatable, Sendable {
        case off, waiting, syncing
        case synced(Date)
        case failed(String)

        /// Its state as an assistant reads it.
        var name: String {
            switch self {
            case .off: "off"
            case .waiting: "waiting"
            case .syncing: "syncing"
            case .synced: "synced"
            case .failed: "failed"
            }
        }

        /// The one reading of what the sync knows of a kind.
        static func of(declared: Bool, syncingNow: Bool, failure: String?, lastSync: Date?) -> Self {
            guard declared else { return .off }
            if syncingNow { return .syncing }
            if let failure { return .failed(failure) }
            return lastSync.map(Self.synced) ?? .waiting
        }
    }

    /// What the person and an assistant are told of a kind.
    struct KindStatus: Equatable, Sendable {
        let id: String
        let declared: Bool
        let folder: String
        let items: Int
        let bytes: Int64
        let lastSync: Date?
        let imported: Int
        let sent: Int
        let note: String?
        let failure: String?
        var state: CollectionState = .off
    }

    struct Status: Equatable, Sendable {
        /// Whether the account has CANFAR storage; nil until a sync looked.
        var hasStorage: Bool?
        var hasManifest: Bool
        var kinds: [KindStatus]
        var lastSync: Date?
        var lastFailure: String?
        var running: Bool
        /// Who paused it, why, when, and where it had got to (plan 40).
        var paused: StorageSyncState.Paused? = nil
        /// The kind syncing now, and how far it has got.
        var progress: Progress? = nil
        /// Its task on the activity bar, when it is there (the app's to say).
        var activityTask: Int? = nil
        /// What the person decides (plan 45).
        var conflicts: [SyncConflict] = []
    }

    /// How far a kind has got (plan 40).
    struct Progress: Equatable, Sendable {
        let kind: String
        let done: Int
        let total: Int
    }

    /// What a sync tells its watcher as it goes (plan 40).
    enum Event: Equatable, Sendable {
        /// A run begins: slow work shows on the bar (plan 44 E5).
        case began
        /// A kind's count.
        case progress(Progress)
        /// The run is over: what moved, and why it failed, if it did; or it
        /// was paused, and goes on when resumed. `found`: the conflicts it
        /// found; `toChoose`: all that wait for the person (plan 45).
        case ended(imported: Int, sent: Int, failure: String?, paused: Bool, found: Int = 0, toChoose: Int = 0)
        /// Whether the account has CANFAR storage, said as soon as it is
        /// known — at the run's first request, not its end: Spec Viewer's
        /// projects wait on it (2026-11-10: a run's project went to the Mac
        /// while a long sync went on).
        case storage(Bool)
    }

    /// Why a sync runs.
    enum Reason: String, Sendable {
        case signedIn, cameBack, changed, asked
        /// Tried again after a failure, its wait over (plan 44 E2).
        case retry
        /// An automatic sync does not look again for storage the account has
        /// not got; one asked for, or tried again, does.
        var isAutomatic: Bool { self != .asked && self != .retry }
        /// Waits out failures in a row: a sync after a change, or on coming
        /// back. A sign-in — each launch — tries once whatever failed before
        /// (plan 44 F-9): storage set back and Verbinal relaunched waited
        /// unseen for up to an hour, its results with it.
        var waitsOutFailures: Bool { self == .changed || self == .cameBack }
    }
}

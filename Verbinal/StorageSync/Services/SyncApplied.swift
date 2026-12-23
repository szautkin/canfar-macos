// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os

/// What a sync asked the store here to keep, to see afterwards what it took.
/// A store may refuse an item (a name it reserves, a text over its limit, a
/// failed write): the sync must not go on as though it were here, or it
/// writes a removal, or an older copy, for every device.
struct SyncApplied {
    private var asked: [String: (before: String?, applied: String?)] = [:]

    /// The items refused at an earlier sync, as `memory` keeps them.
    static func held(in memory: [String: String]) -> Set<String> {
        Set(memory.keys.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) })
    }

    private static let prefix = "refused:"
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "StorageSync")

    /// `applied` was asked of the store (nil: to remove the item), which had
    /// `before` (nil: nothing) at the first asking of this pass. Both are content hashes.
    mutating func note(_ name: String, before: String?, applied: String?) {
        asked[name] = (asked[name]?.before ?? before, applied)
    }

    var isEmpty: Bool { asked.isEmpty }

    /// Those the store left as they were: not what was applied, nor changed
    /// by it (a store may trim or rename what it takes).
    func refused(now: [String: String]) -> Set<String> {
        Set(asked.filter { now[$0.key] == $0.value.before && now[$0.key] != $0.value.applied }.keys)
    }

    /// Kept between syncs, so the next one asks again. Said in the log the
    /// first time only.
    static func memory(of refused: Set<String>, kind: String, held: Set<String>) -> [String: String] {
        for name in refused.subtracting(held) {
            logger.error("\(kind, privacy: .public): this Mac's store did not take \(name, privacy: .private); asked again at each sync")
        }
        return Dictionary(uniqueKeysWithValues: refused.map { (prefix + $0, "") })
    }
}

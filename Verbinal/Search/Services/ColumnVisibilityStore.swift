// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Persistence of per-column visibility overrides for the search results table.
///
/// Abstracts the storage backend away from ``SearchResultColumns`` so tests can
/// inject an in-memory store and production code can't accidentally leak state
/// into global `UserDefaults`. Keys are per-column ids (``SearchResultColumn/id``).
protocol ColumnVisibilityStore: Sendable {
    /// The visibility the person set for `id`; nil when they set none, and the
    /// default-visible policy applies.
    func visibility(forID id: String) -> Bool?

    /// Persist an explicit visibility value for `id`.
    func setVisible(_ visible: Bool, forID id: String)

    /// Remove every stored override. After calling, ``visibility(forID:)``
    /// returns nil for all ids and the default policy applies to future
    /// ``SearchResultColumns`` loads.
    func clearAll()
}

/// `UserDefaults`-backed implementation. Uses a single namespaced key prefix,
/// so `clearAll()` can scan & remove without affecting unrelated defaults
/// entries (one key at a time).
///
/// `@unchecked Sendable` because `UserDefaults` is documented thread-safe by
/// Apple but not yet formally marked `Sendable`. Our callers touch this only
/// from `@MainActor`, so the audit is straightforward.
struct UserDefaultsColumnVisibilityStore: ColumnVisibilityStore, PrefixedDefaults, @unchecked Sendable {
    /// Namespaced so `clearAll` can scope its deletes safely. Anyone adding a
    /// new `UserDefaults` key must NOT start it with this prefix.
    static let keyPrefix = "search.col.visible."

    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func visibility(forID id: String) -> Bool? {
        defaults.object(forKey: key(id)) == nil ? nil : defaults.bool(forKey: key(id))
    }

    func setVisible(_ visible: Bool, forID id: String) {
        defaults.set(visible, forKey: key(id))
    }
}

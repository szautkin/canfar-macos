// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What the apply under way tells its applier of itself.
enum ApplyAttempt {
    /// Whether it is a change being tried again after it failed — so a launch
    /// first asks whether it was made all the same, and a delete of what is
    /// already gone is done (plan 30 W4).
    @TaskLocal static var isRetry = false
    /// When the change was proposed: what an attempt of it made is no older.
    @TaskLocal static var proposed: Date?
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import os

/// A value a test reads and writes from more than one task, such as a clock it moves: kept under a lock.
final class Locked<Value: Sendable>: Sendable {
    private let box: OSAllocatedUnfairLock<Value>

    init(_ value: Value) { box = OSAllocatedUnfairLock(initialState: value) }

    var value: Value {
        get { box.withLock { $0 } }
        set { box.withLock { $0 = newValue } }
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A measured value as the iOS screens show it.
enum iOSNumberText {
    /// Five significant digits; a dash where there is no number.
    static func value(_ value: Float) -> String { self.value(Double(value)) }

    static func value(_ value: Double) -> String {
        value.isFinite ? value.formatted(.number.precision(.significantDigits(1...5))) : "—"
    }
}

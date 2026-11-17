// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A number as a person reads it, wherever one is shown: Spec Viewer's
/// readouts and the analyses' sentences say it the same way (plan 69: moved
/// from the analyses' tools, which the viewer had to name to use it).
enum NumberText {
    /// Six significant figures; zero as "0".
    static func said(_ value: Double) -> String {
        value == 0 ? "0" : String(format: "%.6g", value)
    }
}

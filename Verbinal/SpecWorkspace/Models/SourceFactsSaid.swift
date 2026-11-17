// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// A source's facts as the person reads them (plan 59 M4): the Source pane
/// says them, and so does a run that was told them — the workspace's words,
/// read by both tiles (plan 69).
extension Spectrum1D.Medium {
    /// Where the wavelengths are measured, as the person reads it.
    var said: String {
        switch self {
        case .vacuum: String(localized: "In vacuum")
        case .air: String(localized: "In air")
        case .unknown: String(localized: "Air or vacuum: not said")
        }
    }
}

extension SourceFacts.Frame {
    /// The frame the spectral axis is in, as the person reads it.
    var said: String {
        switch self {
        case .observed: String(localized: "As observed")
        case .heliocentric: String(localized: "Heliocentric")
        case .barycentric: String(localized: "Barycentric")
        }
    }
}

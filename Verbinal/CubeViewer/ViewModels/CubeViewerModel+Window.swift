// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// The transfer window: normalized so that 0 and 1 are the cube's p0.1 and
/// p99.9, the range the volume is normalised over.
extension CubeViewerModel {
    /// Raw-value span for mapping the normalized [0,1] window onto data values;
    /// 1 when stats are absent, the data is flat, or the span is past Float's range.
    var statsRange: Float {
        guard let stats else { return 1 }
        let range = stats.hi - stats.lo
        return range.isFinite && range > 0 ? range : 1
    }

    /// Current window expressed in raw data values (for the readout).
    var rawWindow: (lo: Float, hi: Float) {
        guard let stats else { return (0, 1) }
        let r = statsRange
        return (stats.lo + windowLo * r, stats.lo + windowHi * r)
    }

    /// Window the full data min…max.
    func autoWindowFullRange() {
        guard stats != nil else { return }
        (windowLo, windowHi) = fullRangeWindow
        requestSliceRender()
    }

    /// The data's min…max as the normalized window, whose 0 and 1 are the
    /// p0.1 and p99.9: below 0 and above 1 where the data runs past them
    /// (QA 76-C-1). Nil-stats and constant cubes keep 0…1: a window from a
    /// value to itself shows nothing.
    var fullRangeWindow: (lo: Float, hi: Float) {
        guard let stats, stats.min < stats.max else { return (0, 1) }
        let r = statsRange
        return ((stats.min - stats.lo) / r, (stats.max - stats.lo) / r)
    }

    /// The widest window the controls and tools take: 0 and 1, and on to the
    /// data's min and max where they run past.
    var windowBounds: ClosedRange<Float> {
        let full = fullRangeWindow
        return min(0, full.lo)...max(1, full.hi)
    }

    /// Window the first look (``LinearCut``): black a little below the
    /// background, white where the brightest percent begins — the load-time
    /// default and the panel's Auto.
    func autoWindow() {
        (windowLo, windowHi) = firstLookWindow
        requestSliceRender()
    }

    /// The first look as the normalized window.
    var firstLookWindow: (lo: Float, hi: Float) {
        guard let stats else { return (0, 1) }
        let r = statsRange
        return ((stats.firstLook.lo - stats.lo) / r, (stats.firstLook.hi - stats.lo) / r)
    }

    /// Window the robust p0.1…p99.9 percentile range — the range the volume
    /// is normalised over.
    func autoWindowPercentile() {
        windowLo = 0
        windowHi = 1
        requestSliceRender()
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

extension Spectrum1D {
    /// The places in `range` (in its spectral unit) that depart most from a
    /// line through the range's edges, strongest first, `count` of them,
    /// each at least a fifth of the range over `count` from the others —
    /// where a line fit would start. The same rule as the recipe's own first
    /// guess (`spec_fit_line_profile._initial_model`), so the starts Spec
    /// Viewer suggests are the ones the fit would take anyway. Empty when
    /// the range holds too few points.
    public func strongestDepartures(in range: ClosedRange<Double>, count: Int) -> [Double] {
        var points: [(x: Double, y: Double)] = []
        for segment in segments {
            for i in 0..<segment.count where range.contains(segment.spectral[i]) && segment.flux[i].isFinite {
                points.append((segment.spectral[i], segment.flux[i]))
            }
        }
        points.sort { $0.x < $1.x }
        guard count > 0, points.count >= 5, let first = points.first?.x, let last = points.last?.x, first < last else { return [] }
        let edge = max(2, points.count / 10)
        func median(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            return sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
        }
        let leftPoints = points.prefix(edge), rightPoints = points.suffix(edge)
        let left = median(leftPoints.map(\.y)), right = median(rightPoints.map(\.y))
        let leftX = leftPoints.map(\.x).reduce(0, +) / Double(edge), rightX = rightPoints.map(\.x).reduce(0, +) / Double(edge)
        let slope = (right - left) / max(rightX - leftX, .ulpOfOne)
        var remaining = points.map { $0.y - (left + slope * ($0.x - leftX)) }
        // The recipe masks ±2 × (0.1 / count) half-widths around each start.
        let mask = 2 * (0.1 / Double(count)) * (last - first) / 2
        var found: [Double] = []
        while found.count < count {
            guard let strongest = remaining.indices.max(by: { abs(remaining[$0]) < abs(remaining[$1]) }),
                  remaining[strongest] != 0 else { break }
            let place = points[strongest].x
            found.append(place)
            for i in points.indices where abs(points[i].x - place) < mask { remaining[i] = 0 }
        }
        return found
    }
}

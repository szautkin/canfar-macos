// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// How at most `maxPoints` bins are shared among a spectrum's segments —
/// the one rule for every binned answer (plan 61 T5). The cap holds always:
/// each segment's share was at least one on top of its size's, so 37
/// echelle orders asked for 16 gave 37.
///
/// With a bin for every segment to spare, each segment that has points gets
/// one, and the rest go by size, largest remainder first, so the shares add
/// up to the cap. With fewer bins than segments, the segments are binned
/// together, along the axis.
public enum BinLayout: Equatable, Sendable {
    /// So many bins in each segment, in order; none in an empty one.
    case perSegment([Int])
    /// So many bins along the axis, across the segments.
    case merged(Int)

    public init(counts: [Int], maxPoints: Int) {
        let cap = max(1, maxPoints)
        let filled = counts.filter { $0 > 0 }.count
        guard filled <= cap else { self = .merged(cap); return }
        let total = counts.reduce(0) { $0 + max(0, $1) }
        let spare = cap - filled
        guard total > 0, spare > 0 else { self = .perSegment(counts.map { $0 > 0 ? 1 : 0 }); return }
        // Each one's part of the spare by its size: the whole part now, the
        // bins left over to the largest remainders.
        let parts = counts.map { $0 > 0 ? Double(spare) * Double($0) / Double(total) : 0 }
        // Never more bins than points: what a small one cannot use goes to the others.
        var shares = zip(counts, parts).map { count, part in count > 0 ? min(count, 1 + Int(part.rounded(.down))) : 0 }
        var left = cap - shares.reduce(0, +)
        let order = parts.indices.sorted { parts[$0] - parts[$0].rounded(.down) > parts[$1] - parts[$1].rounded(.down) }
        var gave = true
        while left > 0, gave {
            gave = false
            for index in order where left > 0 && shares[index] < counts[index] {
                shares[index] += 1
                left -= 1
                gave = true
            }
        }
        self = .perSegment(shares)
    }

    public var isMerged: Bool {
        if case .merged = self { return true }
        return false
    }

    /// Indices `0..<count` cut into at most `bins` runs of equal length.
    static func runs(_ indices: Range<Int>, bins: Int) -> [Range<Int>] {
        guard !indices.isEmpty, bins > 0 else { return [] }
        let size = max(1, Int((Double(indices.count) / Double(bins)).rounded(.up)))
        return stride(from: indices.lowerBound, to: indices.upperBound, by: size).map { $0..<min($0 + size, indices.upperBound) }
    }

    /// The merged layout's bins: the points, as (part, index), in each of `bins` equal stretches of the
    /// axis all the parts lie on, those with none left out. `place` says where a point is on it.
    static func stretches(of parts: [Range<Int>], bins: Int, place: (_ part: Int, _ index: Int) -> Double) -> [[(Int, Int)]] {
        var low = Double.infinity, high = -Double.infinity
        for part in parts.indices {
            for index in parts[part] {
                let at = place(part, index)
                guard at.isFinite else { continue }
                low = min(low, at)
                high = max(high, at)
            }
        }
        guard low <= high else { return [] }
        var stretches = Array(repeating: [(Int, Int)](), count: bins)
        for part in parts.indices {
            for index in parts[part] {
                stretches[stretch(of: place(part, index), low: low, high: high, bins: bins)].append((part, index))
            }
        }
        return stretches.filter { !$0.isEmpty }
    }

    /// Which of `bins` equal stretches of `low…high` each value falls in:
    /// the merged layout's bins, by place on the axis.
    static func stretch(of value: Double, low: Double, high: Double, bins: Int) -> Int {
        guard high > low, bins > 1 else { return 0 }
        // Held to the bins as a Double: an Int of NaN or of a huge one traps.
        let place = (value - low) / (high - low) * Double(bins)
        guard place > 0 else { return 0 }
        return place < Double(bins) ? Int(place) : bins - 1
    }
}

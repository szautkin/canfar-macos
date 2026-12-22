// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A series drawn at any zoom without losing what is narrow (plan 55, spike
/// 0.4a): for each pixel column, the lowest and highest value in it, read
/// from a pyramid of block minima and maxima built once — O(log n) a
/// column, so a 10⁶-point spectrum redraws in about a millisecond, and a
/// line three points wide is still there at full view.
///
/// NaN is a gap, never a value: a column with nothing finite is nil, and
/// the line breaks there.
public struct SeriesEnvelope: Sendable {
    /// One pixel column: its extremes, and the first and last values in it,
    /// so the line runs on from the column before and to the one after.
    public struct Column: Sendable, Equatable {
        public let low: Double
        public let high: Double
        public let first: Double
        public let last: Double
    }

    /// What to draw over a range: every point when there are few enough,
    /// else a column of extremes per pixel.
    public enum Rendering: Sendable, Equatable {
        case points([(x: Double, y: Double)])
        case columns([Column?])

        public static func == (a: Rendering, b: Rendering) -> Bool {
            switch (a, b) {
            case (.points(let p), .points(let q)):
                return p.count == q.count && zip(p, q).allSatisfy { $0.x == $1.x && ($0.y == $1.y || ($0.y.isNaN && $1.y.isNaN)) }
            case (.columns(let c), .columns(let d)): return c == d
            default: return false
            }
        }
    }

    public let x: [Double]
    public let y: [Double]
    /// levels[k]: the minima and maxima of blocks of 2^(k+1) points.
    private let lows: [[Double]]
    private let highs: [[Double]]

    /// `x` ascending, as long as `y`.
    public init(x: [Double], y: [Double]) {
        precondition(x.count == y.count, "x and y must be as long")
        self.x = x
        self.y = y
        var lows: [[Double]] = [], highs: [[Double]] = []
        if y.count > 1 {
            // The first level straight from `y`: no copy of the whole series on the way.
            let pairs = 0..<(y.count / 2)
            func low(_ i: Int) -> Double { y[i].isFinite ? y[i] : .infinity }
            func high(_ i: Int) -> Double { y[i].isFinite ? y[i] : -.infinity }
            var lo = pairs.map { min(low(2 * $0), low(2 * $0 + 1)) }
            var hi = pairs.map { max(high(2 * $0), high(2 * $0 + 1)) }
            lows.append(lo)
            highs.append(hi)
            while lo.count > 1 {
                let n = lo.count / 2
                lo = (0..<n).map { min(lo[2 * $0], lo[2 * $0 + 1]) }
                hi = (0..<n).map { max(hi[2 * $0], hi[2 * $0 + 1]) }
                lows.append(lo)
                highs.append(hi)
            }
        }
        self.lows = lows
        self.highs = highs
    }

    public var count: Int { x.count }

    /// The index of the first point at or after `value`.
    public func lowerIndex(_ value: Double) -> Int {
        var low = 0, high = x.count
        while low < high {
            let mid = (low + high) / 2
            if x[mid] < value { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// What to draw over `range` in `columns` pixel columns. Points when the
    /// range holds at most twice as many points as columns, and always the
    /// point just outside each end, so the line runs to the edge.
    public func rendering(over range: ClosedRange<Double>, columns: Int) -> Rendering {
        // Not a range, or one without a width to divide into columns: nothing.
        let span = range.upperBound - range.lowerBound
        guard columns > 0, !x.isEmpty, span > 0, span.isFinite else { return .points([]) }
        let inside = lowerIndex(range.lowerBound)..<lowerIndex(range.upperBound.nextUp)
        // Wholly to one side of the series: nothing of it is in view.
        guard inside.lowerBound < x.count, inside.upperBound > 0 else { return .points([]) }
        let start = max(0, inside.lowerBound - 1)
        let end = min(x.count, inside.upperBound + 1)
        if end - start - columns <= columns {
            return .points((start..<end).map { (x[$0], y[$0]) })
        }
        let width = span / Double(columns)
        var out: [Column?] = []
        out.reserveCapacity(columns)
        var a = inside.lowerBound
        for c in 0..<columns {
            let edge = range.lowerBound + Double(c + 1) * width
            let b = c == columns - 1 ? inside.upperBound : lowerIndex(edge)
            out.append(column(a..<b))
            a = b
        }
        return .columns(out)
    }

    func column(_ range: Range<Int>) -> Column? {
        guard let (low, high) = minMax(range) else { return nil }
        let first = firstFinite(in: range).map { y[$0] } ?? low
        let last = lastFinite(in: range).map { y[$0] } ?? high
        return Column(low: low, high: high, first: first, last: last)
    }

    /// The extremes of `range`, from the largest aligned blocks inside it.
    private func minMax(_ range: Range<Int>) -> (Double, Double)? {
        guard !range.isEmpty else { return nil }
        var low = Double.infinity, high = -Double.infinity
        var i = range.lowerBound
        let end = range.upperBound
        while i < end {
            // The largest level whose block starts at i and fits before end.
            var level = -1
            while level + 1 < lows.count {
                let size = 1 << (level + 2)
                if i & (size - 1) != 0 || i + size > end { break }
                level += 1
            }
            if level < 0 {
                if y[i].isFinite { low = min(low, y[i]); high = max(high, y[i]) }
                i += 1
            } else {
                let k = i >> (level + 1)
                low = min(low, lows[level][k])
                high = max(high, highs[level][k])
                i += 1 << (level + 1)
            }
        }
        guard low.isFinite, high.isFinite else { return nil }
        return (low, high)
    }

    /// The first finite point in `range`, stepping over blocks with none: a
    /// long gap costs no more than the pyramid's height.
    private func firstFinite(in range: Range<Int>) -> Int? {
        var i = range.lowerBound
        while i < range.upperBound {
            if y[i].isFinite { return i }
            var step = 1
            for (level, block) in lows.enumerated() {
                let size = 2 << level
                guard i & (size - 1) == 0, i + size <= range.upperBound, block[i >> (level + 1)] == .infinity else { break }
                step = size
            }
            i += step
        }
        return nil
    }

    /// The last finite point in `range`, the same from the other end.
    private func lastFinite(in range: Range<Int>) -> Int? {
        var end = range.upperBound
        while end > range.lowerBound {
            if y[end - 1].isFinite { return end - 1 }
            var step = 1
            for (level, block) in lows.enumerated() {
                let size = 2 << level
                guard end & (size - 1) == 0, end - size >= range.lowerBound, block[(end >> (level + 1)) - 1] == .infinity else { break }
                step = size
            }
            end -= step
        }
        return nil
    }

    /// The lowest and highest finite values over `range`; nil when none.
    public func extremes(over range: ClosedRange<Double>) -> ClosedRange<Double>? {
        let a = lowerIndex(range.lowerBound), b = lowerIndex(range.upperBound.nextUp)
        return minMax(a..<b).map { $0.0...$0.1 }
    }
}

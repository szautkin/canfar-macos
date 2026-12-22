// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

extension Spectrum1D {
    /// A point of a binned spectrum: the mean of its bin's measured points,
    /// at their mean spectral value; σ the mean's, √Σσ²/n (plan 59 S8); how
    /// many points it holds.
    public struct Bin: Sendable, Equatable, Encodable {
        public let x: Double
        public let flux: Double
        public let sigma: Double?
        public let points: Int
    }

    /// A binned spectrum: its bins, segment by segment — or, when fewer bins
    /// were asked for than it has segments, one list along the axis, said
    /// (`merged`).
    public struct Binned: Sendable, Equatable {
        public let segments: [[Bin]]
        public let merged: Bool
    }

    /// At most `maxPoints` bins over `range` (all of it when nil), always
    /// (plan 61 T5): segment by segment, shared by their sizes, while there
    /// is a bin for each; else across them, by place on the axis — `BinLayout`.
    /// For an answer, not a plot, which draws from its envelope (plan 55
    /// `get_spectrum`). A bin with no measured point is left out.
    public func binned(maxPoints: Int, over range: ClosedRange<Double>? = nil) -> Binned {
        let parts = segments.map { $0.indices(in: range) }
        switch BinLayout(counts: parts.map(\.count), maxPoints: maxPoints) {
        case .perSegment(let shares):
            let bins = zip(segments.indices, shares).compactMap { segment, share -> [Bin]? in
                let bins = BinLayout.runs(parts[segment], bins: share).compactMap { run in
                    bin(run.lazy.map { (segment, $0) })
                }
                return bins.isEmpty ? nil : bins
            }
            return Binned(segments: bins, merged: false)
        case .merged(let count):
            let points = parts.indices.flatMap { segment in parts[segment].map { (segment, $0) } }
            var low = Double.infinity, high = -Double.infinity
            for (segment, index) in points {
                low = min(low, segments[segment].spectral[index])
                high = max(high, segments[segment].spectral[index])
            }
            guard low <= high else { return Binned(segments: [], merged: true) }
            var stretches = Array(repeating: [(Int, Int)](), count: count)
            for point in points {
                let x = segments[point.0].spectral[point.1]
                stretches[BinLayout.stretch(of: x, low: low, high: high, bins: count)].append(point)
            }
            let bins = stretches.compactMap { bin($0) }
            return Binned(segments: bins.isEmpty ? [] : [bins], merged: true)
        }
    }

    /// The mean of these points' measured ones (segment, index), σ the mean's;
    /// nil with none measured. σ is not known unless every one's is.
    private func bin(_ points: some Sequence<(Int, Int)>) -> Bin? {
        var count = 0, x = 0.0, flux = 0.0, variance = 0.0, sigmaKnown = true
        for (segment, index) in points {
            let value = segments[segment].flux[index]
            guard value.isFinite else { continue }
            count += 1
            x += segments[segment].spectral[index]
            flux += value
            if let sigma = segments[segment].uncertainty?[index], sigma.isFinite {
                variance += sigma * sigma
            } else {
                sigmaKnown = false
            }
        }
        guard count > 0 else { return nil }
        let n = Double(count)
        return Bin(x: x / n, flux: flux / n, sigma: sigmaKnown ? variance.squareRoot() / n : nil, points: count)
    }
}

extension Spectrum1D.Segment {
    /// Where the points inside `range` are (all of them when nil): `spectral` ascends.
    func indices(in range: ClosedRange<Double>?) -> Range<Int> {
        guard let range else { return 0..<count }
        return firstIndex { $0 >= range.lowerBound }..<firstIndex { $0 > range.upperBound }
    }

    /// The first index whose place has `reached`, by halving; `count` when none has.
    private func firstIndex(where reached: (Double) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if reached(spectral[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}

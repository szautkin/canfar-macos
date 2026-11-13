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
        let parts: [(segment: Segment, indices: Range<Int>)] = segments.map { segment in
            guard let range else { return (segment, 0..<segment.count) }
            let a = segment.spectral.firstIndex { $0 >= range.lowerBound } ?? segment.count
            let b = segment.spectral.lastIndex { $0 <= range.upperBound }.map { $0 + 1 } ?? 0
            return (segment, a..<max(a, b))
        }
        switch BinLayout(counts: parts.map(\.indices.count), maxPoints: maxPoints) {
        case .perSegment(let shares):
            let bins = zip(parts, shares).compactMap { part, share -> [Bin]? in
                let bins = BinLayout.runs(part.indices, bins: share).compactMap { run in
                    Self.bin(run.map { (part.segment, $0) })
                }
                return bins.isEmpty ? nil : bins
            }
            return Binned(segments: bins, merged: false)
        case .merged(let count):
            let points = parts.flatMap { part in part.indices.map { (part.segment, $0) } }
            let xs = points.map { $0.0.spectral[$0.1] }
            guard let low = xs.min(), let high = xs.max() else { return Binned(segments: [], merged: true) }
            var stretches = Array(repeating: [(Segment, Int)](), count: count)
            for (point, x) in zip(points, xs) {
                stretches[BinLayout.stretch(of: x, low: low, high: high, bins: count)].append(point)
            }
            let bins = stretches.compactMap(Self.bin)
            return Binned(segments: bins.isEmpty ? [] : [bins], merged: true)
        }
    }

    /// The mean of these points' measured ones, σ the mean's; nil with none measured.
    private static func bin(_ points: [(Segment, Int)]) -> Bin? {
        let measured = points.filter { $0.0.flux[$0.1].isFinite }
        guard !measured.isEmpty else { return nil }
        let count = Double(measured.count)
        let sigmas = measured.compactMap { segment, index in segment.uncertainty?[index] }.filter(\.isFinite)
        let sigma = sigmas.isEmpty ? nil : sigmas.reduce(0) { $0 + $1 * $1 }.squareRoot() / Double(sigmas.count)
        return Bin(x: measured.reduce(0) { $0 + $1.0.spectral[$1.1] } / count,
                   flux: measured.reduce(0) { $0 + $1.0.flux[$1.1] } / count,
                   sigma: sigma, points: measured.count)
    }
}

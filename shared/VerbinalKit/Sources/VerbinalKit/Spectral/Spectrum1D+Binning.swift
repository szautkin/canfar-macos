// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

extension Spectrum1D {
    /// A point of a binned spectrum: the mean of its bin's measured points,
    /// at their mean spectral value; σ the bin's mean σ over √n; how many
    /// points it holds.
    public struct Bin: Sendable, Equatable, Encodable {
        public let x: Double
        public let flux: Double
        public let sigma: Double?
        public let points: Int
    }

    /// At most `maxPoints` bins over `range` (all of it when nil), segment by
    /// segment and shared by their sizes — for an answer, not a plot, which
    /// draws from its envelope (plan 55 `get_spectrum`). A bin with no
    /// measured point is left out.
    public func binned(maxPoints: Int, over range: ClosedRange<Double>? = nil) -> [[Bin]] {
        let parts: [(segment: Segment, indices: Range<Int>)] = segments.map { segment in
            guard let range else { return (segment, 0..<segment.count) }
            let a = segment.spectral.firstIndex { $0 >= range.lowerBound } ?? segment.count
            let b = segment.spectral.lastIndex { $0 <= range.upperBound }.map { $0 + 1 } ?? 0
            return (segment, a..<max(a, b))
        }
        let total = max(1, parts.reduce(0) { $0 + $1.indices.count })
        return parts.compactMap { part -> [Bin]? in
            let n = part.indices.count
            guard n > 0 else { return nil }
            let share = max(1, Int(Double(maxPoints) * Double(n) / Double(total)))
            let size = max(1, Int((Double(n) / Double(share)).rounded(.up)))
            let bins = stride(from: part.indices.lowerBound, to: part.indices.upperBound, by: size).compactMap { start -> Bin? in
                let indices = start..<min(start + size, part.indices.upperBound)
                let measured = indices.filter { part.segment.flux[$0].isFinite }
                guard !measured.isEmpty else { return nil }
                let count = Double(measured.count)
                let sigmas = part.segment.uncertainty.map { u in measured.map { u[$0] }.filter(\.isFinite) } ?? []
                let sigma = sigmas.isEmpty ? nil : sigmas.reduce(0, +) / Double(sigmas.count) / Double(sigmas.count).squareRoot()
                return Bin(x: measured.reduce(0) { $0 + part.segment.spectral[$1] } / count,
                           flux: measured.reduce(0) { $0 + part.segment.flux[$1] } / count,
                           sigma: sigma, points: measured.count)
            }
            return bins.isEmpty ? nil : bins
        }
    }
}

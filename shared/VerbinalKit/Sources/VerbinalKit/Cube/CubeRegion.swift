// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A region of a cube's spatial plane — a mark's circle (an ellipse, as a
/// mark's half-width and half-height make it) or box — in 0-based voxels
/// (plan 55 tier 1.5: a region's spectrum sent to Spec Viewer).
public struct CubeRegion: Sendable, Equatable {
    public enum Shape: String, Sendable { case ellipse, box }

    public let shape: Shape
    public let centreX: Double
    public let centreY: Double
    public let halfWidth: Double
    public let halfHeight: Double

    public init(shape: Shape, centreX: Double, centreY: Double, halfWidth: Double, halfHeight: Double) {
        self.shape = shape
        self.centreX = centreX
        self.centreY = centreY
        self.halfWidth = halfWidth
        self.halfHeight = halfHeight
    }

    /// The spaxels whose centres lie inside, within an `nx` × `ny` plane, as
    /// plane indices (`y * nx + x`). A region smaller than a spaxel has the
    /// one under its centre; one off the plane has none.
    public func spaxels(nx: Int, ny: Int) -> [Int] {
        guard nx > 0, ny > 0, halfWidth >= 0, halfHeight >= 0,
              centreX.isFinite, centreY.isFinite, halfWidth.isFinite, halfHeight.isFinite else { return [] }
        // Held to the plane before any becomes an `Int`: a region far off it
        // can be past what an `Int` holds.
        let left = max(0, (centreX - halfWidth).rounded(.up)), right = min(Double(nx - 1), (centreX + halfWidth).rounded(.down))
        let low = max(0, (centreY - halfHeight).rounded(.up)), high = min(Double(ny - 1), (centreY + halfHeight).rounded(.down))
        var inside: [Int] = []
        if left <= right, low <= high {
            for y in Int(low)...Int(high) {
                for x in Int(left)...Int(right) where contains(Double(x), Double(y)) { inside.append(y * nx + x) }
            }
        }
        if inside.isEmpty {
            let x = centreX.rounded(), y = centreY.rounded()
            if x >= 0, x <= Double(nx - 1), y >= 0, y <= Double(ny - 1) { inside = [Int(y) * nx + Int(x)] }
        }
        return inside
    }

    func contains(_ x: Double, _ y: Double) -> Bool {
        let dx = x - centreX, dy = y - centreY
        switch shape {
        case .box: return abs(dx) <= halfWidth && abs(dy) <= halfHeight
        case .ellipse:
            // No width or no height: a line, or a point.
            guard halfWidth > 0, halfHeight > 0 else { return abs(dx) <= halfWidth && abs(dy) <= halfHeight }
            return (dx * dx) / (halfWidth * halfWidth) + (dy * dy) / (halfHeight * halfHeight) <= 1
        }
    }
}

/// A region's spectrum: in each channel, the mean of its spaxels' values,
/// blanked (NaN) and infinite ones left out — the cube's own unit, as DS9's and CARTA's
/// region profiles give by default. A sum of Jy/beam is no flux: that
/// measurement is an analysis's (plan 55, `cube_region_spectrum`).
public struct CubeRegionSpectrum: Sendable, Equatable {
    public let values: [Float]
    /// How many spaxels the region holds.
    public let spaxels: Int
}

extension CubeModel {
    /// `region`'s mean spectrum — cubes in memory only, as a spaxel's is (a
    /// streamed cube would be read whole); nil then, or when the region
    /// holds no spaxel.
    public func meanSpectrum(in region: CubeRegion) -> CubeRegionSpectrum? {
        guard let cube = inMemory else { return nil }
        let (nx, ny, nz) = dimensions
        let spaxels = region.spaxels(nx: nx, ny: ny)
        guard !spaxels.isEmpty else { return nil }
        let stride = nx * ny
        var values = [Float](repeating: .nan, count: nz)
        for z in 0..<nz {
            let base = z * stride
            var sum = 0.0, count = 0
            for index in spaxels {
                let value = cube[base + index]
                if value.isFinite { sum += Double(value); count += 1 }
            }
            if count > 0 { values[z] = Float(sum / Double(count)) }
        }
        return CubeRegionSpectrum(values: values, spaxels: spaxels.count)
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Moment 0 — each spaxel's sum over the channels, times the channel width —
/// for "did the line show up" (plan 47 5.5). Built a plane at a time, so
/// memory stays at one plane and the sum.
struct CubeMoment0: Sendable {
    /// NaN until a spaxel has a finite value. Double: thousands of channels
    /// summed in Float drift.
    private(set) var sum: [Double]
    private(set) var planes = 0

    init(spaxels: Int) {
        sum = [Double](repeating: .nan, count: spaxels)
    }

    /// Adds a channel; its blank (NaN) spaxels add nothing.
    mutating func add(_ plane: [Float]) {
        precondition(plane.count == sum.count, "a plane of the cube")
        for index in plane.indices where plane[index].isFinite {
            let value = Double(plane[index])
            sum[index] = sum[index].isNaN ? value : sum[index] + value
        }
        planes += 1
    }

    /// The map: a spaxel blank in every channel stays blank. `channelWidth` is
    /// the spectral axis's step (CDELT3), its sign dropped; 1 when unknown.
    func map(channelWidth: Double = 1) -> [Float] {
        let width = channelWidth.isFinite && channelWidth != 0 ? abs(channelWidth) : 1
        return sum.map { Float($0 * width) }
    }

    /// The map of a cube's `channels`, read a plane at a time, off the main
    /// thread. Stops when its task is cancelled; a plane that cannot be read,
    /// or is not the cube's size, is thrown.
    static func map(channels: Int, spaxels: Int, channelWidth: Double,
                    plane: @Sendable (Int) async throws -> [Float],
                    progress: @MainActor @Sendable (Double) -> Void) async throws -> [Float] {
        var moment = CubeMoment0(spaxels: spaxels)
        for channel in 0..<channels {
            try Task.checkCancellation()
            let values = try await plane(channel)
            guard values.count == spaxels else { throw CocoaError(.fileReadCorruptFile) }
            moment.add(values)
            if channel % 8 == 0 { await progress(Double(channel + 1) / Double(channels)) }
        }
        return moment.map(channelWidth: channelWidth)
    }
}

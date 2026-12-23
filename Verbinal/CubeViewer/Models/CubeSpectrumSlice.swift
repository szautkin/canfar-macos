// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Part of a spectrum, binned: channels `first…last`, `bin` at a time, each
/// value the mean of its bin's measured channels, placed at the mean of
/// their spectral values.
///
/// A whole NIRSpec spectrum came back as 3610 bare values — about 60 KB,
/// with no wavelength and no unit (QA M13).
struct CubeSpectrumSlice: Equatable {
    /// Values returned at most; a longer slice is cut short and says so.
    static let maxValues = 8192
    /// A channel profile's values by default, at most: 3,610 channels came
    /// back as 111 KB (plan 30 P).
    static let profilePoints = 500

    /// The bin that brings `first…last` (the whole spectrum by default) to
    /// at most `points` values.
    static func bin(toAtMost points: Int, count: Int, first: Int?, last: Int?) -> Int {
        // Held to the spectrum: a range outside it is `make`'s to refuse, and
        // any Int an assistant sends must not overflow here.
        let top = max(count - 1, 0)
        let from = min(max(first ?? 0, 0), top), to = min(max(last ?? top, from), top)
        let points = max(points, 1)
        return max(1, (to - from + points) / points)
    }

    let first: Int
    let last: Int
    let bin: Int
    /// Mean of each bin's measured channels; nil where all were blank.
    let values: [Double?]
    /// Each value's place on the spectral axis; nil without a spectral WCS.
    let axis: [Double]?
    /// Indices into `values` whose bins were all blank.
    let blanked: [Int]
    let truncated: Bool

    /// Nil, with why, when the range or bin is not one the spectrum has.
    static func make(_ spectrum: [Float], first: Int?, last: Int?, bin: Int?,
                     axisValue: ((Int) -> Double)?) -> Result<CubeSpectrumSlice, RangeProblem> {
        let count = spectrum.count
        if let problem = problem(count: count, first: first, last: last, bin: bin) { return .failure(problem) }
        let first = first ?? 0, last = last ?? count - 1, bin = bin ?? 1

        var values: [Double?] = [], axis: [Double] = [], blanked: [Int] = []
        let expected = min((last - first) / bin + 1, maxValues)
        values.reserveCapacity(expected)
        if axisValue != nil { axis.reserveCapacity(expected) }
        var start = first
        while start <= last, values.count < maxValues {
            // Not `start + bin - 1`: a huge bin would overflow.
            let end = start + min(bin - 1, last - start)
            var sum = 0.0, measured = 0, places = 0.0
            for channel in start...end {
                if spectrum[channel].isFinite { sum += Double(spectrum[channel]); measured += 1 }
                if let axisValue { places += axisValue(channel) }
            }
            if measured == 0 { blanked.append(values.count) }
            values.append(measured == 0 ? nil : sum / Double(measured))
            if axisValue != nil { axis.append(places / Double(end - start + 1)) }
            start = end + 1
        }
        return .success(CubeSpectrumSlice(first: first, last: last, bin: bin, values: values,
                                          axis: axisValue == nil ? nil : axis, blanked: blanked,
                                          truncated: start <= last))
    }

    /// Why a spectrum of `count` channels has no such range or bin; nil when it has.
    static func problem(count: Int, first: Int?, last: Int?, bin: Int?) -> RangeProblem? {
        guard count > 0 else { return .init("the spectrum is empty") }
        let first = first ?? 0, last = last ?? count - 1, bin = bin ?? 1
        guard (0..<count).contains(first), (0..<count).contains(last), first <= last else {
            return .init("channels must be 0…\(count - 1) with firstChannel ≤ lastChannel; got \(first)…\(last)")
        }
        return bin >= 1 ? nil : .init("bin must be 1 or more; got \(bin)")
    }

    struct RangeProblem: Error, Equatable {
        let message: String
        init(_ message: String) { self.message = message }
    }
}

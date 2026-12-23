// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Is it right? — what the FITS viewer's Verify tab checks (plan 47 4.3), from
/// the file's own bytes and values; nothing here changes them.
enum FITSVerify {
    // MARK: - Whole

    enum Integrity: Equatable, Sendable {
        /// DATASUM and CHECKSUM both match the bytes.
        case intact
        /// The HDU carries only DATASUM, and it matches.
        case dataIntact
        /// The HDU carries only CHECKSUM, and it matches.
        case sumIntact
        /// What does not match.
        case damaged(String)
        /// The HDU carries neither.
        case noChecksum
        /// Not checked here, and why.
        case notChecked(String)
    }

    /// Checks an HDU's DATASUM (its data's ones' complement sum) and
    /// CHECKSUM (the whole HDU sums to all ones), from `bytes`, the file.
    static func integrity(of hdu: FITSHDUnit, headerStart: Int, in bytes: Data) -> Integrity {
        let header = hdu.header
        guard hdu.compression == nil else {
            return .notChecked(String(localized: "A tile-compressed image's checksums are on its table."))
        }
        let datasum = header.string("DATASUM").flatMap { UInt32($0.trimmingCharacters(in: .whitespaces)) }
        let hasChecksum = header.contains("CHECKSUM")
        if header.contains("DATASUM"), datasum == nil {
            return .notChecked(String(localized: "DATASUM is not a number."))
        }
        guard datasum != nil || hasChecksum else { return .noChecksum }
        let dataEnd = hdu.dataOffset + hdu.dataLength
        guard headerStart >= 0, headerStart <= hdu.dataOffset, dataEnd <= bytes.count else {
            return .notChecked(String(localized: "The file is shorter than its headers say."))
        }
        // The padding is zeros: it adds nothing to a sum.
        // Slices, not copies: the file is mapped, and an HDU can be larger than memory should hold.
        let dataSum = FITSChecksum.sum(bytes[hdu.dataOffset..<dataEnd])
        if let datasum, datasum != dataSum {
            return .damaged(String(localized: "DATASUM is \(String(datasum)), the data sum to \(String(dataSum))."))
        }
        if hasChecksum {
            let headerSum = FITSChecksum.sum(bytes[headerStart..<hdu.dataOffset])
            if FITSChecksum.add(headerSum, dataSum) != 0xFFFF_FFFF {
                return .damaged(String(localized: "CHECKSUM does not match the HDU."))
            }
        }
        guard datasum != nil else { return .sumIntact }
        return hasChecksum ? .intact : .dataIntact
    }

    // MARK: - Values

    struct Stats: Equatable, Sendable {
        var count = 0
        /// Not a number: blank pixels.
        var blank = 0
        var min: Float = .nan
        var max: Float = .nan
        var mean: Double = .nan
        var sigma: Double = .nan
        var median: Float = .nan
        /// The median came from an even sample of the pixels, not all of them.
        var medianSampled = false
        /// Pixels at or above SATURATE, when the header gives it.
        var saturated: Int?
    }

    /// A median from at most this many pixels.
    static let medianSample = 1_000_000

    static func stats(_ pixels: [Float], saturate: Float? = nil) -> Stats {
        var stats = Stats(count: pixels.count)
        var lo = Float.infinity, hi = -Float.infinity
        // Welford's running mean and spread: a sum of squares loses the spread
        // of values far from zero.
        var mean = 0.0, spread = 0.0, finite = 0, saturated = 0
        for value in pixels {
            guard value.isFinite else { stats.blank += 1; continue }
            finite += 1
            if value < lo { lo = value }
            if value > hi { hi = value }
            let double = Double(value)
            let delta = double - mean
            mean += delta / Double(finite)
            spread += delta * (double - mean)
            if let saturate, value >= saturate { saturated += 1 }
        }
        guard finite > 0 else { return stats }
        stats.min = lo
        stats.max = hi
        stats.mean = mean
        stats.sigma = (spread / Double(finite)).squareRoot()
        stats.saturated = saturate == nil ? nil : saturated
        let sample = evenSample(pixels, limit: medianSample).sorted()
        stats.median = sample.isEmpty ? .nan : sample[sample.count / 2]
        stats.medianSampled = pixels.count > medianSample
        return stats
    }

    /// The cuts that keep the middle `kept` share of the values (0.995: a
    /// quarter percent clipped at each end), from an even sample.
    static func percentileCut(_ pixels: [Float], kept: Double) -> (min: Float, max: Float)? {
        let sample = evenSample(pixels, limit: medianSample).sorted()
        guard sample.count > 1 else { return nil }
        let clip = (1 - kept) / 2
        let lo = sample[Int(Double(sample.count - 1) * clip)]
        let hi = sample[Int(Double(sample.count - 1) * (1 - clip))]
        return lo < hi ? (lo, hi) : nil
    }

    /// How many values fall in each of `bins` equal steps from `lo` to `hi`,
    /// from an even sample.
    static func histogram(_ pixels: [Float], lo: Float, hi: Float, bins: Int) -> [Int] {
        guard bins > 0, hi > lo, lo.isFinite, hi.isFinite else { return [] }
        var counts = [Int](repeating: 0, count: bins)
        // In Double: the span of two Floats can be past Float's range.
        let scale = Double(bins) / (Double(hi) - Double(lo))
        for value in evenSample(pixels, limit: medianSample) where value >= lo && value <= hi {
            counts[Swift.min(bins - 1, Int((Double(value) - Double(lo)) * scale))] += 1
        }
        return counts
    }

    /// Finite values, every n-th, at most `limit` of them.
    static func evenSample(_ pixels: [Float], limit: Int) -> [Float] {
        let limit = Swift.max(1, limit)
        // Rounded up, so there are never more than `limit`.
        let step = Swift.max(1, (pixels.count + limit - 1) / limit)
        var sample: [Float] = []
        sample.reserveCapacity(Swift.min(pixels.count, limit))
        var index = 0
        while index < pixels.count {
            let value = pixels[index]
            if value.isFinite { sample.append(value) }
            index += step
        }
        return sample
    }
}

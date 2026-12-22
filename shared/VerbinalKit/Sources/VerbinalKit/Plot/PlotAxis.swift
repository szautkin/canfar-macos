// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// An axis's ticks and how they read: steps of 1, 2 or 5 × 10ⁿ, about as
/// many as asked for, and very small or large values written in a power of
/// ten named once (flux in units of 10⁻¹⁵) — the FITS viewer's
/// `SpectrumAxis` rule, kept here for every plot (plan 55 tier 1.2).
public struct PlotAxis: Sendable, Equatable {
    public let ticks: [Double]
    public let step: Double
    /// The power of ten the labels are written in; 0 when they read as they are.
    public let exponent: Int
    /// Decimals each label needs at this step.
    public let decimals: Int

    public init(range: ClosedRange<Double>, approximately count: Int) {
        let span = range.upperBound - range.lowerBound
        let largest = max(abs(range.lowerBound), abs(range.upperBound))
        exponent = Self.exponent(forLargest: largest)
        // A span at the very bottom of what a Double holds has no steps to count.
        guard span > Self.smallest, span.isFinite, count > 0 else {
            ticks = range.lowerBound.isFinite ? [range.lowerBound] : []
            step = 0
            decimals = 0
            return
        }
        let rough = span / Double(count)
        let power = pow(10, (log10(rough)).rounded(.down))
        let fraction = rough / power
        // The nearest of 1, 2 or 5 (Heckbert's nice numbers), not the next above:
        // asked for about six, 0.3…0.92 gets 0.1, not 0.2's three ticks.
        let nice: Double = fraction < 1.5 ? 1 : fraction < 3 ? 2 : fraction < 7 ? 5 : 10
        step = nice * power
        // The same tolerance at both ends: 0.28 / 0.01 is a hair over 28.
        let first = (range.lowerBound / step - 1e-9).rounded(.up) * step
        var values: [Double] = []
        var value = first
        while value <= range.upperBound + step * 1e-9, values.count < 1000 {
            values.append(abs(value) < step * 1e-9 ? 0 : value)
            value = first + Double(values.count) * step
        }
        ticks = values
        let scaledStep = step / pow(10, Double(exponent))
        decimals = max(0, -Int((log10(scaledStep) + 1e-9).rounded(.down)))
    }

    /// Spans and values under this are nothing to an axis.
    private static let smallest = 1e-300

    /// The power of ten to write values in: 0 when the largest reads well as it is.
    public static func exponent(forLargest largest: Double) -> Int {
        guard largest.isFinite, largest > 0 else { return 0 }
        let power = Int(log10(max(largest, smallest)).rounded(.down))
        return (-2...4).contains(power) ? 0 : power
    }

    /// −15 → "⁻¹⁵".
    public static func superscript(_ value: Int) -> String {
        let digits: [Character: Character] = ["0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶",
                                              "7": "⁷", "8": "⁸", "9": "⁹", "-": "⁻"]
        return String(String(value).map { digits[$0] ?? $0 })
    }

    /// A tick's label, in the axis's power of ten.
    public func label(_ value: Double) -> String {
        var scaled = value / pow(10, Double(exponent))
        // What rounds to zero is written as zero, not "-0.0".
        if abs(scaled) < 0.5 * pow(10, -Double(decimals)) { scaled = 0 }
        return String(format: "%.\(decimals)f", scaled)
    }

    /// "Flux (10⁻¹⁵ erg s⁻¹ cm⁻² Å⁻¹)".
    public func title(_ name: String, unit: String?) -> String {
        let scale = exponent == 0 ? nil : "10" + Self.superscript(exponent)
        let inside = [scale, unit].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        return inside.isEmpty ? name : "\(name) (\(inside))"
    }
}

/// The flux range a plot shows when the person has not set one: the
/// columns' extremes between low and high percentiles, with a margin — a
/// cosmic ray or a dead pixel does not flatten the spectrum (plan 55).
public enum PlotRange {
    /// The flux range where a spectrum has signal (plan 59 3.3, U10): a
    /// segment — an echelle order — whose signal-to-noise is under 10, or
    /// under a third of the typical segment's when all are faint, is left
    /// out; then the robust range of what is left. A segment's S/N is its
    /// median |flux| / σ where `uncertainties` give σ, else its flux over
    /// its scatter from one point to the next — not its spread about its
    /// median: Betelgeuse's deep bands widen an order's spread as much as
    /// noise does, and its bluest orders, all noise, set the range to
    /// −0.6…1.7 (seen live, 2026-11-12). A floor of 10, not a share of the
    /// typical, so that a bright blue end never hides a faint red one. S/N is
    /// judged from at most about `sample` points in all, evenly taken, so a
    /// drag stays quick. Nil when nothing is finite.
    public static func signal(segments: [[Double]], uncertainties: [[Double]]? = nil, sample: Int = 24_000,
                              percentiles: ClosedRange<Double> = 0.5...99.5, margin: Double = 0.06) -> ClosedRange<Double>? {
        let total = segments.reduce(0) { $0 + $1.count }
        guard total > 0 else { return nil }
        let stride = max(1, total / max(1, sample))
        var kept = Array(segments.indices)
        if segments.filter({ !$0.isEmpty }).count >= 3 {
            let ratios = segments.indices.map { index in
                signalToNoise(segments[index], uncertainties.flatMap { index < $0.count ? $0[index] : nil }, stride: stride)
            }
            let known = ratios.compactMap { $0 }
            if !known.isEmpty {
                let floor = Swift.min(fewestSignalToNoise, median(known) / 3)
                kept = segments.indices.filter { index in
                    if let ratio = ratios[index] { return ratio >= floor }
                    // Too few points to tell. A short stretch in view stays; an order that is mostly
                    // nothing, a dead one with a spike or two, does not.
                    let finite = segments[index].reduce(0) { $1.isFinite ? $0 + 1 : $0 }
                    return finite * 2 >= segments[index].count
                }
            }
        }
        // The kept segments' points where they are signal, at full resolution: their extremes, so a line a few
        // pixels wide is in the range to its core (plan 65: a core at 0.37 fell under the axis the percentiles
        // gave) — less the points whose σ is far above their segment's (an order's noisy ends) and a pixel that
        // stands alone (a cosmic ray, a bad pixel).
        var low = Double.infinity, high = -Double.infinity
        for index in kept {
            forEachSignalPoint(segments[index], uncertainties.flatMap { index < $0.count ? $0[index] : nil }) { value in
                low = Swift.min(low, value)
                high = Swift.max(high, value)
            }
        }
        if low <= high {
            return padded(low, high, margin: margin)
        }
        let values = kept.flatMap { index in
            Swift.stride(from: 0, to: segments[index].count, by: stride).map { segments[index][$0] }.filter(\.isFinite)
        }
        guard !values.isEmpty else { return nil }
        return robust(sortedLows: values.sorted(), sortedHighs: nil, percentiles: percentiles, margin: margin)
    }

    private static let neighbours = [-2, -1, 1, 2]

    /// Gives `body` a segment's values that are signal: finite; with a σ — where
    /// the segment has any — that is a positive number no more than `noisiest`
    /// times the segment's median σ; and not a pixel alone, far from its four
    /// neighbours for how far they are from each other. No allocation a point:
    /// it runs over every point while the person drags.
    static func forEachSignalPoint(_ flux: [Double], _ sigma: [Double]?, noisiest: Double = 3, alone: Double = 5,
                                   _ body: (Double) -> Void) {
        let finiteSigma = sigma.flatMap { $0.count == flux.count ? $0 : nil }
        let typical = finiteSigma.map { values in values.filter { $0.isFinite && $0 > 0 } }.flatMap { $0.isEmpty ? nil : median($0) }
        // What flat neighbours are told apart by without a σ: the data's own step. Found when first needed.
        var step: Double?
        for index in flux.indices {
            let value = flux[index]
            guard value.isFinite else { continue }
            if let typical, let s = finiteSigma?[index], !(s.isFinite && s > 0 && s <= noisiest * typical) { continue }
            // The finite neighbours, kept in order.
            var near = SIMD4<Double>()
            var count = 0
            for other in Self.neighbours where flux.indices.contains(index + other) {
                let neighbour = flux[index + other]
                guard neighbour.isFinite else { continue }
                var slot = count
                while slot > 0, near[slot - 1] > neighbour {
                    near[slot] = near[slot - 1]
                    slot -= 1
                }
                near[slot] = neighbour
                count += 1
            }
            if count >= 3 {
                var spread = near[count - 1] - near[0]
                if spread == 0 {
                    if let typical {
                        spread = typical
                    } else {
                        if step == nil { step = smallestStep(flux) }
                        spread = step ?? 0
                    }
                }
                if abs(value - near[count / 2]) > alone * spread { continue }
            }
            body(value)
        }
    }

    /// The smallest difference between one point and the next that is not nothing.
    private static func smallestStep(_ flux: [Double]) -> Double {
        var smallest = Double.infinity
        for (a, b) in zip(flux, flux.dropFirst()) {
            let difference = abs(b - a)
            if difference > 0, difference < smallest { smallest = difference }
        }
        return smallest.isFinite ? smallest : 0
    }

    /// `low…high` with `margin` of its height on each side; a flat one opened a little.
    static func padded(_ low: Double, _ high: Double, margin: Double) -> ClosedRange<Double> {
        let most = Double.greatestFiniteMagnitude
        var (low, high) = (low, high)
        if high <= low {
            // Not (high + low) / 2, which can overflow.
            let mid = low + (high - low) / 2, half = max(abs(mid) * 0.05, 1e-30)
            low = mid - half
            high = Swift.min(mid + half, most)
        }
        // Halved and doubled, so that no difference of finite values overflows.
        let pad = (high / 2 - low / 2) * max(0, margin) * 2
        return Swift.max(low - pad, -most)...Swift.min(high + pad, most)
    }

    /// The S/N under which a segment is noise, not signal, for the range.
    static let fewestSignalToNoise = 10.0

    /// A segment's signal-to-noise: the median |flux| / σ over every
    /// `stride`-th point that has a σ; without one, |median flux| over its
    /// point-to-point scatter, 1.4826 × median |Δflux| / √2, from at most
    /// eight runs of 256 points along it — its ends as well as its middle,
    /// where an order's noise is. Nil with too few points to tell.
    static func signalToNoise(_ flux: [Double], _ sigma: [Double]?, stride: Int) -> Double? {
        if let sigma, sigma.count == flux.count {
            let ratios = Swift.stride(from: 0, to: flux.count, by: stride).compactMap { index -> Double? in
                let value = flux[index], error = sigma[index]
                return value.isFinite && error.isFinite && error > 0 ? abs(value) / error : nil
            }
            if ratios.count >= 8 { return median(ratios) }
        }
        let runs = flux.count <= 8 * 256 ? [flux[...]]
            : (0..<8).map { run -> ArraySlice<Double> in
                let start = run * (flux.count - 256) / 7
                return flux[start..<(start + 256)]
            }
        var steps: [Double] = [], values: [Double] = []
        for run in runs {
            values += run.filter(\.isFinite)
            // Only points that are next to each other: across a gap the flux has moved on.
            steps += zip(run.dropFirst(), run).compactMap { next, point in
                next.isFinite && point.isFinite ? abs(next - point) : nil
            }
        }
        guard steps.count >= 8 else { return nil }
        let noise = 1.4826 * median(steps) / 2.0.squareRoot()
        return noise > 0 ? abs(median(values)) / noise : .infinity
    }

    private static func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        return sorted[sorted.count / 2]
    }

    public static func robust(lows: [Double], highs: [Double], percentiles: ClosedRange<Double> = 0.5...99.5,
                              margin: Double = 0.06) -> ClosedRange<Double>? {
        robust(sortedLows: lows.filter(\.isFinite).sorted(), sortedHighs: highs.filter(\.isFinite).sorted(),
               percentiles: percentiles, margin: margin)
    }

    /// `robust` of values already finite and in order; no `sortedHighs`: the lows are both.
    private static func robust(sortedLows lo: [Double], sortedHighs: [Double]?, percentiles: ClosedRange<Double>,
                               margin: Double) -> ClosedRange<Double>? {
        let hi = sortedHighs ?? lo
        guard !lo.isEmpty, !hi.isEmpty else { return nil }
        func at(_ values: [Double], _ percent: Double) -> Double {
            values[min(values.count - 1, max(0, Int((percent / 100 * Double(values.count - 1)).rounded())))]
        }
        return padded(at(lo, percentiles.lowerBound), at(hi, percentiles.upperBound), margin: margin)
    }
}

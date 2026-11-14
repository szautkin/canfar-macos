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
        guard span > 0, span.isFinite, count > 0 else {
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
        let first = (range.lowerBound / step).rounded(.up) * step
        var values: [Double] = []
        var value = first
        while value <= range.upperBound + step * 1e-9, values.count < 1000 {
            values.append(abs(value) < step * 1e-9 ? 0 : value)
            value = first + Double(values.count) * step
        }
        ticks = values
        let scaledStep = step / pow(10, Double(exponent))
        decimals = max(0, -Int(log10(scaledStep).rounded(.down)))
    }

    /// The power of ten to write values in: 0 when the largest reads well as it is.
    public static func exponent(forLargest largest: Double) -> Int {
        guard largest.isFinite, largest > 0 else { return 0 }
        let power = Int(log10(largest).rounded(.down))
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
        let scaled = value / pow(10, Double(exponent))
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
    /// typical, so that a bright blue end never hides a faint red one. At most
    /// `sample` points in all enter the range, evenly taken, so a drag stays
    /// quick. Nil when nothing is finite.
    public static func signal(segments: [[Double]], uncertainties: [[Double]]? = nil, sample: Int = 24_000,
                              percentiles: ClosedRange<Double> = 0.5...99.5, margin: Double = 0.06) -> ClosedRange<Double>? {
        let total = segments.reduce(0) { $0 + $1.count }
        guard total > 0 else { return nil }
        let stride = max(1, total / sample)
        var kept = Array(segments.indices)
        if segments.filter({ !$0.isEmpty }).count >= 3 {
            let ratios = segments.indices.map { index in
                signalToNoise(segments[index], uncertainties.flatMap { index < $0.count ? $0[index] : nil }, stride: stride)
            }
            let known = ratios.compactMap { $0 }
            if !known.isEmpty {
                let floor = Swift.min(fewestSignalToNoise, median(known) / 3)
                kept = segments.indices.filter { (ratios[$0] ?? .infinity) >= floor }
            }
        }
        // The kept segments' points where they are signal, at full resolution: their extremes, so a line a few
        // pixels wide is in the range to its core (plan 65: a core at 0.37 fell under the axis the percentiles
        // gave) — less the points whose σ is far above their segment's (an order's noisy ends) and a pixel that
        // stands alone (a cosmic ray, a bad pixel).
        let signal = kept.flatMap { index in
            signalPoints(segments[index], uncertainties.flatMap { index < $0.count ? $0[index] : nil })
        }
        if let low = signal.min(), let high = signal.max() {
            return padded(low, high, margin: margin)
        }
        let values = kept.flatMap { index in
            Swift.stride(from: 0, to: segments[index].count, by: stride).map { segments[index][$0] }.filter(\.isFinite)
        }
        guard !values.isEmpty else { return nil }
        return robust(lows: values, highs: values, percentiles: percentiles, margin: margin)
    }

    /// A segment's values that are signal: finite; with a σ no more than
    /// `noisiest` times the segment's median σ; and not a pixel alone, far
    /// from its four neighbours for how far they are from each other.
    static func signalPoints(_ flux: [Double], _ sigma: [Double]?, noisiest: Double = 3, alone: Double = 5) -> [Double] {
        let finiteSigma = sigma.flatMap { $0.count == flux.count ? $0 : nil }
        let typical = finiteSigma.map { values in values.filter { $0.isFinite && $0 > 0 } }.flatMap { $0.isEmpty ? nil : median($0) }
        return flux.indices.compactMap { index -> Double? in
            let value = flux[index]
            guard value.isFinite else { return nil }
            if let typical, let s = finiteSigma?[index], s.isFinite, s > noisiest * typical { return nil }
            let neighbours = [index - 2, index - 1, index + 1, index + 2]
                .filter { flux.indices.contains($0) }.map { flux[$0] }.filter(\.isFinite)
            guard neighbours.count >= 3, let lowest = neighbours.min(), let highest = neighbours.max() else { return value }
            return abs(value - median(neighbours)) > alone * (highest - lowest) ? nil : value
        }
    }

    /// `low…high` with `margin` of its height on each side; a flat one opened a little.
    static func padded(_ low: Double, _ high: Double, margin: Double) -> ClosedRange<Double> {
        var (low, high) = (low, high)
        if high <= low { let mid = (high + low) / 2, half = max(abs(mid) * 0.05, 1e-30); low = mid - half; high = mid + half }
        let pad = (high - low) * margin
        return (low - pad)...(high + pad)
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
            let finite = run.filter(\.isFinite)
            values += finite
            steps += zip(finite.dropFirst(), finite).map { abs($0 - $1) }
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
        let lo = lows.filter(\.isFinite).sorted(), hi = highs.filter(\.isFinite).sorted()
        guard !lo.isEmpty, !hi.isEmpty else { return nil }
        func at(_ values: [Double], _ percent: Double) -> Double {
            values[min(values.count - 1, max(0, Int((percent / 100 * Double(values.count - 1)).rounded())))]
        }
        return padded(at(lo, percentiles.lowerBound), at(hi, percentiles.upperBound), margin: margin)
    }
}

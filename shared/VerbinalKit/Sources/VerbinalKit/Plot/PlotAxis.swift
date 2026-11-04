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
    public static func robust(lows: [Double], highs: [Double], percentiles: ClosedRange<Double> = 0.5...99.5,
                              margin: Double = 0.06) -> ClosedRange<Double>? {
        let lo = lows.filter(\.isFinite).sorted(), hi = highs.filter(\.isFinite).sorted()
        guard !lo.isEmpty, !hi.isEmpty else { return nil }
        func at(_ values: [Double], _ percent: Double) -> Double {
            values[min(values.count - 1, max(0, Int((percent / 100 * Double(values.count - 1)).rounded())))]
        }
        var low = at(lo, percentiles.lowerBound), high = at(hi, percentiles.upperBound)
        if high <= low { let mid = (high + low) / 2, half = max(abs(mid) * 0.05, 1e-30); low = mid - half; high = mid + half }
        let pad = (high - low) * margin
        return (low - pad)...(high + pad)
    }
}

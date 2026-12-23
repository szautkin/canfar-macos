// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A run's values on a velocity axis (plan 65): what a radio astronomer
/// reports — a line's centre as a velocity, its FWHM as a velocity width, its
/// flux ∫T dν as ∫T dv. A run keeps its values in the data's unit; these are
/// said beside them while the axis shows a velocity.
public enum VelocityValues {
    public enum Kind: Sendable, Equatable {
        /// A place on the axis: a velocity.
        case position
        /// An interval of it — a width, a σ, a line flux's spectral factor —
        /// taken through dv/dx where it is.
        case interval
    }

    /// `value` (± `sigma`) of `unit` as `kind` on the velocity axis
    /// `velocity`; an interval at `at` (in `unit`). Nil when it cannot be
    /// placed: an interval with no place, or a value off the axis. A σ that
    /// is no spread is dropped.
    public static func converted(_ value: Double, sigma: Double?, as kind: Kind, at: Double?,
                                 from unit: SpectralUnit, to velocity: SpectralUnit) -> (value: Double, sigma: Double?)? {
        guard value.isFinite else { return nil }
        let sigma = sigma.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        switch kind {
        case .position:
            guard let v = SpectralUnit.convert(value, from: unit, to: velocity) else { return nil }
            let slope = sigma == nil ? nil : derivative(at: value, from: unit, to: velocity)
            return (v, sigma.flatMap { s in slope.map { abs($0) * s } })
        case .interval:
            guard let at, let slope = derivative(at: at, from: unit, to: velocity) else { return nil }
            return (abs(slope) * value, sigma.map { abs(slope) * $0 })
        }
    }

    /// dv/dx at `x`: km/s per one of `unit`, by central difference.
    static func derivative(at x: Double, from unit: SpectralUnit, to velocity: SpectralUnit) -> Double? {
        if unit == velocity { return 1 }
        // A step of 10⁻⁵ of x: exact for the radio convention's straight line, and rounding stays far below a part in 10⁹.
        // From a velocity axis, whose x may be 0, 1 km/s: a smaller one is lost in rounding the wavelength it stands for.
        let h = unit.dimension == .velocity ? 1 : max(abs(x), 1e-30) * 1e-5
        guard let a = SpectralUnit.convert(x - h, from: unit, to: velocity),
              let b = SpectralUnit.convert(x + h, from: unit, to: velocity) else { return nil }
        let slope = (b - a) / (2 * h)
        return slope.isFinite ? slope : nil
    }
}

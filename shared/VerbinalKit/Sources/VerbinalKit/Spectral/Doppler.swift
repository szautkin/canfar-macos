// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O5 (NumbersOracleTests, SearchPairOracleTests): read docs/oracles.md before changing it.

import Foundation

/// The convention a line-of-sight velocity is written in (FITS Paper III:
/// VRAD, VOPT, VELO). The same observed wavelength is a different velocity
/// in each, by a lot at high speed.
public enum VelocityConvention: String, Sendable, Codable, CaseIterable {
    /// v = c (1 − ν/ν₀) = c (1 − λ₀/λ) — radio astronomy's (VRAD).
    case radio
    /// v = c (λ/λ₀ − 1) = cz — optical astronomy's (VOPT).
    case optical
    /// v = c (λ² − λ₀²)/(λ² + λ₀²) — the true speed (VELO).
    case relativistic

    /// The convention a FITS CTYPE names; nil when it names no velocity.
    public init?(ctype: String) {
        let t = ctype.uppercased()
        if t.hasPrefix("VRAD") { self = .radio } else if t.hasPrefix("VOPT") { self = .optical } else if t.hasPrefix("VELO") {
            self = .relativistic
        } else { return nil }
    }

    /// The convention a header's `DOPPLER` (or `VELDEF`) names: "radio",
    /// "optical", "relativistic", or their FITS spellings; nil for another.
    public init?(doppler: String) {
        let t = doppler.trimmingCharacters(in: .whitespaces).uppercased()
        if t.hasPrefix("RADI") || t.hasPrefix("VRAD") { self = .radio } else if t.hasPrefix("OPTI") || t.hasPrefix("VOPT") || t == "Z" {
            self = .optical
        } else if t.hasPrefix("RELA") || t.hasPrefix("VELO") { self = .relativistic } else { return nil }
    }
}

/// Velocities and redshifts from wavelengths, and back. Wavelengths in
/// metres (any length unit works if both are the same), velocities in m/s.
public enum Doppler {
    /// The velocity of a feature seen at `observed` whose rest wavelength is `rest`.
    public static func velocity(observed: Double, rest: Double, convention: VelocityConvention,
                                constants: PhysicalConstants = .codata2018) -> Double? {
        guard observed.isFinite, rest.isFinite, observed > 0, rest > 0 else { return nil }
        let c = constants.speedOfLight
        switch convention {
        case .radio: return c * (1 - rest / observed)
        case .optical: return c * (observed / rest - 1)
        case .relativistic:
            // (λ² − λ₀²)/(λ² + λ₀²) by q = λ/λ₀, so no length unit overflows a square;
            // q − 1 as (λ − λ₀)/λ₀ keeps a small speed's digits.
            let q = observed / rest
            guard q < 1e150 else { return c }
            return c * ((observed - rest) / rest) * (q + 1) / (q * q + 1)
        }
    }

    /// Where a feature of rest wavelength `rest`, moving at `velocity`, is seen.
    public static func wavelength(velocity: Double, rest: Double, convention: VelocityConvention,
                                  constants: PhysicalConstants = .codata2018) -> Double? {
        guard velocity.isFinite, rest.isFinite, rest > 0 else { return nil }
        let beta = velocity / constants.speedOfLight
        let metres: Double? = switch convention {
        case .radio: beta < 1 ? rest / (1 - beta) : nil
        case .optical: beta > -1 ? rest * (1 + beta) : nil
        case .relativistic: abs(beta) < 1 ? rest * ((1 + beta) / (1 - beta)).squareRoot() : nil
        }
        return metres.flatMap { $0.isFinite ? $0 : nil }
    }

    /// z of a feature seen at `observed`, rest at `rest`.
    public static func redshift(observed: Double, rest: Double) -> Double? {
        guard observed.isFinite, rest.isFinite, observed > 0, rest > 0 else { return nil }
        return observed / rest - 1
    }

    /// Where a feature of rest wavelength `rest` is seen at redshift `z`.
    public static func observed(rest: Double, redshift z: Double) -> Double? {
        guard rest.isFinite, z.isFinite, rest > 0, z > -1 else { return nil }
        return rest * (1 + z)
    }
}

/// Wavelengths in air and in vacuum — the IAU standard (Morton 2000,
/// ApJS 130, 403) and its inverse as VALD gives it (N. Piskunov). Below
/// 2000 Å air and vacuum are taken to be the same, as both do.
public enum AirVacuum {
    /// The shortest wavelength (metres) the formulas are for.
    public static let lowerLimit = 2000e-10

    /// The refractive index of standard air at vacuum wavelength `metres`.
    public static func refractiveIndex(vacuum metres: Double) -> Double {
        guard metres.isFinite, metres >= lowerLimit else { return 1 }
        let s2 = pow(1e4 / (metres * 1e10), 2)
        return 1 + 8.34254e-5 + 2.406147e-2 / (130 - s2) + 1.5998e-4 / (38.9 - s2)
    }

    public static func air(fromVacuum metres: Double) -> Double {
        guard metres >= lowerLimit else { return metres }
        return metres / refractiveIndex(vacuum: metres)
    }

    public static func vacuum(fromAir metres: Double) -> Double {
        guard metres >= lowerLimit else { return metres }
        let s2 = pow(1e4 / (metres * 1e10), 2)
        let n = 1 + 8.336624212083e-5 + 2.408926869968e-2 / (130.1065924522 - s2)
            + 1.599740894897e-4 / (38.92568793293 - s2)
        return metres * n
    }
}

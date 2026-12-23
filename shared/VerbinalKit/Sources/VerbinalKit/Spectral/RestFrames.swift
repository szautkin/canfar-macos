// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O5 (NumbersOracleTests, SearchPairOracleTests): read docs/oracles.md before changing it.

import Foundation

/// The standards of rest a velocity axis is offered in (plan 64).
public enum RestFrames {
    /// The kinematic local standard of rest: the Sun moves 20 km/s toward
    /// 18h, +30° (B1900), as astropy's LSRK and Starlink AST define it. The
    /// apex in ICRS as astropy 8.0.1 precesses it — and as its SpectralCoord's
    /// corrections, fitted over 32 directions, point (2026-11-13, CANFAR).
    static let lsrkApex = (rightAscension: 270.95939256958127, declination: 30.00467095334566)
    static let lsrkSpeed = 20_000.0

    /// What is added, in m/s, to a barycentric velocity of a source toward
    /// (`rightAscension`, `declination`), ICRS degrees, to say it in LSRK:
    /// the Sun's motion along the line of sight. A heliocentric velocity
    /// takes the same, to a few m/s.
    public static func lsrkCorrection(rightAscension: Double, declination: Double) -> Double {
        lsrkSpeed * dot(direction(rightAscension, declination), direction(lsrkApex.rightAscension, lsrkApex.declination))
    }

    private static func direction(_ ra: Double, _ dec: Double) -> (Double, Double, Double) {
        let a = ra * .pi / 180, d = dec * .pi / 180
        return (cos(d) * cos(a), cos(d) * sin(a), sin(d))
    }

    private static func dot(_ u: (Double, Double, Double), _ v: (Double, Double, Double)) -> Double {
        u.0 * v.0 + u.1 * v.1 + u.2 * v.2
    }
}

extension SpectralUnit {
    /// The velocity axes a spectrum can be shown on (plan 64): from the rest
    /// its file names, in the convention its observatory used first (else
    /// radio for a frequency axis, optical for a wavelength one), in the
    /// frame its axis is in and — when that is barycentric or heliocentric and
    /// its direction is known — in LSRK, the source's frame first when the
    /// file names it. None without a rest, or for wavelengths in air, which
    /// against a vacuum rest would be 82 km/s off. With `line` — one the
    /// person marked (plan 65) — its place is the rest, in the spectrum's own
    /// medium, so air spectra too.
    public static func velocityChoices(for spectrum: Spectrum1D, line: (name: String, metres: Double)? = nil) -> [SpectralUnit] {
        let o = spectrum.observation
        let c = PhysicalConstants.codata2018.speedOfLight
        guard spectrum.spectralUnit.dimension != .velocity else { return [] }
        func usable(_ metres: Double) -> Bool { metres.isFinite && metres > 0 }
        let rest: Double
        if let line, usable(line.metres) {
            rest = line.metres
        } else {
            let own = [o.restFrequency.map { c / $0 }, o.restWavelength].compactMap { $0 }.first(where: usable)
            guard spectrum.medium != .air, let own else { return [] }
            rest = own
        }
        let natural: VelocityConvention = spectrum.spectralUnit.dimension == .frequency ? .radio : .optical
        let first = o.velocityConvention.flatMap { $0 == .relativistic ? nil : $0 } ?? natural
        let conventions = [first] + [VelocityConvention.radio, .optical].filter { $0 != first }
        let fileFrame = o.frameCorrection?.frame ?? "observed"
        var frames: [(name: String, offset: Double)] = [(fileFrame, 0)]
        if ["barycentric", "heliocentric"].contains(fileFrame.lowercased()), let ra = o.rightAscension, let dec = o.declination,
           ra.isFinite, (-90...90).contains(dec) {
            let lsrk = (name: "LSRK", offset: RestFrames.lsrkCorrection(rightAscension: ra, declination: dec))
            if o.sourceFrame?.uppercased() == "LSRK" { frames.insert(lsrk, at: 0) } else { frames.append(lsrk) }
        }
        return conventions.flatMap { convention in
            frames.map { .velocity(.init(rest: rest, convention: convention, offset: $0.offset, frame: $0.name, line: line?.name)) }
        }
    }
}

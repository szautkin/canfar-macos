// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// A spectral axis as the person reads it — "Wavelength (Å)", "Velocity,
/// radio, LSRK (km/s)" — the one wording for the plot, the source's facts
/// and a run's figure (plan 64: three copies said the axis three times).
enum SpecAxisNames {
    /// What the axis measures: "Wavelength"; a velocity with its convention and frame.
    static func name(_ unit: SpectralUnit) -> String {
        switch unit.dimension {
        case .wavelength: String(localized: "Wavelength")
        case .frequency: String(localized: "Frequency")
        case .energy: String(localized: "Energy")
        case .wavenumber: String(localized: "Wavenumber")
        case .velocity:
            unit.velocity.map { String(localized: "Velocity, \(convention($0.convention)), \(frame($0.frame))") }
                ?? String(localized: "Velocity")
        }
    }

    /// The name and the unit: "Wavelength (Å)".
    static func title(_ unit: SpectralUnit) -> String {
        switch unit.dimension {
        case .wavelength: String(localized: "Wavelength (\(unit.label))")
        case .frequency: String(localized: "Frequency (\(unit.label))")
        case .energy: String(localized: "Energy (\(unit.label))")
        case .wavenumber: String(localized: "Wavenumber (\(unit.label))")
        case .velocity: String(localized: "\(name(unit)) (\(unit.label))")
        }
    }

    /// A velocity axis in the unit menu: "km/s — radio, LSRK".
    static func menuLabel(_ unit: SpectralUnit) -> String {
        guard let v = unit.velocity else { return unit.label }
        if let line = v.line {
            return String(localized: "\(unit.label) — \(convention(v.convention)), \(frame(v.frame)), from \(line)")
        }
        return String(localized: "\(unit.label) — \(convention(v.convention)), \(frame(v.frame))")
    }

    /// A velocity axis's reference, for a figure's legend: "radio, LSRK, from 230.538 GHz".
    static func reference(_ unit: SpectralUnit) -> String? {
        guard let v = unit.velocity else { return nil }
        let c = PhysicalConstants.codata2018.speedOfLight
        let f = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...9)).grouping(.never)
        let place = v.convention == .radio
            ? "\((c / v.rest / 1e9).formatted(f)) GHz"
            : "\((v.rest * 1e9).formatted(f)) nm"
        let rest = v.line.map { "\($0) (\(place))" } ?? place
        return String(localized: "\(convention(v.convention)), \(frame(v.frame)), from \(rest)")
    }

    static func convention(_ convention: VelocityConvention) -> String {
        switch convention {
        case .radio: String(localized: "radio")
        case .optical: String(localized: "optical")
        case .relativistic: String(localized: "relativistic")
        }
    }

    /// A frame by its name; LSRK and other acronyms as they are.
    static func frame(_ name: String) -> String {
        switch name.lowercased() {
        case "barycentric": String(localized: "barycentric")
        case "heliocentric": String(localized: "heliocentric")
        case "observed": String(localized: "as observed")
        default: name
        }
    }
}

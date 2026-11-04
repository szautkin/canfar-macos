// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A unit of a spectrum's flux axis, and how to turn one into another.
/// Fλ ↔ Fν ↔ νFν ↔ photons ↔ AB magnitudes need the wavelength the value
/// is at; relative fluxes and counts convert only by scale, within their kind.
public struct FluxUnit: Sendable, Hashable {
    public enum Kind: String, Sendable, Hashable, Codable {
        /// Fν — base W m⁻² Hz⁻¹.
        case perFrequency
        /// Fλ — base W m⁻² m⁻¹.
        case perWavelength
        /// νFν = λFλ — base W m⁻².
        case integrated
        /// Photon flux per wavelength — base photons s⁻¹ m⁻² m⁻¹.
        case photonsPerWavelength
        /// AB magnitudes.
        case abMagnitude
        /// Normalized, relative, arbitrary: no physical size.
        case relative
        /// Detector counts, a count rate, or any other unit: it converts only by its scale.
        case other
    }

    public let kind: Kind
    /// One of this unit in its kind's base (1 for a magnitude or relative).
    public let scale: Double
    /// Per steradian: a surface brightness, convertible only to another one.
    public let perSolidAngle: Bool
    /// What the person reads.
    public let label: String
    /// For `.other`: its dimensions, so like converts only to like.
    let otherDimensions: PhysicalUnit.Dimensions?

    public init(kind: Kind, scale: Double, perSolidAngle: Bool = false, label: String) {
        self.init(kind: kind, scale: scale, perSolidAngle: perSolidAngle, label: label, otherDimensions: nil)
    }

    init(kind: Kind, scale: Double, perSolidAngle: Bool, label: String, otherDimensions: PhysicalUnit.Dimensions?) {
        self.kind = kind
        self.scale = scale
        self.perSolidAngle = perSolidAngle
        self.label = label
        self.otherDimensions = otherDimensions
    }

    // Named units, in menu order.
    public static let fLambdaCGS = FluxUnit(kind: .perWavelength, scale: 1e7, label: "erg s⁻¹ cm⁻² Å⁻¹")
    public static let fLambdaSIMicron = FluxUnit(kind: .perWavelength, scale: 1e6, label: "W m⁻² µm⁻¹")
    public static let fNuCGS = FluxUnit(kind: .perFrequency, scale: 1e-3, label: "erg s⁻¹ cm⁻² Hz⁻¹")
    public static let jansky = FluxUnit(kind: .perFrequency, scale: 1e-26, label: "Jy")
    public static let milliJansky = FluxUnit(kind: .perFrequency, scale: 1e-29, label: "mJy")
    public static let microJansky = FluxUnit(kind: .perFrequency, scale: 1e-32, label: "µJy")
    public static let nuFnuCGS = FluxUnit(kind: .integrated, scale: 1e-3, label: "erg s⁻¹ cm⁻²")
    public static let nuFnuSI = FluxUnit(kind: .integrated, scale: 1, label: "W m⁻²")
    public static let photonsCGS = FluxUnit(kind: .photonsPerWavelength, scale: 1e14, label: "photons s⁻¹ cm⁻² Å⁻¹")
    public static let abMagnitude = FluxUnit(kind: .abMagnitude, scale: 1, label: "AB mag")
    public static let relative = FluxUnit(kind: .relative, scale: 1, label: "relative")

    /// What a flux axis can be shown in.
    public static let displayUnits: [FluxUnit] = [
        .fLambdaCGS, .fLambdaSIMicron, .fNuCGS, .jansky, .milliJansky, .microJansky,
        .nuFnuCGS, .nuFnuSI, .photonsCGS, .abMagnitude,
    ]

    /// AB zero point: 3631 Jy, in W m⁻² Hz⁻¹.
    public static let abZeroPoint = 3631e-26

    public var isPhysical: Bool { kind != .relative && kind != .other }

    // MARK: - Reading

    /// The unit a FITS or VO file names ("erg/s/cm**2/Angstrom", "1E-17
    /// erg/cm^2/s/Ang", "Jy", "MJy/sr", "W m-2 um-1", "Counts/s",
    /// "normalized"); nil when the text is no unit known here. An empty
    /// unit is relative.
    public static func parse(_ text: String) -> FluxUnit? {
        let label = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let unit = PhysicalUnit.parse(label) else { return nil }
        if unit.magnitude == .ab { return .abMagnitude }
        if unit.magnitude != nil {
            return FluxUnit(kind: .other, scale: 1, perSolidAngle: false, label: label, otherDimensions: unit.dimensions)
        }
        if unit.isRelative || (unit.dimensions == .none && unit.scale == 1) {
            return FluxUnit(kind: .relative, scale: 1, perSolidAngle: false, label: label.isEmpty ? "relative" : label,
                            otherDimensions: nil)
        }
        let perSolidAngle = unit.dimensions.rad == -2
        let solidAngleOK = unit.dimensions.rad == 0 || perSolidAngle
        let kind: Kind
        switch unit.withoutSolidAngle {
        case .fluxPerFrequency where solidAngleOK: kind = .perFrequency
        case .fluxPerWavelength where solidAngleOK: kind = .perWavelength
        case .flux where solidAngleOK: kind = .integrated
        case .photonsPerWavelength where solidAngleOK: kind = .photonsPerWavelength
        default:
            return FluxUnit(kind: .other, scale: unit.scale, perSolidAngle: false, label: label,
                            otherDimensions: unit.dimensions)
        }
        // A named unit, when it is one: "mJy" read as 1e-3 × 1e-26 is
        // 1.0000000000000001e-29, and must still be the millijansky.
        if !perSolidAngle,
           let named = displayUnits.first(where: { $0.kind == kind && abs($0.scale / unit.scale - 1) < 1e-9 }) {
            return named
        }
        return FluxUnit(kind: kind, scale: unit.scale, perSolidAngle: perSolidAngle, label: label, otherDimensions: nil)
    }

    // MARK: - Converting

    /// Whether a value of this unit can be shown in `other`.
    public func converts(to other: FluxUnit) -> Bool {
        switch (kind, other.kind) {
        case (.relative, .relative): return true
        case (.other, .other): return otherDimensions == other.otherDimensions
        case (.relative, _), (_, .relative), (.other, _), (_, .other): return false
        default: return perSolidAngle == other.perSolidAngle
        }
    }

    /// `value` of `from`, at wavelength `metres`, in `to`; nil when the two
    /// do not convert, or the value is no flux there (a magnitude of a
    /// negative flux).
    public static func convert(_ value: Double, from: FluxUnit, to: FluxUnit, atWavelength metres: Double,
                               constants: PhysicalConstants = .codata2018) -> Double? {
        guard value.isFinite, from.converts(to: to) else { return nil }
        if from.kind == to.kind, from.kind != .abMagnitude { return value * from.scale / to.scale }
        guard metres.isFinite, metres > 0,
              let fnu = from.fNu(value, metres, constants) else { return nil }
        return to.fromFNu(fnu, metres, constants)
    }

    /// An uncertainty `sigma` on `value` of `from`, in `to`: linear for
    /// fluxes, 2.5/ln 10 · σ/F to and from magnitudes.
    public static func convertUncertainty(_ sigma: Double, of value: Double, from: FluxUnit, to: FluxUnit,
                                          atWavelength metres: Double,
                                          constants: PhysicalConstants = .codata2018) -> Double? {
        guard sigma.isFinite, sigma >= 0,
              let converted = convert(value, from: from, to: to, atWavelength: metres, constants: constants) else { return nil }
        let k = 2.5 / log(10.0)
        switch (from.kind == .abMagnitude, to.kind == .abMagnitude) {
        case (false, false):
            guard value != 0 else { return convert(sigma, from: from, to: to, atWavelength: metres, constants: constants) }
            return abs(converted / value) * sigma
        case (false, true): return value != 0 ? k * sigma / abs(value) : nil
        case (true, false): return abs(converted) * sigma / k
        case (true, true): return sigma
        }
    }

    /// The value as Fν in W m⁻² Hz⁻¹.
    private func fNu(_ value: Double, _ metres: Double, _ constants: PhysicalConstants) -> Double? {
        let c = constants.speedOfLight
        switch kind {
        case .perFrequency: return value * scale
        case .perWavelength: return value * scale * metres * metres / c
        case .integrated: return value * scale * metres / c
        case .photonsPerWavelength: return value * scale * constants.planck * metres
        case .abMagnitude: return Self.abZeroPoint * pow(10, -0.4 * value)
        case .relative, .other: return nil
        }
    }

    private func fromFNu(_ fnu: Double, _ metres: Double, _ constants: PhysicalConstants) -> Double? {
        let c = constants.speedOfLight
        switch kind {
        case .perFrequency: return fnu / scale
        case .perWavelength: return fnu * c / (metres * metres) / scale
        case .integrated: return fnu * c / metres / scale
        case .photonsPerWavelength: return fnu / (constants.planck * metres) / scale
        case .abMagnitude: return fnu > 0 ? -2.5 * log10(fnu / Self.abZeroPoint) : nil
        case .relative, .other: return nil
        }
    }

    public static func == (a: FluxUnit, b: FluxUnit) -> Bool {
        a.kind == b.kind && a.scale == b.scale && a.perSolidAngle == b.perSolidAngle && a.otherDimensions == b.otherDimensions
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(kind); hasher.combine(scale); hasher.combine(perSolidAngle); hasher.combine(otherDimensions)
    }
}

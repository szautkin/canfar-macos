// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O5 (NumbersOracleTests, SearchPairOracleTests): read docs/oracles.md before changing it.

import Foundation

/// The values of the constants a conversion uses. Science uses CODATA's;
/// the Search table uses the CADC web client's, so a converted cell reads
/// exactly as it does there (plan 55 tier 0.2: one conversion, explicit
/// constants, rather than two converters).
public struct PhysicalConstants: Sendable, Equatable {
    /// m s⁻¹.
    public let speedOfLight: Double
    /// J s.
    public let planck: Double
    /// J.
    public let electronVolt: Double

    public init(speedOfLight: Double, planck: Double, electronVolt: Double) {
        self.speedOfLight = speedOfLight
        self.planck = planck
        self.electronVolt = electronVolt
    }

    /// CODATA 2018 — the SI defining values.
    public static let codata2018 = PhysicalConstants(speedOfLight: 299_792_458, planck: 6.626_070_15e-34,
                                                     electronVolt: 1.602_176_634e-19)
    /// The CADC search web client's (CCDA): c = 2.997925e8, h = 6.6262e-27 erg s, 1 eV = 1.602192e-12 erg.
    public static let ccda = PhysicalConstants(speedOfLight: 2.997925e8, planck: 6.6262e-34, electronVolt: 1.602192e-19)
}

/// What a spectral axis measures.
public enum SpectralDimension: String, Sendable, Codable, CaseIterable {
    /// Base: metres.
    case wavelength
    /// Base: hertz.
    case frequency
    /// Base: electron-volts.
    case energy
    /// Base: per metre.
    case wavenumber
    /// Base: metres per second, from a rest (plan 64): a `SpectralUnit.Velocity`.
    case velocity
}

/// A unit of a spectral axis.
public struct SpectralUnit: Sendable, Hashable, Codable {
    /// Stable key, kept in stores — Search's `ColumnUnitStore`: lowercase for
    /// a named unit; for one made for a file's text, that text, whose case
    /// says its SI prefix.
    public let id: String
    /// What the person reads. Case-sensitive.
    public let label: String
    public let dimension: SpectralDimension
    /// One of this unit in its dimension's base: `nm` is 1e-9 (metres).
    public let factorFromBase: Double
    /// For a velocity: what it is a velocity from, how, and in which frame.
    public let velocity: Velocity?

    public init(id: String, label: String, dimension: SpectralDimension, factorFromBase: Double) {
        self.id = id
        self.label = label
        self.dimension = dimension
        self.factorFromBase = factorFromBase
        self.velocity = nil
    }

    /// A velocity axis's reference (plan 64): a line's rest wavelength (in
    /// vacuum, metres), the convention its velocities are in, and the frame —
    /// the file's own (offset 0) or another, `offset` m/s added to the file
    /// frame's velocity (LSRK: `RestFrames.lsrkCorrection`).
    public struct Velocity: Sendable, Hashable, Codable {
        public let rest: Double
        public let convention: VelocityConvention
        public let offset: Double
        public let frame: String
        /// The line the rest is of, when the person chose it — a mark (plan 65); nil for the file's rest.
        public let line: String?

        public init(rest: Double, convention: VelocityConvention, offset: Double, frame: String, line: String? = nil) {
            self.rest = rest
            self.convention = convention
            self.offset = offset
            self.frame = frame
            self.line = line
        }
    }

    /// km/s from `velocity`'s rest, in its convention and frame. Its id holds
    /// all of it, so a unit kept by its id reads back as the same unit.
    public static func velocity(_ velocity: Velocity) -> SpectralUnit {
        let id = (["kms", velocity.convention.rawValue, velocity.frame, String(velocity.rest), String(velocity.offset)]
            + (velocity.line.map { [$0] } ?? [])).joined(separator: "|")
        return SpectralUnit(id: id, label: "km/s", velocity: velocity)
    }

    private init(id: String, label: String, velocity: Velocity) {
        self.id = id
        self.label = label
        self.dimension = .velocity
        self.factorFromBase = 1000
        self.velocity = velocity
    }

    /// A velocity unit from its id; nil for any other text. The line is
    /// last, and is the person's words: a bar in them is the line's (plan 95
    /// O5 V3: "Hα | broad" lost its axis when its project was opened).
    static func velocity(id: String) -> SpectralUnit? {
        let parts = id.split(separator: "|", maxSplits: 5, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 5 || parts.count == 6, parts[0] == "kms", let convention = VelocityConvention(rawValue: parts[1]),
              !parts[2].isEmpty, let rest = Double(parts[3]), rest > 0, rest.isFinite, let offset = Double(parts[4]), offset.isFinite
        else { return nil }
        return .velocity(.init(rest: rest, convention: convention, offset: offset, frame: parts[2], line: parts.count == 6 ? parts[5] : nil))
    }

    // Wavelength (base: metres)
    public static let metres = SpectralUnit(id: "m", label: "m", dimension: .wavelength, factorFromBase: 1)
    public static let centimetres = SpectralUnit(id: "cm", label: "cm", dimension: .wavelength, factorFromBase: 1e-2)
    public static let millimetres = SpectralUnit(id: "mm", label: "mm", dimension: .wavelength, factorFromBase: 1e-3)
    public static let micrometres = SpectralUnit(id: "um", label: "μm", dimension: .wavelength, factorFromBase: 1e-6)
    public static let nanometres = SpectralUnit(id: "nm", label: "nm", dimension: .wavelength, factorFromBase: 1e-9)
    public static let angstroms = SpectralUnit(id: "a", label: "Å", dimension: .wavelength, factorFromBase: 1e-10)

    // Frequency (base: hertz)
    public static let hertz = SpectralUnit(id: "hz", label: "Hz", dimension: .frequency, factorFromBase: 1)
    public static let kilohertz = SpectralUnit(id: "khz", label: "kHz", dimension: .frequency, factorFromBase: 1e3)
    public static let megahertz = SpectralUnit(id: "mhz", label: "MHz", dimension: .frequency, factorFromBase: 1e6)
    public static let gigahertz = SpectralUnit(id: "ghz", label: "GHz", dimension: .frequency, factorFromBase: 1e9)

    // Energy (base: electron-volts)
    public static let electronVolts = SpectralUnit(id: "ev", label: "eV", dimension: .energy, factorFromBase: 1)
    public static let kiloElectronVolts = SpectralUnit(id: "kev", label: "keV", dimension: .energy, factorFromBase: 1e3)
    public static let megaElectronVolts = SpectralUnit(id: "mev", label: "MeV", dimension: .energy, factorFromBase: 1e6)
    public static let gigaElectronVolts = SpectralUnit(id: "gev", label: "GeV", dimension: .energy, factorFromBase: 1e9)

    // Wavenumber (base: per metre)
    public static let perMetre = SpectralUnit(id: "m-1", label: "m⁻¹", dimension: .wavenumber, factorFromBase: 1)
    public static let perCentimetre = SpectralUnit(id: "cm-1", label: "cm⁻¹", dimension: .wavenumber, factorFromBase: 1e2)

    /// The units the archive's wavelength columns offer — as CADC's web client does.
    public static let archiveUnits: [SpectralUnit] = [
        .metres, .centimetres, .millimetres, .micrometres, .nanometres, .angstroms,
        .hertz, .kilohertz, .megahertz, .gigahertz,
        .electronVolts, .kiloElectronVolts, .megaElectronVolts, .gigaElectronVolts,
    ]

    /// Every named unit, in menu order.
    public static let all: [SpectralUnit] = archiveUnits + [.perCentimetre, .perMetre]

    /// The one text Verbinal writes for this unit (plan 59 1.1), by what it
    /// is: astropy and this kit read it back as the same unit.
    public var machine: String {
        if velocity != nil { return "km / s" }
        return switch id {
        case "a": "Angstrom"
        case "um": "um"
        case "hz": "Hz"
        case "khz": "kHz"
        case "mhz": "MHz"
        case "ghz": "GHz"
        case "ev": "eV"
        case "kev": "keV"
        case "mev": "MeV"
        case "gev": "GeV"
        case "m-1": "1 / m"
        case "cm-1": "1 / cm"
        default: id
        }
    }

    /// A unit a project kept, by its id (plan 59 Q6) or, as one kept before
    /// it, by its label — either micro sign — or as a file spells it.
    public static func kept(_ text: String) -> SpectralUnit? {
        let mu = text.replacingOccurrences(of: "\u{00B5}", with: "\u{03BC}")
        return unit(withID: text) ?? all.first { $0.label == mu } ?? parse(text)
    }

    /// The unit of an `id`, whatever its case for a named one; a made unit
    /// is read again from its text, so "mHz" is never "mhz", the megahertz.
    public static func unit(withID id: String) -> SpectralUnit? {
        velocity(id: id) ?? all.first { $0.id == id } ?? parse(id) ?? all.first { $0.id == id.lowercased() }
    }

    /// The unit a FITS or VO file names ("Angstroms", "um", "GHz", "cm-1",
    /// "keV"): a named one when it is one, else one made for it; nil when
    /// the text is no spectral unit.
    public static func parse(_ text: String) -> SpectralUnit? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        guard let unit = PhysicalUnit.parse(trimmed), unit.magnitude == nil, !unit.isRelative else {
            return lowercaseSpellings[trimmed.lowercased()]
        }
        let dimension: SpectralDimension
        var factor = unit.scale
        switch unit.dimensions {
        case .length: dimension = .wavelength
        case .frequency: dimension = .frequency
        case .energy: dimension = .energy; factor = unit.scale / PhysicalConstants.codata2018.electronVolt
        case .wavenumber: dimension = .wavenumber
        default: return nil
        }
        if let named = all.first(where: { $0.dimension == dimension && abs($0.factorFromBase / factor - 1) < 1e-9 }) {
            return named
        }
        return SpectralUnit(id: trimmed, label: trimmed, dimension: dimension, factorFromBase: factor)
    }

    /// Spellings that lose their SI case ("ghz", "MHZ", "kev") but say what
    /// they mean on a spectral axis, where a millihertz is never meant.
    static let lowercaseSpellings: [String: SpectralUnit] = [
        "hz": .hertz, "khz": .kilohertz, "mhz": .megahertz, "ghz": .gigahertz,
        "ev": .electronVolts, "kev": .kiloElectronVolts, "mev": .megaElectronVolts, "gev": .gigaElectronVolts,
        "um": .micrometres, "nm": .nanometres, "mm": .millimetres, "cm": .centimetres,
    ]

    // MARK: - Converting

    /// `value` of this unit as a wavelength in metres; nil when it is no
    /// place on the spectrum (zero, negative, not finite).
    public func metres(_ value: Double, constants: PhysicalConstants = .codata2018) -> Double? {
        if let velocity {
            // Any velocity is a place on the axis, below zero too.
            guard value.isFinite else { return nil }
            return Doppler.wavelength(velocity: value * factorFromBase - velocity.offset, rest: velocity.rest,
                                      convention: velocity.convention, constants: constants)
        }
        guard value.isFinite, value > 0 else { return nil }
        let base = value * factorFromBase
        let metres: Double
        switch dimension {
        case .wavelength: metres = base
        case .frequency: metres = constants.speedOfLight / base
        case .energy: metres = constants.planck * constants.speedOfLight / (base * constants.electronVolt)
        case .wavenumber: metres = 1 / base
        case .velocity: return nil
        }
        return metres.isFinite ? metres : nil
    }

    /// A wavelength of `metres`, in this unit; nil when it is no place on the spectrum.
    public func value(fromMetres metres: Double, constants: PhysicalConstants = .codata2018) -> Double? {
        guard metres.isFinite, metres > 0 else { return nil }
        let base: Double
        switch dimension {
        case .wavelength: base = metres
        case .frequency: base = constants.speedOfLight / metres
        case .energy: base = constants.planck * constants.speedOfLight / (constants.electronVolt * metres)
        case .wavenumber: base = 1 / metres
        case .velocity:
            guard let velocity, let v = Doppler.velocity(observed: metres, rest: velocity.rest, convention: velocity.convention,
                                                         constants: constants) else { return nil }
            base = v + velocity.offset
        }
        let value = base / factorFromBase
        return value.isFinite ? value : nil
    }

    /// `value` of `from` in `to` — across dimensions too (λ → ν, λ → E, ν → σ).
    public static func convert(_ value: Double, from: SpectralUnit, to: SpectralUnit,
                               constants: PhysicalConstants = .codata2018) -> Double? {
        if from == to { return value.isFinite ? value : nil }
        if from.dimension == to.dimension, from.velocity == nil, to.velocity == nil {
            let converted = value * from.factorFromBase / to.factorFromBase
            return converted.isFinite ? converted : nil
        }
        return from.metres(value, constants: constants).flatMap { to.value(fromMetres: $0, constants: constants) }
    }
}

/// A wavelength in metres, as another spectral unit — TAP keeps its
/// `energy_bounds` and `energy_restwav` in metres.
public enum SpectralConverter {
    /// Nil on zero, negative or non-finite input: c/λ and hc/λ would divide by zero.
    public static func convert(metres: Double, to unit: SpectralUnit,
                               constants: PhysicalConstants = .codata2018) -> Double? {
        unit.value(fromMetres: metres, constants: constants)
    }
}

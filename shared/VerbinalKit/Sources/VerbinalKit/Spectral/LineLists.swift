// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A spectral line as a list gives it: its name and its rest wavelength in
/// vacuum (plan 55, D7: curated lists, sources cited).
public struct SpectralLine: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, Codable { case emission, absorption, both }

    /// "Hα", "[O III]", "Ca II K".
    public let name: String
    /// The rest wavelength in vacuum, in metres.
    public let vacuum: Double
    public let kind: Kind

    public var id: String { "\(name) \(vacuum)" }

    /// `angstroms` in vacuum.
    init(_ name: String, _ angstroms: Double, _ kind: Kind = .emission) {
        self.name = name
        vacuum = angstroms * 1e-10
        self.kind = kind
    }

    /// Where it is seen at redshift `z`, in metres, in `medium` — vacuum when
    /// the spectrum does not say.
    public func observed(redshift z: Double, medium: Spectrum1D.Medium) -> Double? {
        guard let shifted = Doppler.observed(rest: vacuum, redshift: z) else { return nil }
        return medium == .air ? AirVacuum.air(fromVacuum: shifted) : shifted
    }
}

/// A list of lines to lay over a spectrum, and where it comes from.
public struct SpectralLineList: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    /// What it is for, in a line.
    public let summary: String
    /// Where the wavelengths come from.
    public let source: String
    public let lines: [SpectralLine]
}

/// The lists Spec Viewer offers (plan 55, D7). Rest wavelengths in vacuum,
/// as the SDSS line list gives them for the optical and ultraviolet, and
/// the NIST Atomic Spectra Database for the rest; an air spectrum is drawn
/// at the IAU's air wavelengths (Morton 2000), from these.
public enum SpectralLineLists {
    static let sources = "Vacuum wavelengths: the SDSS line list (Stoughton et al. 2002, AJ 123, 485) and the NIST Atomic Spectra Database (Kramida et al.); air by Morton (2000, ApJS 130, 403)."

    public static let nebular = SpectralLineList(
        id: "nebular", title: "Nebulae and galaxies",
        summary: "Emission lines of H II regions, planetary nebulae and star-forming galaxies",
        source: sources,
        lines: [
            SpectralLine("[O II]", 3727.092), SpectralLine("[O II]", 3729.875),
            SpectralLine("[Ne III]", 3869.86),
            SpectralLine("Hδ", 4102.89), SpectralLine("Hγ", 4341.68), SpectralLine("[O III]", 4364.44),
            SpectralLine("He II", 4687.02), SpectralLine("Hβ", 4862.68),
            SpectralLine("[O III]", 4960.295), SpectralLine("[O III]", 5008.240),
            SpectralLine("He I", 5877.25), SpectralLine("[O I]", 6302.046), SpectralLine("[O I]", 6365.536),
            SpectralLine("[N II]", 6549.86), SpectralLine("Hα", 6564.61), SpectralLine("[N II]", 6585.27),
            SpectralLine("[S II]", 6718.29), SpectralLine("[S II]", 6732.67),
        ])

    public static let stellar = SpectralLineList(
        id: "stellar", title: "Stars and galaxies, absorption",
        summary: "The absorption lines of cool stars and of the old stars in galaxies",
        source: sources,
        lines: [
            SpectralLine("Ca II K", 3934.777, .absorption), SpectralLine("Ca II H", 3969.588, .absorption),
            SpectralLine("Hδ", 4102.89, .absorption),
            SpectralLine("Hγ", 4341.68, .absorption), SpectralLine("Hβ", 4862.68, .absorption),
            SpectralLine("Mg b", 5168.76, .absorption), SpectralLine("Mg b", 5174.13, .absorption),
            SpectralLine("Mg b", 5185.05, .absorption),
            SpectralLine("Na D2", 5891.583, .absorption), SpectralLine("Na D1", 5897.558, .absorption),
            SpectralLine("Hα", 6564.61, .absorption),
            SpectralLine("Ca II", 8500.36, .absorption), SpectralLine("Ca II", 8544.44, .absorption),
            SpectralLine("Ca II", 8664.52, .absorption),
        ])

    public static let ultraviolet = SpectralLineList(
        id: "ultraviolet", title: "Ultraviolet: quasars and hot stars",
        summary: "The strong ultraviolet lines, seen in the optical at a quasar's redshift",
        source: sources,
        lines: [
            SpectralLine("Lyα", 1215.67, .both), SpectralLine("N V", 1238.821), SpectralLine("N V", 1242.804),
            SpectralLine("O I", 1302.168, .both), SpectralLine("C II", 1334.532, .both),
            SpectralLine("Si IV", 1393.755, .both), SpectralLine("Si IV", 1402.770, .both),
            SpectralLine("C IV", 1548.202, .both), SpectralLine("C IV", 1550.774, .both),
            SpectralLine("He II", 1640.42), SpectralLine("C III]", 1908.734),
            SpectralLine("Mg II", 2796.352, .both), SpectralLine("Mg II", 2803.531, .both),
        ])

    public static let infrared = SpectralLineList(
        id: "infrared", title: "Near-infrared hydrogen and helium",
        summary: "The Paschen and Brackett lines, and helium at 1.083 µm",
        source: sources,
        lines: [
            SpectralLine("He I", 10833.31, .both), SpectralLine("Paγ", 10941.09, .both),
            SpectralLine("Paβ", 12821.59, .both), SpectralLine("Paα", 18756.13, .both),
            SpectralLine("Brγ", 21661.20, .both),
        ])

    /// Every list, in the order the Lines menu offers them.
    public static let all = [nebular, stellar, ultraviolet, infrared]

    public static func list(id: String) -> SpectralLineList? { all.first { $0.id == id } }
}

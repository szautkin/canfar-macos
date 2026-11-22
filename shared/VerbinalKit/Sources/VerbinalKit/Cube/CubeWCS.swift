// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Ported from the v-cube web viewer (src/fits/wcs.ts). Just enough WCS for
// trustworthy cube readouts: celestial TAN/CAR (equatorial or galactic) and a
// spectral 3rd axis with frequency→velocity and wavenumber→nm conveniences.

import Foundation

/// Spectral (3rd-axis) world coordinates: linear CRVAL3/CDELT3 or a per-channel
/// lookup table (WAVE-TAB), formatted with unit-aware readouts.
public struct SpectralWCS: Sendable {
    public let ctype: String       // FREQ, WAVE, WAVE-TAB, WAVN, VRAD, …
    public let cunit: String
    public let restfrq: Double?    // Hz, for FREQ→radio-velocity
    public let table: [Double]?    // per-channel values when tabular
    public let crval: Double
    public let crpix: Double
    public let cdelt: Double

    public init(ctype: String, cunit: String, restfrq: Double?, table: [Double]?,
                crval: Double, crpix: Double, cdelt: Double) {
        self.ctype = ctype
        self.cunit = cunit
        self.restfrq = restfrq
        self.table = table
        self.crval = crval
        self.crpix = crpix
        self.cdelt = cdelt
    }

    public struct Readout: Sendable, Equatable {
        public let primary: String      // e.g. "230.53800 GHz" / "5.3402 µm"
        public let secondary: String?   // e.g. "-12.40 km/s" / "λ 657.30 nm"
        public let axisLabel: String    // scrubber label, e.g. "VELOCITY km/s"
        public init(primary: String, secondary: String?, axisLabel: String) {
            self.primary = primary
            self.secondary = secondary
            self.axisLabel = axisLabel
        }
    }

    /// Channel index (0-based) → physical spectral value in native units.
    public func value(atChannel channel: Int) -> Double {
        if let table, !table.isEmpty {
            let i = Swift.min(table.count - 1, Swift.max(0, channel))
            return table[i]
        }
        return crval + (Double(channel) + 1 - crpix) * cdelt
    }

    /// The unit of a frequency, wavelength or wavenumber axis, read from
    /// CUNIT3 by the shared units (plan 55 tier 0.2); FITS's default for the
    /// axis (Hz, m, m⁻¹) when CUNIT3 is empty or not one. Nil for any other axis.
    public var spectralUnit: SpectralUnit? {
        let t = ctype.uppercased()
        let fallback: SpectralUnit
        if t.hasPrefix("FREQ") { fallback = .hertz } else if t.hasPrefix("WAVN") { fallback = .perMetre } else if t.hasPrefix("WAVE") || t.hasPrefix("AWAV") {
            fallback = .metres
        } else { return nil }
        guard let parsed = SpectralUnit.parse(cunit) else { return fallback }
        if parsed.dimension == fallback.dimension { return parsed }
        // A wavenumber axis whose CUNIT3 names a length ("cm") means per that length.
        if fallback.dimension == .wavenumber, parsed.dimension == .wavelength {
            return SpectralUnit(id: parsed.id + "-1", label: parsed.label + "⁻¹", dimension: .wavenumber,
                                factorFromBase: 1 / parsed.factorFromBase)
        }
        return fallback
    }

    /// The convention of a velocity axis; nil when the axis is no velocity.
    public var velocityConvention: VelocityConvention? { VelocityConvention(ctype: ctype) }

    /// The unit the axis's values are in: CUNIT3, or FITS's default for its
    /// type when the file names none (WCS Paper III) — m/s for a velocity, Hz
    /// for a frequency. A CGPS cube with no CUNIT3 was given as unit "" while
    /// its values were m/s and the screen said km/s (QA 79 C-B1b).
    public var valueUnit: String {
        let written = cunit.trimmingCharacters(in: .whitespaces)
        guard written.isEmpty else { return written }
        let type = ctype.uppercased()
        if velocityConvention != nil || type.hasPrefix("VELO") || type.hasPrefix("VRAD") || type.hasPrefix("VOPT") { return "m/s" }
        if type.hasPrefix("FREQ") { return "Hz" }
        if type.hasPrefix("WAVE") || type.hasPrefix("AWAV") { return "m" }
        if type.hasPrefix("WAVN") { return "/m" }
        if type.hasPrefix("ENER") { return "J" }
        return ""
    }

    /// A velocity axis's value in m/s: CUNIT3 km/s or m/s (FITS's default).
    private func metresPerSecond(_ value: Double) -> Double {
        cunit.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("km") ? value * 1000 : value
    }

    /// A channel's wavelength in metres — what a cutout's band is written
    /// in — from a frequency, wavelength, wavenumber or (with a rest
    /// frequency) velocity axis. Nil when the axis is none of those.
    public func wavelengthMetres(atChannel channel: Int) -> Double? {
        let v = value(atChannel: channel)
        if let convention = velocityConvention {
            guard let rest = restfrq, rest > 0 else { return nil }
            return Doppler.wavelength(velocity: metresPerSecond(v),
                                      rest: PhysicalConstants.codata2018.speedOfLight / rest, convention: convention)
        }
        return spectralUnit?.metres(v)
    }

    /// The spectral axis of a header — a cube's third, unless `axis` names
    /// another (a one-pointing cube's, plan 61 T4) — without a lookup table.
    public static func fromHeader(_ h: FITSHeader, axis n: Int = 3) -> SpectralWCS {
        let restfrq: Double? = h.contains("RESTFRQ") ? h.double("RESTFRQ") : (h.contains("RESTFREQ") ? h.double("RESTFREQ") : nil)
        return SpectralWCS(ctype: (h.string("CTYPE\(n)") ?? "").trimmingCharacters(in: .whitespaces),
                           cunit: (h.string("CUNIT\(n)") ?? "").trimmingCharacters(in: .whitespaces),
                           restfrq: restfrq, table: nil, crval: h.double("CRVAL\(n)"), crpix: h.double("CRPIX\(n)", fallback: 1),
                           cdelt: h.contains("CDELT\(n)") ? h.double("CDELT\(n)") : h.double("CD\(n)_\(n)", fallback: 1))
    }

    public func format(channel: Int) -> Readout {
        let v = value(atChannel: channel)
        let t = ctype.uppercased()
        let cKMS = 299_792.458

        if t.hasPrefix("FREQ") {
            let hz = v * (spectralUnit?.factorFromBase ?? 1)
            let vel = restfrq.map { cKMS * (1 - hz / $0) }
            return Readout(primary: String(format: "%.5f GHz", hz / 1e9),
                           secondary: vel.map { String(format: "%.2f km/s", $0) },
                           axisLabel: restfrq != nil ? "VELOCITY km/s" : "FREQ GHz")
        }
        if t.hasPrefix("WAVN") {
            let unit = spectralUnit ?? .perCentimetre
            let perCm = SpectralUnit.convert(v, from: unit, to: .perCentimetre) ?? v
            let nm = unit.metres(v).map { $0 * 1e9 } ?? 0
            return Readout(primary: String(format: "%.3f cm⁻¹", perCm),
                           secondary: String(format: "λ %.2f nm", nm),
                           axisLabel: "WAVENUMBER cm⁻¹")
        }
        if t.hasPrefix("WAVE") {
            let um = SpectralUnit.convert(v, from: spectralUnit ?? .metres, to: .micrometres) ?? v
            return Readout(primary: String(format: "%.4f µm", um), secondary: nil, axisLabel: "WAVELENGTH µm")
        }
        if t.hasPrefix("VRAD") || t.hasPrefix("VELO") || t.hasPrefix("VOPT") {
            let u = cunit.trimmingCharacters(in: .whitespaces).lowercased()
            let kms = u.hasPrefix("km") ? v : v / 1000   // FITS default velocity unit is m/s
            return Readout(primary: String(format: "%.2f km/s", kms), secondary: nil, axisLabel: "VELOCITY km/s")
        }
        if t.hasPrefix("FDEP") || t.hasPrefix("FARADAY") {
            return Readout(primary: String(format: "%@%.2f rad/m²", v >= 0 ? "+" : "", v),
                           secondary: nil, axisLabel: "FARADAY DEPTH rad/m²")
        }
        return Readout(primary: String(format: "%.6g", v), secondary: nil,
                       axisLabel: ctype.isEmpty ? "CHANNEL" : ctype)
    }
}

/// Celestial (axes 1–2) world coordinates for cubes: TAN or CAR projection,
/// equatorial or galactic frame, CD or PC·CDELT matrix. A focused companion to
/// the 2D `FITSWCSTransform`, tuned for the radio/IR cube corpus (galactic, CAR).
public struct CelestialWCS: Sendable {
    public enum Projection: Sendable { case tan, car }
    public enum Frame: Sendable { case equatorial, galactic }

    public let valid: Bool
    public let projection: Projection
    public let frame: Frame
    public let crval1: Double, crval2: Double
    public let crpix1: Double, crpix2: Double
    public let cd11: Double, cd12: Double, cd21: Double, cd22: Double   // deg/px

    public init(valid: Bool, projection: Projection, frame: Frame,
                crval1: Double, crval2: Double, crpix1: Double, crpix2: Double,
                cd11: Double, cd12: Double, cd21: Double, cd22: Double) {
        self.valid = valid
        self.projection = projection
        self.frame = frame
        self.crval1 = crval1; self.crval2 = crval2
        self.crpix1 = crpix1; self.crpix2 = crpix2
        self.cd11 = cd11; self.cd12 = cd12; self.cd21 = cd21; self.cd22 = cd22
    }

    public struct SkyReadout: Sendable, Equatable {
        public let lonLabel: String
        public let latLabel: String
        public let lon: String
        public let lat: String
        public init(lonLabel: String, latLabel: String, lon: String, lat: String) {
            self.lonLabel = lonLabel
            self.latLabel = latLabel
            self.lon = lon
            self.lat = lat
        }
    }

    /// Pixel (0-based) → (lon, lat) degrees, or nil when WCS is absent.
    public func pixelToSky(x: Double, y: Double) -> (lon: Double, lat: Double)? {
        guard valid else { return nil }
        let d2r = Double.pi / 180
        let dx = x + 1 - crpix1
        let dy = y + 1 - crpix2

        if projection == .car {
            // Plate carrée with reference on the equator: world = crval + intermediate.
            var lon = crval1 + cd11 * dx + cd12 * dy
            let lat = crval2 + cd21 * dx + cd22 * dy
            lon = (lon.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
            return (lon, lat)
        }

        let xi = (cd11 * dx + cd12 * dy) * d2r
        let eta = (cd21 * dx + cd22 * dy) * d2r
        let ra0 = crval1 * d2r
        let dec0 = crval2 * d2r
        let den = cos(dec0) - eta * sin(dec0)
        let alpha = ra0 + atan2(xi, den)
        let delta = atan2(sin(dec0) + eta * cos(dec0), (xi * xi + den * den).squareRoot())
        var lon = alpha / d2r
        if lon < 0 { lon += 360 }
        if lon >= 360 { lon -= 360 }
        return (lon, delta / d2r)
    }

    /// Frame-aware formatting: equatorial → sexagesimal, galactic → decimal ℓ/b.
    public func formatSky(lon: Double, lat: Double) -> SkyReadout {
        if frame == .galactic {
            return SkyReadout(lonLabel: "GLON", latLabel: "GLAT",
                              lon: String(format: "%.3f°", lon),
                              lat: String(format: "%@%.3f°", lat >= 0 ? "+" : "−", abs(lat)))
        }
        return SkyReadout(lonLabel: "RA", latLabel: "DEC",
                          lon: Sexagesimal.readoutHMS(degrees: lon),
                          lat: Sexagesimal.readoutDMS(degrees: lat))
    }

    static func from(header h: FITSHeader) -> CelestialWCS {
        let ctype1 = h.string("CTYPE1") ?? ""
        let valid = ctype1.hasPrefix("RA-") || ctype1.hasPrefix("GLON")
        let projection: Projection = ctype1.contains("-CAR") ? .car : .tan
        let frame: Frame = ctype1.hasPrefix("GLON") ? .galactic : .equatorial
        let m = FITSWCSTransform.linearCDMatrix(from: h)
        // Column-major simd: column 0 = (CD1_1, CD2_1), column 1 = (CD1_2, CD2_2).
        var cd11 = m.columns.0.x, cd12 = m.columns.1.x
        var cd21 = m.columns.0.y, cd22 = m.columns.1.y
        // Radio cubes often omit CD/PC and state only CDELT; the shared
        // builder then treats missing CDELT as 0 (so 2D WCS can fall through
        // to legacy RA/DEC). Restore the cube default of 1°/px.
        let hasLinear = h.contains("CD1_1") || h.contains("CD1_2")
            || h.contains("CD2_1") || h.contains("CD2_2")
            || h.contains("PC1_1") || h.contains("PC1_2")
            || h.contains("PC2_1") || h.contains("PC2_2")
            || h.contains("CDELT1") || h.contains("CDELT2")
        if !hasLinear {
            cd11 = h.double("CDELT1", fallback: 1)
            cd12 = 0
            cd21 = 0
            cd22 = h.double("CDELT2", fallback: 1)
        }

        return CelestialWCS(valid: valid, projection: projection, frame: frame,
                            crval1: h.double("CRVAL1"), crval2: h.double("CRVAL2"),
                            crpix1: h.double("CRPIX1", fallback: 1), crpix2: h.double("CRPIX2", fallback: 1),
                            cd11: cd11, cd12: cd12, cd21: cd21, cd22: cd22)
    }
}

/// Combined cube WCS (celestial + spectral) built from the chosen HDU.
public struct CubeWCS: Sendable {
    public let spectral: SpectralWCS
    public let celestial: CelestialWCS

    public init(spectral: SpectralWCS, celestial: CelestialWCS) {
        self.spectral = spectral
        self.celestial = celestial
    }

    /// Build from the chosen cube HDU; resolves a WAVE-TAB table when present.
    public static func build(source: CubeDataSource, hdus: [FITSHDUnit], hdu: FITSHDUnit) async -> CubeWCS {
        let h = hdu.header
        let ctype3 = (h.string("CTYPE3") ?? "").trimmingCharacters(in: .whitespaces)

        var table: [Double]? = nil
        if ctype3.contains("-TAB") {
            let tableExt = h.string("PS3_0") ?? "WCS-TABLE"
            let colName = h.string("PS3_1") ?? "wavelength"
            if let ext = hdus.first(where: { ($0.header.string("EXTNAME") ?? "") == tableExt }) {
                table = try? await FITSCube.readBintableColumn(source: source, hdu: ext, column: colName)
            }
        }

        let restfrq: Double? = h.contains("RESTFRQ") ? h.double("RESTFRQ")
            : (h.contains("RESTFREQ") ? h.double("RESTFREQ") : nil)

        let spectral = SpectralWCS(
            ctype: ctype3,
            cunit: (h.string("CUNIT3") ?? "").trimmingCharacters(in: .whitespaces),
            restfrq: restfrq,
            table: table,
            crval: h.double("CRVAL3"),
            crpix: h.double("CRPIX3", fallback: 1),
            cdelt: h.contains("CDELT3") ? h.double("CDELT3") : h.double("CD3_3", fallback: 1)
        )
        return CubeWCS(spectral: spectral, celestial: .from(header: h))
    }
}

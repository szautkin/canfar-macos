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
    /// another (a one-pointing cube's, plan 61 T4); `table` is its lookup
    /// table, when one was read.
    public static func fromHeader(_ h: FITSHeader, axis n: Int = 3, table: [Double]? = nil) -> SpectralWCS {
        let restfrq: Double? = h.contains("RESTFRQ") ? h.double("RESTFRQ") : (h.contains("RESTFREQ") ? h.double("RESTFREQ") : nil)
        return SpectralWCS(ctype: (h.string("CTYPE\(n)") ?? "").trimmingCharacters(in: .whitespaces),
                           cunit: (h.string("CUNIT\(n)") ?? "").trimmingCharacters(in: .whitespaces),
                           restfrq: restfrq, table: table, crval: h.double("CRVAL\(n)"), crpix: h.double("CRPIX\(n)", fallback: 1),
                           cdelt: step(h, axis: n))
    }

    /// The axis's step: `CDn_n` when the header has it, else `CDELTn` × `PCn_n`
    /// (as the celestial matrix is read).
    private static func step(_ h: FITSHeader, axis n: Int) -> Double {
        if h.contains("CD\(n)_\(n)") { return h.double("CD\(n)_\(n)") }
        return h.double("CDELT\(n)", fallback: 1) * h.double("PC\(n)_\(n)", fallback: 1)
    }

    public func format(channel: Int) -> Readout {
        let v = value(atChannel: channel)
        let t = ctype.uppercased()

        if t.hasPrefix("FREQ") {
            let hz = v * (spectralUnit?.factorFromBase ?? 1)
            // A RESTFRQ of 0 (a common placeholder) is no rest frequency.
            let rest = restfrq.flatMap { $0 > 0 && $0.isFinite ? $0 : nil }
            let c = PhysicalConstants.codata2018.speedOfLight
            let vel = rest.flatMap { Doppler.velocity(observed: c / hz, rest: c / $0, convention: .radio) }
            return Readout(primary: String(format: "%.5f GHz", hz / 1e9),
                           secondary: vel.map { String(format: "%.2f km/s", $0 / 1000) },
                           axisLabel: rest != nil ? "VELOCITY km/s" : "FREQ GHz")
        }
        if t.hasPrefix("WAVN") {
            let unit = spectralUnit ?? .perMetre
            let perCm = SpectralUnit.convert(v, from: unit, to: .perCentimetre) ?? v
            return Readout(primary: String(format: "%.3f cm⁻¹", perCm),
                           secondary: unit.metres(v).map { String(format: "λ %.2f nm", $0 * 1e9) },
                           axisLabel: "WAVENUMBER cm⁻¹")
        }
        if t.hasPrefix("WAVE") || t.hasPrefix("AWAV") {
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

/// Celestial (axes 1–2) world coordinates for cubes: TAN, SIN, STG, ZEA or CAR,
/// equatorial or galactic frame, CD or PC·CDELT matrix. A focused companion to
/// the 2D `FITSWCSTransform`, tuned for the radio/IR cube corpus (galactic, CAR).
public struct CelestialWCS: Sendable {
    public enum Projection: Sendable { case tan, car, sin, stg, zea }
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

        let zenithal: FITSWCSTransform.Projection? = switch projection {
        case .sin: .sin
        case .stg: .stg
        case .zea: .zea
        case .tan, .car: nil
        }
        if let zenithal {
            return FITSWCSTransform.deproject(xi: cd11 * dx + cd12 * dy, eta: cd21 * dx + cd22 * dy,
                                              crval1: crval1, crval2: crval2, projection: zenithal)
                .map { (lon: $0.ra, lat: $0.dec) }
        }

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
                              lon: lon.isFinite ? String(format: "%.3f°", lon) : "--.---°",
                              lat: lat.isFinite ? String(format: "%@%.3f°", lat >= 0 ? "+" : "−", abs(lat)) : "--.---°")
        }
        return SkyReadout(lonLabel: "RA", latLabel: "DEC",
                          lon: Sexagesimal.readoutHMS(degrees: lon),
                          lat: Sexagesimal.readoutDMS(degrees: lat))
    }

    static func from(header h: FITSHeader) -> CelestialWCS {
        let ctype1 = (h.string("CTYPE1") ?? "").uppercased()
        // "RA---SIN" → SIN ("-SIP" is distortion, not a projection); a bare
        // "GLON" names none, and was always read as TAN.
        var parts = ctype1.split(separator: "-")
        if parts.last == "SIP" { parts.removeLast() }
        let projections: [Substring: Projection] = ["TAN": .tan, "CAR": .car, "SIN": .sin, "STG": .stg, "ZEA": .zea]
        let named: Projection? = parts.count > 1 ? parts.last.flatMap { projections[$0] } : .tan
        // Another projection read as TAN would be a wrong position: no position.
        let valid = (ctype1.hasPrefix("RA-") || ctype1.hasPrefix("GLON")) && named != nil
        let projection = named ?? .tan
        let frame: Frame = ctype1.hasPrefix("GLON") ? .galactic : .equatorial
        // Radio cubes often omit CD/PC and a CDELT; the shared builder then
        // treats it as 0 (so 2D WCS can fall through to legacy RA/DEC). The
        // cube default is FITS's 1°/px.
        var linear = h
        if !["CD1_1", "CD1_2", "CD2_1", "CD2_2"].contains(where: h.contains) {
            for key in ["CDELT1", "CDELT2"] where !h.contains(key) {
                linear.add(FITSCard(keyword: key, value: "1", comment: ""))
            }
        }
        // Column-major simd: column 0 = (CD1_1, CD2_1), column 1 = (CD1_2, CD2_2).
        let m = FITSWCSTransform.linearCDMatrix(from: linear)
        let cd11 = m.columns.0.x, cd12 = m.columns.1.x
        let cd21 = m.columns.0.y, cd22 = m.columns.1.y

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

        var spectral = SpectralWCS.fromHeader(h)
        if ctype3.uppercased().contains("-TAB") {
            let tableExt = h.string("PS3_0") ?? "WCS-TABLE"
            let colName = h.string("PS3_1") ?? "wavelength"
            var table: [Double]?
            if let ext = hdus.first(where: { isTable($0.header, named: tableExt, version: h) }) {
                table = try? await FITSCube.readBintableColumn(source: source, hdu: ext, column: colName)
            }
            if let table, !table.isEmpty {
                spectral = SpectralWCS.fromHeader(h, table: table)
            } else {
                // Without its table the axis has no values: the linear keywords
                // only index it. Show channel numbers, not invented wavelengths.
                spectral = SpectralWCS(ctype: "", cunit: "", restfrq: nil, table: nil, crval: 1, crpix: 1, cdelt: 1)
            }
        }

        return CubeWCS(spectral: spectral, celestial: .from(header: h))
    }

    /// Whether `header` is the lookup table `PS3_0` names, of the version
    /// `PV3_1` gives when the cube's header `cube` has one.
    private static func isTable(_ header: FITSHeader, named name: String, version cube: FITSHeader) -> Bool {
        guard (header.string("EXTNAME") ?? "").caseInsensitiveCompare(name) == .orderedSame else { return false }
        return !cube.contains("PV3_1") || header.double("EXTVER", fallback: 1) == cube.double("PV3_1", fallback: 1)
    }
}

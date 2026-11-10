// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What an image is, from its header — as a source of the analyses (plan 55
/// 2.10): which HDU holds it, its size, what it looked at, through what,
/// when and for how long, and where its centre is on the sky.
public struct FITSImageFacts: Sendable, Equatable, Codable {
    /// The HDU holding the image, and its name when it has one.
    public var hdu: Int
    public var hduName: String?
    public var width: Int
    public var height: Int
    public var object: String?
    public var filter: String?
    /// DATE-OBS as written, else MJD-OBS.
    public var observed: String?
    public var mjd: Double?
    public var exposureSeconds: Double?
    public var instrument: String?
    public var telescope: String?
    /// The centre's RA and Dec in degrees, when it has a celestial WCS.
    public var centreRA: Double?
    public var centreDec: Double?
    /// Arcseconds per pixel, from the WCS.
    public var pixelScale: Double?

    /// The facts of `file`'s first image, or nil when it holds none.
    public init?(_ file: FITSFile) {
        guard let unit = file.hdus.first(where: \.isImage) else { return nil }
        let header = unit.header
        func text(_ keys: String...) -> String? {
            keys.lazy.compactMap { header.string($0)?.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        }
        func number(_ keys: String...) -> Double? {
            keys.lazy.compactMap { key in header.contains(key) ? header.double(key, fallback: .nan) : nil }.first { $0.isFinite }
        }
        hdu = unit.id
        hduName = text("EXTNAME")
        width = header.naxis1
        height = header.naxis2
        object = text("OBJECT", "OBJNAME", "TARGNAME")
        filter = text("FILTER", "FILTER1", "FILTNAM1", "BAND", "FILTNAME")
        observed = text("DATE-OBS", "DATE_OBS", "DATE-BEG")
        mjd = number("MJD-OBS", "MJD_OBS", "MJD-BEG", "MJD")
        exposureSeconds = number("EXPTIME", "EXPOSURE", "ITIME", "XPOSURE")
        instrument = text("INSTRUME")
        telescope = text("TELESCOP")
        if let wcs = unit.wcs {
            let centre = wcs.pixelToWorld(x: Double(width) / 2 + 0.5, y: Double(height) / 2 + 0.5)
            if centre.ra.isFinite, centre.dec.isFinite {
                centreRA = centre.ra
                centreDec = centre.dec
            }
            let step = wcs.pixelToWorld(x: Double(width) / 2 + 1.5, y: Double(height) / 2 + 0.5)
            let degrees = Self.separation(centre.ra, centre.dec, step.ra, step.dec)
            if degrees.isFinite, degrees > 0 { pixelScale = degrees * 3600 }
        }
    }

    /// The angle between two sky positions, in degrees (haversine).
    static func separation(_ ra1: Double, _ dec1: Double, _ ra2: Double, _ dec2: Double) -> Double {
        let toRadians = Double.pi / 180
        let dDec = (dec2 - dec1) * toRadians, dRA = (ra2 - ra1) * toRadians
        let a = pow(sin(dDec / 2), 2) + cos(dec1 * toRadians) * cos(dec2 * toRadians) * pow(sin(dRA / 2), 2)
        return 2 * asin(min(1, a.squareRoot())) / toRadians
    }
}

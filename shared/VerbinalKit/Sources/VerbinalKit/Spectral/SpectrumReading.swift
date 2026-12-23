// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// One spectrum a file offers. A file can offer several: an ESPaDOnS
/// product holds four (normalized or not, with or without the automatic
/// wavelength correction), and a person picks among them.
public struct SpectrumChoice: Sendable, Equatable, Identifiable {
    /// Stable within the file: "hdu1", "hdu0/2".
    public let id: String
    /// What the person reads: "Normalized", "SCI".
    public let name: String
    public let spectrum: Spectrum1D

    public init(id: String, name: String, spectrum: Spectrum1D) {
        self.id = id
        self.name = name
        self.spectrum = spectrum
    }
}

/// A way a FITS HDU can hold a spectrum. Each reader answers nil for an
/// HDU it does not read, and every one keeps the same contract
/// (`SpectrumReaderConformanceTests`): segments ascending, every array as
/// long as its axis, assumptions said.
public protocol SpectrumReading: Sendable {
    /// For provenance: "FITS table".
    var name: String { get }
    /// Whether `hdu` has this reader's shape, from its header alone — what
    /// opens a file in the viewer for it without reading its data (plan 56).
    func recognises(_ hdu: FITSHDUnit) -> Bool
    /// The same, for a shape that takes more than one of the file's HDUs.
    func recognises(_ hdu: FITSHDUnit, among hdus: [FITSHDUnit]) -> Bool
    func read(_ hdu: FITSHDUnit, in file: FITSFile, data: Data) -> [SpectrumChoice]?
    /// Why an HDU of this reader's shape is not read; nil when it is, or is
    /// not of its shape.
    func refusal(_ hdu: FITSHDUnit) -> SpectrumRefusal?
}

public extension SpectrumReading {
    func refusal(_ hdu: FITSHDUnit) -> SpectrumRefusal? { nil }
    func recognises(_ hdu: FITSHDUnit, among hdus: [FITSHDUnit]) -> Bool { recognises(hdu) }
}

/// Why a file of a reader's shape holds no spectrum it reads, said without
/// language: the app says it in the person's, tools in English.
public enum SpectrumRefusal: Sendable, Equatable {
    /// A WCS axis whose algorithm (FITS Paper III) is not linear or LOG.
    case axisAlgorithm(ctype: String, code: String)
    /// Flux and wavelengths in separate images of one size, a row an order —
    /// CFHT SPIRou's `e` files (plan 61 T4) — that their reader could not read.
    case separateImages(flux: String, wavelength: String, orders: Int)
    /// A cube of one pointing, its spectrum along a spectral axis past the
    /// first — JCMT ACSIS's reduced files (plan 61 T4) — that its reader could not read.
    case onePointingCube(ctype: String, axis: Int, channels: Int)

    public var english: String {
        switch self {
        case .axisAlgorithm(let ctype, let code): "Its axis is \(ctype): Verbinal does not read the \(code) algorithm, only linear and LOG axes."
        case .separateImages(let flux, let wavelength, let orders):
            "It holds a spectrum as separate images, its flux in \(flux) and its wavelengths in \(wavelength), \(orders) orders each, but Spec Viewer could not read it: its wavelengths or values may be missing or unusable."
        case .onePointingCube(let ctype, let axis, let channels):
            "It holds a spectrum as a cube of one pointing, \(channels) channels along \(ctype) on axis \(axis), but Spec Viewer could not read it: its spectral axis could not be made."
        }
    }
}

/// The spectra in a file, by the readers that know its shapes. A new shape
/// is a new reader in `readers`; nothing else changes (plan 55: open/closed).
public enum SpectrumFile {
    /// The text files a spectrum is read from: CSV, ECSV, whitespace columns.
    public static let textExtensions = ["csv", "ecsv", "txt", "dat"]
    /// Every file a spectrum is read from — the open panel's, Storage's and
    /// the router's one list (plan 55 1.5).
    public static let fileExtensions = ["fits", "fit", "fts"] + textExtensions

    /// Moves on whenever a reader reads the same file otherwise: a run's
    /// reuse key holds it with the recipes' code (plan 59 Q7). 2: every
    /// `-LOG` axis, a refused algorithm, the far-ultraviolet guess (plan 59 1.6).
    /// 3: a frequency or velocity cube's wavelengths are vacuum, no longer
    /// "not said"; SPIRou's separate images and one-pointing cubes read (plan 61 T4).
    /// 4: a run's product reads back its source's time and site (plan 68 T6).
    public static let readerVersion = 4

    public static let readers: [any SpectrumReading] = [
        RowsImageSpectrumReader(),
        TableSpectrumReader(),
        WCSImageSpectrumReader(),
        SeparateImagesSpectrumReader(),
        OnePointingCubeSpectrumReader(),
    ]

    /// Every spectrum the file holds, HDU by HDU; FITS or text (CSV, ECSV,
    /// columns). Empty when it holds none.
    public static func read(data: Data, url: URL? = nil) -> [SpectrumChoice] {
        if isFITS(data) {
            guard let file = fits(data: data, url: url) else { return [] }
            return read(file, data: data)
        }
        guard let text = String(data: textHead(data, maxBytes: TextSpectrumReader.maxBytes), encoding: .utf8) else { return [] }
        return TextSpectrumReader().readAll(text: text)
    }

    /// The file parsed, for a caller that asks it several things; nil for
    /// text, and for a FITS file that does not parse.
    public static func fits(data: Data, url: URL? = nil) -> FITSFile? {
        isFITS(data) ? try? FITSParser.parse(from: data, url: url) : nil
    }

    /// `read(data:url:)` of a file already parsed from `data`.
    public static func read(_ file: FITSFile, data: Data) -> [SpectrumChoice] {
        file.hdus.flatMap { hdu in
            readers.lazy.compactMap { $0.read(hdu, in: file, data: data) }.first ?? []
        }
    }

    /// The first `maxBytes` of a text file, ended at its last whole line when
    /// cut: a cut inside a character would leave no UTF-8 at all.
    static func textHead(_ data: Data, maxBytes: Int) -> Data {
        guard data.count > maxBytes else { return data }
        let head = data.prefix(maxBytes)
        return head.lastIndex(of: UInt8(ascii: "\n")).map { head[..<$0] } ?? head
    }

    /// Why a file of a reader's shape holds no spectrum it reads — an axis
    /// algorithm it does not know — or nil.
    public static func whyNot(data: Data, url: URL? = nil) -> SpectrumRefusal? {
        fits(data: data, url: url).flatMap(whyNot)
    }

    public static func whyNot(_ file: FITSFile) -> SpectrumRefusal? {
        file.hdus.lazy.compactMap { hdu in readers.lazy.compactMap { $0.refusal(hdu) }.first }.first
    }

    /// A spectrum held in a shape its reader could not read, said, so the
    /// file is not opened as an image that says nothing true of it — an
    /// image of SPIRou's `FluxAB`, a 1 × 1 picture of a JCMT cube (plan 61
    /// T4): wavelengths that are none, an axis that cannot be made. Nil for
    /// a file a reader reads, and for any other.
    public static func shapeNotRead(data: Data, url: URL? = nil) -> SpectrumRefusal? {
        guard let file = fits(data: data, url: url), let refusal = shapeHeld(file) else { return nil }
        return read(file, data: data).isEmpty ? refusal : nil
    }

    /// The shape a file holds a spectrum in, read or not: `shapeNotRead`
    /// for a caller that has found it reads none.
    public static func shapeHeld(_ file: FITSFile) -> SpectrumRefusal? {
        separateImages(in: file) ?? onePointingCube(in: file)
    }

    /// The first image named `Flux…` with an image `Wave…` of the same name
    /// after it and of its size, a row an order.
    static func separateImages(in file: FITSFile) -> SpectrumRefusal? {
        let images = file.hdus.filter { !$0.isTable && $0.header.naxis == 2 }
        for flux in images {
            guard let name = flux.header.text("EXTNAME"), name.lowercased().hasPrefix("flux") else { continue }
            let wanted = "wave" + name.dropFirst(4).lowercased()
            let shape = (flux.header.naxis1, flux.header.int("NAXIS2"))
            guard let wave = images.first(where: { ($0.header.text("EXTNAME") ?? "").lowercased() == wanted }),
                  (wave.header.naxis1, wave.header.int("NAXIS2")) == shape, shape.0 > 1, shape.1 > 0 else { continue }
            return .separateImages(flux: name, wavelength: wave.header.text("EXTNAME") ?? wanted, orders: shape.1)
        }
        return nil
    }

    /// Spectral CTYPEs of a cube's axis (FITS Paper III), by their first four letters.
    static let cubeSpectralTypes = ["WAVE", "AWAV", "FREQ", "WAVN", "VRAD", "VOPT", "VELO", "ZOPT", "ENER", "BETA", "FELO"]

    /// An image of three or more axes, every one but one of length 1, that
    /// one spectral.
    static func onePointingCube(in file: FITSFile) -> SpectrumRefusal? {
        for hdu in file.hdus where !hdu.isTable {
            guard let axis = OnePointingCubeSpectrumReader.spectralAxis(hdu.header) else { continue }
            let ctype = (hdu.header.text("CTYPE\(axis)") ?? "").uppercased()
            return .onePointingCube(ctype: ctype, axis: axis, channels: hdu.header.int("NAXIS\(axis)"))
        }
        return nil
    }

    static func isFITS(_ data: Data) -> Bool {
        data.count >= 2880 && data.prefix(6) == Data("SIMPLE".utf8)
    }
}

// MARK: - What every reader reads the same way

extension FITSHDUnit {
    /// The points an image of these axis lengths holds; nil for none, or
    /// more than can be counted.
    static func pixelCount(_ lengths: [Int]) -> Int? {
        var count = 1
        for length in lengths {
            let (product, overflow) = count.multipliedReportingOverflow(by: length)
            guard length > 0, !overflow else { return nil }
            count = product
        }
        return lengths.isEmpty ? nil : count
    }

    /// The image's `count` values, scaled, BLANK as NaN; nil when the file
    /// does not hold what its header says.
    func imageValues(count: Int, in data: Data) -> [Double]? {
        guard count > 0, dataOffset >= 0, dataLength >= 0, dataOffset <= data.count - dataLength else { return nil }
        return try? FITSParser.decodeDoubles(data[dataOffset..<(dataOffset + dataLength)], bitpix: header.bitpix, count: count,
                                             blank: header.intIfPresent("BLANK").map(Int64.init),
                                             bscale: header.bscale, bzero: header.bzero)
    }
}

extension FITSHeader {
    /// A card's text with its quotes and padding gone; nil when absent or empty.
    func text(_ key: String) -> String? {
        guard let value = string(key)?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        return value
    }

    /// The program an observation was taken for, as archives write it — HST's
    /// PROPOSID, JWST's PROGRAM, CFHT's RUNID — from the first header that
    /// says (plan 56: a figure says where its data came from).
    public static func program(in headers: [FITSHeader]) -> String? {
        for header in headers {
            for key in ["PROPOSID", "PROGRAM", "RUNID", "PROP_ID", "PROPOSAL"] {
                if let value = header.text(key) { return value }
            }
        }
        return nil
    }

    /// The comment cards' texts, in order.
    var comments: [String] {
        orderedCards.filter { $0.keyword == "COMMENT" }.map { $0.value.trimmingCharacters(in: .whitespaces) }
    }
}

enum SpectrumHeader {
    /// The headers that describe `hdu`: the primary's first, then its own.
    static func headers(of hdu: FITSHDUnit, in file: FITSFile) -> [FITSHeader] {
        let primary = hdu.id == 0 ? [] : (file.hdus.first.map { [$0.header] } ?? [])
        return primary + [hdu.header]
    }

    /// FITS Paper III's standards of rest, as Spec Viewer names them. An axis
    /// that says another, or TOPOCENT, is as observed.
    static let restFrames = ["BARYCENT": "barycentric", "HELIOCEN": "heliocentric", "LSRK": "LSRK", "LSRD": "LSRD",
                             "GALACTOC": "galactocentric", "LOCALGRP": "local group", "CMBDIPOL": "CMB dipole"]

    /// The frame `SPECSYS` says the axis is in, with `VELOSYS` (m/s) beside
    /// it; the HDU's own header before the primary's.
    static func frame(_ headers: [FITSHeader]) -> Spectrum1D.FrameCorrection? {
        for header in headers.reversed() {
            guard let said = header.text("SPECSYS")?.uppercased() else { continue }
            return restFrames[said].map { .init(frame: $0, velocity: header.text("VELOSYS").flatMap(number)) }
        }
        return nil
    }

    /// What a header says of the observation, primary header first, then the HDU's own.
    static func observation(_ headers: [FITSHeader]) -> Spectrum1D.Observation {
        var o = Spectrum1D.Observation()
        func first(_ keys: String...) -> String? {
            for header in headers { for key in keys { if let v = header.text(key) { return v } } }
            return nil
        }
        func number(_ keys: String...) -> Double? {
            for header in headers {
                for key in keys {
                    if let v = header.text(key).flatMap(Self.number) { return v }
                }
            }
            return nil
        }
        func coordinate(_ keys: [String], sexagesimal: (String) -> Double?) -> Double? {
            for header in headers {
                for key in keys {
                    if let v = header.text(key).flatMap({ Self.number($0) ?? sexagesimal($0) }) { return v }
                }
            }
            return nil
        }
        o.object = first("OBJECT", "TARGNAME")
        o.instrument = first("INSTRUME")
        o.telescope = first("TELESCOP")
        o.dateObs = first("DATE-OBS", "DATE_OBS")
        o.program = FITSHeader.program(in: headers)
        o.mjd = number("MJD-OBS", "MJD_OBS", "EXPSTART")
        o.exposure = number("EXPTIME", "EXPOSURE")
        o.temperatureScale = first("TEMPSCAL")
        o.restFrequency = number("RESTFRQ", "RESTFREQ").flatMap { $0 > 0 ? $0 : nil }
        o.restWavelength = number("RESTWAV", "RESTWAVE").flatMap { $0 > 0 ? $0 : nil }
        o.velocityConvention = first("DOPPLER", "VELDEF").flatMap(VelocityConvention.init(doppler:))
        o.sourceFrame = first("SSYSSRC")
        o.frameCorrection = frame(headers)
        let line = [first("MOLECULE"), first("TRANSITI")].compactMap { $0 }.joined(separator: " ")
        o.line = line.isEmpty ? nil : line
        // Only keywords east-positive by definition or by their header's word:
        // SITELONG is west-positive at some observatories.
        o.siteLatitude = number("LATITUDE", "OBSGEO-B")
        o.siteLongitude = number("LONGITUD", "LONGITUDE", "OBSGEO-L")
        o.siteElevation = number("ALTITUDE", "OBSGEO-H")
        o.rightAscension = coordinate(["RA_TARG", "RA", "OBJRA", "OBSRA"], sexagesimal: Sexagesimal.rightAscension)
        o.declination = coordinate(["DEC_TARG", "DEC", "OBJDEC", "OBSDEC"], sexagesimal: Sexagesimal.declination)
        o.resolvingPower = number("SPECRES", "RESOLUTN") ?? first("INSTMODE").flatMap(resolvingPower(in:))
        return o
    }

    /// A card's number, its exponent a `D` too as FITS writes doubles; nil
    /// for any other text, and for NaN or an infinity.
    static func number(_ text: String) -> Double? {
        let written = text.replacingOccurrences(of: "D", with: "E").replacingOccurrences(of: "d", with: "e")
        return Double(written).flatMap { $0.isFinite ? $0 : nil }
    }

    /// "Polarimetry, R=65,000" → 65000.
    static func resolvingPower(in text: String) -> Double? {
        guard let range = text.range(of: #"\bR\s*=\s*([0-9][0-9,]*)"#, options: .regularExpression) else { return nil }
        let digits = text[range].filter(\.isNumber)
        return Double(digits)
    }

    /// Air or vacuum, from the header or a column's name; space telescopes
    /// observe in vacuum; else what the instrument was measured to write.
    static func medium(_ headers: [FITSHeader], columnName: String? = nil, ctype: String? = nil) -> Spectrum1D.Medium {
        statedMedium(headers, columnName: columnName, ctype: ctype) ?? measuredMedium(headers)?.medium ?? .unknown
    }

    /// The words to say beside a medium the file does not state.
    static func mediumTaken(_ headers: [FITSHeader], columnName: String? = nil, ctype: String? = nil) -> String? {
        statedMedium(headers, columnName: columnName, ctype: ctype) == nil ? measuredMedium(headers)?.reason : nil
    }

    private static func statedMedium(_ headers: [FITSHeader], columnName: String?, ctype: String?) -> Spectrum1D.Medium? {
        let name = (columnName ?? "").uppercased()
        if name.contains("AIR") || ctype?.uppercased().hasPrefix("AWAV") == true { return .air }
        if name.contains("VAC") || ctype?.uppercased().hasPrefix("WAVE") == true { return .vacuum }
        for header in headers {
            if let said = header.text("AIRORVAC")?.lowercased() ?? header.text("VACUUM")?.lowercased() {
                if said.hasPrefix("air") || said == "f" { return .air }
                if said.hasPrefix("vac") || said == "t" { return .vacuum }
            }
        }
        let space = ["HST", "JWST", "SPITZER", "IUE", "FUSE", "GALEX", "EUCLID", "ROMAN", "GAIA"]
        if let telescope = headers.lazy.compactMap({ $0.text("TELESCOP")?.uppercased() }).first,
           space.contains(where: { telescope.hasPrefix($0) }) { return .vacuum }
        return nil
    }

    /// Instruments whose pipeline writes no medium, measured on their own
    /// products. ESPaDOnS (Upena, Libre-ESpRIT) writes air: Hα and Na D of
    /// Procyon, ε Eri, 61 Cyg A and β Vir, at their catalogue velocities, sat
    /// 0 to 4 km/s from their air wavelengths and 82 from the vacuum ones
    /// (plan 55, 2026-11-11); NARVAL shares the pipeline but was not measured.
    /// SPIRou (APERO) writes vacuum: Gl 251's K I 12432, 12522 and Al I 13123,
    /// 13150 in `2362486e.fits` sat at +14.3 to +15.1 km/s topocentric taken as
    /// vacuum — +22.4 with its BERV, the star's RV — and at +96 to +97 as air
    /// (plan 65, 2026-11-13, on CANFAR).
    static let measuredMedia: [String: Spectrum1D.Medium] = ["ESPADONS": .air, "SPIROU": .vacuum]

    /// The medium an instrument was measured to write, with the words that say
    /// it was taken, not read.
    static func measuredMedium(_ headers: [FITSHeader]) -> (medium: Spectrum1D.Medium, reason: String)? {
        guard let instrument = headers.lazy.compactMap({ $0.text("INSTRUME") }).first,
              let medium = measuredMedia[instrument.uppercased()] else { return nil }
        return (medium, "\(medium.rawValue) — what \(instrument) products were measured to be in")
    }

    /// "Heliocentric velocity of observer towards star : -24.324 km/s"
    /// after "Correcting wavelength scale from Earth motion": the correction
    /// Libre-ESpRIT applied.
    static func frameCorrection(_ comments: [String]) -> Spectrum1D.FrameCorrection? {
        guard comments.contains(where: { $0.localizedCaseInsensitiveContains("correcting wavelength scale") }),
              let line = comments.first(where: { $0.localizedCaseInsensitiveContains("heliocentric velocity") }),
              let colon = line.lastIndex(of: ":") else { return nil }
        let number = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            .components(separatedBy: " ").first.flatMap(Double.init)
        return number.map { Spectrum1D.FrameCorrection(frame: "heliocentric", velocity: $0 * 1000) }
    }
}

/// The unit of a spectral axis whose file names none — always said as an
/// assumption. The instrument first (what its pipeline writes), then the
/// values' size; nil when neither tells.
enum SpectralUnitGuess {
    static let instrumentUnits: [String: SpectralUnit] = [
        "ESPADONS": .nanometres, "NARVAL": .nanometres, "SPIROU": .nanometres,
        "STIS": .angstroms, "COS": .angstroms, "FOS": .angstroms, "GHRS": .angstroms,
    ]

    /// Telescopes of the far ultraviolet: their Å near 950 are never nm (plan 59 S8).
    static let farUltraviolet: Set<String> = ["FUSE", "HUT", "IUE", "GALEX", "EUVE", "ORFEUS"]

    static func guess(values: [Double], instrument: String?, telescope: String? = nil) -> (unit: SpectralUnit, reason: String)? {
        if let instrument, let unit = instrumentUnits[instrument.uppercased()] {
            return (unit, "\(unit.label) — what \(instrument) products are written in")
        }
        if let telescope, farUltraviolet.contains(telescope.uppercased()) {
            return (.angstroms, "Å — \(telescope) observes the far ultraviolet, written in Å")
        }
        let finite = values.filter { $0.isFinite && $0 > 0 }.sorted()
        guard !finite.isEmpty else { return nil }
        let median = finite[finite.count / 2]
        let unit: SpectralUnit
        switch median {
        case 3000..<50_000: unit = .angstroms
        case 90..<1000: unit = .nanometres
        case 0.1..<40: unit = .micrometres
        default: return nil
        }
        return (unit, "\(unit.label) — the file names no unit, and values near \(Int(median.rounded())) read as \(unit.label)")
    }
}

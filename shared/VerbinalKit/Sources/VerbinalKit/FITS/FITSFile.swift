// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A parsed FITS file containing one or more HDUs.
public struct FITSFile: Sendable {
    public let url: URL
    public let hdus: [FITSHDUnit]

    public init(url: URL, hdus: [FITSHDUnit]) {
        self.url = url
        self.hdus = hdus
    }

    /// First image HDU (NAXIS >= 2).
    public var firstImageHDU: FITSHDUnit? {
        hdus.first(where: \.isImage)
    }
}

/// A single Header-Data Unit.
public struct FITSHDUnit: Sendable, Identifiable {
    public let id: Int // HDU index
    public let header: FITSHeader
    public let dataOffset: Int     // byte offset in file
    public let dataLength: Int     // byte length of data segment
    public let wcs: FITSWCSTransform?
    /// Where the header's first card is — its cards run to `dataOffset`.
    public let headerOffset: Int
    /// For a tile-compressed image, where its tiles are; `header` is then the
    /// image's own header, not the table's.
    public let compression: TileCompression.Layout?

    public init(id: Int, header: FITSHeader, dataOffset: Int, dataLength: Int, wcs: FITSWCSTransform?, headerOffset: Int = 0,
                compression: TileCompression.Layout? = nil) {
        self.id = id
        self.header = header
        self.dataOffset = dataOffset
        self.dataLength = dataLength
        self.wcs = wcs
        self.headerOffset = headerOffset
        self.compression = compression
    }

    /// A tile-compressed image (fpack).
    public var isCompressed: Bool { compression != nil }

    /// A table's rows are not pixels: an `_x1d` read as an image was a blank
    /// 38946×1 picture (QA N1). A compressed image's header is the image's.
    public var isTable: Bool {
        let xtension = header.string("XTENSION") ?? ""
        return xtension.hasPrefix("BINTABLE") || xtension.hasPrefix("TABLE")
    }

    public var isBinaryTable: Bool { (header.string("XTENSION") ?? "").hasPrefix("BINTABLE") }

    public var isImage: Bool { !isTable && header.naxis >= 2 && header.naxis1 > 0 && header.naxis2 > 0 }

    /// What this HDU holds, with its name: "a binary table (SCI)". "Not an
    /// image HDU" left a table unnamed (QA 76-F-2).
    public var whatItHolds: String {
        let name = header.string("EXTNAME").map { " (\($0))" } ?? ""
        if isBinaryTable { return "a binary table\(name)" }
        if isTable { return "an ASCII table\(name)" }
        if isImage { return "an image\(name)" }
        if header.naxis == 1 { return "one row of \(header.naxis1) values\(name)" }
        return "a header with no data\(name)"
    }

    public var label: String {
        if isTable { return "HDU \(id) [table\(header.string("EXTNAME").map { " \($0)" } ?? "")]" }
        return "HDU \(id)\(isImage ? " [\(header.naxis1)×\(header.naxis2)]" : "")"
    }
}

/// Render parameters (value type, drives Metal uniforms).
public struct FITSRenderParams: Sendable, Equatable {
    public var minCut: Float = 0
    public var maxCut: Float = 1
    public var stretch: StretchMode = .linear
    public var colormap: ColormapType = .grayscale

    public init(minCut: Float = 0, maxCut: Float = 1, stretch: StretchMode = .linear, colormap: ColormapType = .grayscale) {
        self.minCut = minCut
        self.maxCut = maxCut
        self.stretch = stretch
        self.colormap = colormap
    }

    public enum StretchMode: String, CaseIterable, Identifiable, Sendable {
        case linear, log, sqrt, squared, asinh
        public var id: String { rawValue }
    }

    public enum ColormapType: String, CaseIterable, Identifiable, Sendable {
        case grayscale, inverted, heat, cool, viridis, inferno, magma, plasma
        public var id: String { rawValue }
    }
}

/// Viewport state (value type).
public struct FITSViewport: Sendable, Equatable {
    public var zoom: Double = 1.0
    public var panX: Double = 0
    public var panY: Double = 0
    public var rotation: Double = 0 // radians
    public var flipX: Bool = false   // horizontal mirror for parity-flipped WCS

    public init(zoom: Double = 1.0, panX: Double = 0, panY: Double = 0, rotation: Double = 0, flipX: Bool = false) {
        self.zoom = zoom
        self.panX = panX
        self.panY = panY
        self.rotation = rotation
        self.flipX = flipX
    }
}

/// Sky position with RA and Dec (degrees). Sendable value type for safe cross-actor use.
public struct WorldPosition: Sendable {
    public let ra: Double
    public let dec: Double

    public init(ra: Double, dec: Double) {
        self.ra = ra
        self.dec = dec
    }
}

public enum FITSError: LocalizedError {
    case invalidFile(String)
    case unsupportedBitpix(Int)
    case noImageHDU
    /// The file is gzip, whatever its name says (`Gzip.holds`).
    case gzipCompressed(name: String?)

    public var errorDescription: String? {
        switch self {
        case .invalidFile(let msg): return "Invalid FITS: \(msg)"
        case .unsupportedBitpix(let bp): return "Unsupported BITPIX: \(bp)"
        case .noImageHDU: return "No image HDU found"
        case .gzipCompressed(let name): return Gzip.refusal(name ?? "The file")
        }
    }
}

/// gzip's own first bytes, 1f 8b: a `.fits.gz`, or a file CADC sends
/// compressed under its uncompressed name — an ESPaDOnS `1941103i.fits` of
/// 2016 was "nothing Spec Viewer can read" (QA 76 V2). Verbinal reads no
/// gzip, so such a file is said to be one.
public enum Gzip {
    public static func holds(_ data: Data) -> Bool {
        data.count >= 2 && data[data.startIndex] == 0x1f && data[data.startIndex + 1] == 0x8b
    }

    /// Whether `name` is a gzip file by its name (`.gz`).
    public static func named(_ name: String) -> Bool { name.lowercased().hasSuffix(".gz") }

    /// What is said of `name`, a gzip file, in English as the tools say it.
    public static func refusal(_ name: String) -> String {
        "\(name) is compressed with gzip, and Verbinal opens files only uncompressed"
    }
}

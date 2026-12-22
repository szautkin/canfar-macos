// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// A box of an image's pixels: 0-based, `x0..<x1` × `y0..<y1`, rows as
/// stored (row 0 first, FITS's y = 1).
public struct PixelBox: Equatable, Hashable, Sendable {
    public let x0: Int, y0: Int, x1: Int, y1: Int

    public init(x0: Int, y0: Int, x1: Int, y1: Int) {
        self.x0 = x0
        self.y0 = y0
        self.x1 = x1
        self.y1 = y1
    }

    public var width: Int { x1 - x0 }
    public var height: Int { y1 - y0 }

    /// The pixels a sky region covers on an image, clamped to it — the
    /// pixel box around the region, as SODA returns (a circle comes back as
    /// its square). Nil when the region misses the image.
    public static func around(_ region: SkyRegion, wcs: FITSWCSTransform, width: Int, height: Int) -> PixelBox? {
        // Near a projection's horizon a point can come out at infinity, or past
        // what an Int holds: left out, and clamped before the conversion.
        let points = (region.outline() + [region.centre]).compactMap { wcs.worldToPixel(ra: $0.ra, dec: $0.dec) }
            .filter { $0.x.isFinite && $0.y.isFinite }
        guard !points.isEmpty, let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return nil }
        // Pixel i covers i − ½ … i + ½.
        func edge(_ value: Double, _ extra: Double, _ size: Int) -> Int {
            Int(min(max((value + 0.5).rounded(.down) + extra, 0), Double(size)))
        }
        let x0 = edge(minX, 0, width), x1 = edge(maxX, 1, width)
        let y0 = edge(minY, 0, height), y1 = edge(maxY, 1, height)
        guard x0 < x1, y0 < y1 else { return nil }
        return PixelBox(x0: x0, y0: y0, x1: x1, y1: y1)
    }
}

/// Cutting a FITS file on this computer: the chosen images' pixel boxes
/// copied byte for byte — same BITPIX, BSCALE, BZERO and BLANK — under
/// their own header cards with the geometry rewritten (NAXIS, CRPIX, the
/// IRAF LTV/LTM that map back to the whole image), a HISTORY line, and new
/// CHECKSUM and DATASUM. SIP stays valid: it is relative to CRPIX. A cut
/// of a multi-extension file keeps its primary header and the cut images
/// as extensions.
public enum FITSCutter {

    /// One image of the file, and the box of it the cut keeps — for a
    /// cube, the channels too (all of them when nil).
    public struct Part: Equatable, Sendable {
        public let index: Int
        public let name: String
        public let box: PixelBox
        public var channels: Range<Int>? = nil
    }

    public enum Failure: Error, Equatable {
        case noImage
        case offImage
        case unknownImage(String, available: [String])
        /// A band asked of a cube whose spectral axis says no wavelength.
        case noWavelengths
        /// No channel of the cube is in the band.
        case outsideBand
        case unreadable(String)

        /// English, for agents and logs.
        public var message: String {
            switch self {
            case .noImage: return "the file has no image to cut: a 2-D image or cube, or an integer RICE_1 fpack image, with standard (not guessed) sky coordinates"
            case .offImage: return "the region falls on none of the file's images"
            case .unknownImage(let name, let available): return "the file has no image \(name); it has \(available.joined(separator: ", "))"
            case .noWavelengths: return "the cube's spectral axis gives no wavelengths to cut a band by"
            case .outsideBand: return "no channel of the cube is in that wavelength range"
            case .unreadable(let why): return "the file could not be cut: \(why)"
            }
        }
    }

    /// The images a local cut can take, with a WCS: 2-D images and cubes,
    /// and fpack RICE_1 integer images (decoded a tile at a time). A WCS
    /// guessed from RA and DEC cards is none: a cut has no CRPIX to move, and
    /// would be read as looking where the whole image does.
    public static func images(of file: FITSFile) -> [FITSHDUnit] {
        file.hdus.filter { hdu in
            guard hdu.isImage, let wcs = hdu.wcs, !wcs.isApproximate else { return false }
            guard hdu.isCompressed else { return (2...3).contains(hdu.header.naxis) }
            return hdu.header.naxis == 2 && hdu.compression?.algorithm == "RICE_1"
                && [8, 16, 32].contains(hdu.header.bitpix)
        }
    }

    /// Each channel's wavelength in metres, for a cube whose axis gives them.
    public static func wavelengths(of hdu: FITSHDUnit) -> [Double]? {
        let depth = hdu.header.int("NAXIS3")
        guard hdu.header.naxis == 3, depth > 0, depth <= FITSLimits.maxChannels else { return nil }
        let axis = SpectralWCS.fromHeader(hdu.header)
        // A -TAB axis keeps its wavelengths in a table: CRVAL and CDELT only index it.
        guard !axis.ctype.uppercased().hasSuffix("-TAB") else { return nil }
        let values = (0..<depth).compactMap { axis.wavelengthMetres(atChannel: $0) }
        return values.count == depth ? values : nil
    }

    /// The channels of a cube whose wavelengths are in `band` (metres; nil at an open end).
    static func channels(of hdu: FITSHDUnit, band: (min: Double?, max: Double?)) throws(Failure) -> Range<Int>? {
        guard hdu.header.naxis == 3, band.min != nil || band.max != nil else { return nil }
        guard let wavelengths = wavelengths(of: hdu) else { throw .noWavelengths }
        let inside = wavelengths.indices.filter { i in
            (band.min.map { wavelengths[i] >= $0 } ?? true) && (band.max.map { wavelengths[i] <= $0 } ?? true)
        }
        guard let first = inside.min(), let last = inside.max() else { throw .outsideBand }
        return first..<(last + 1)
    }

    /// How an image is named to a person or an agent: "SCI,1", "ccd07", or
    /// its index when it has no name.
    public static func name(of hdu: FITSHDUnit) -> String {
        guard let extname = hdu.header.string("EXTNAME"), !extname.isEmpty else { return "\(hdu.id)" }
        return hdu.header.contains("EXTVER") ? "\(extname),\(hdu.header.int("EXTVER"))" : extname
    }

    /// The images `region` falls on and their boxes — those named, or
    /// every image it falls on when none are.
    public static func plan(_ file: FITSFile, region: SkyRegion, images named: [String] = [],
                            band: (min: Double?, max: Double?) = (nil, nil)) throws(Failure) -> [Part] {
        let candidates = images(of: file)
        guard !candidates.isEmpty else { throw .noImage }
        let chosen: [FITSHDUnit]
        if named.isEmpty {
            chosen = candidates
        } else {
            var seen: Set<String> = []
            chosen = try named.filter { seen.insert($0).inserted }.map { wanted throws(Failure) -> FITSHDUnit in
                guard let hdu = candidates.first(where: { name(of: $0) == wanted }) else {
                    throw .unknownImage(wanted, available: candidates.map(name(of:)))
                }
                return hdu
            }
        }
        var parts: [Part] = []
        for hdu in chosen {
            guard let wcs = hdu.wcs,
                  let box = PixelBox.around(region, wcs: wcs, width: hdu.header.naxis1, height: hdu.header.naxis2) else { continue }
            parts.append(Part(index: hdu.id, name: name(of: hdu), box: box, channels: try channels(of: hdu, band: band)))
        }
        guard !parts.isEmpty else { throw .offImage }
        return parts
    }

    /// The cut file's bytes. `data` is the whole file `file` was read from.
    public static func cut(_ data: Data, file: FITSFile, parts: [Part], history: String) throws(Failure) -> Data {
        guard !parts.isEmpty else { throw .offImage }
        var out = Data()
        let primaryIsCut = parts.contains { $0.index == 0 }
        let onlyPrimary = parts.count == 1 && primaryIsCut
        if !primaryIsCut {
            guard let primary = file.hdus.first else { throw .unreadable("no primary header") }
            appendBlock(cards: dataless(try cards(of: primary, in: data)), data: Data(), to: &out)
        }
        for part in parts.sorted(by: { $0.index < $1.index }) {
            guard let hdu = file.hdus.first(where: { $0.id == part.index }) else { throw .unreadable("no HDU \(part.index)") }
            let written = hdu.isCompressed ? uncompressedCards(try cards(of: hdu, in: data), hdu: hdu) : try cards(of: hdu, in: data)
            var header = rewrite(written, hdu: hdu, box: part.box, channels: part.channels, history: history)
            if hdu.id == 0 && !onlyPrimary {
                header = setting("EXTEND", to: "T", in: header, after: hdu.header.naxis == 3 ? "NAXIS3" : "NAXIS2")
            }
            appendBlock(cards: header, data: try pixels(of: hdu, box: part.box, channels: part.channels, in: data), to: &out)
        }
        return out
    }

    // MARK: - Companions

    /// How far apart two grids may put one pixel, in pixels, and still be one grid.
    public static let sameGridTolerance = 0.01

    /// Whether two images lie on the same pixels: the same size along every
    /// axis, the same sky at each point of a 3 × 3 grid across them to a
    /// hundredth of a pixel, and a cube's first and last planes at the same
    /// wavelengths. Compared as the sky each pixel is at, not card by card —
    /// one file may write the grid with CD, the other with PC and CDELT.
    public static func sameGrid(_ a: FITSHDUnit, _ b: FITSHDUnit) -> Bool {
        guard a.header.naxis == b.header.naxis,
              (1...max(a.header.naxis, 1)).allSatisfy({ a.header.int("NAXIS\($0)") == b.header.int("NAXIS\($0)") }),
              let wa = a.wcs, let wb = b.wcs, wa.pixelScaleArcsec > 0 else { return false }
        let tolerance = sameGridTolerance * wa.pixelScaleArcsec / 3600
        let w = Double(a.header.naxis1 - 1), h = Double(a.header.naxis2 - 1)
        for x in [0, w / 2, w] {
            for y in [0, h / 2, h] {
                let p = wa.pixelToWorld(x: x, y: y), q = wb.pixelToWorld(x: x, y: y)
                let apart = SkyGeometry.distance(SkyPoint(ra: p.ra, dec: p.dec), SkyPoint(ra: q.ra, dec: q.dec))
                guard apart <= tolerance else { return false }   // NaN too
            }
        }
        guard a.header.naxis == 3 else { return true }
        let la = wavelengths(of: a), lb = wavelengths(of: b)
        guard let la, let lb, let firstA = la.first, let lastA = la.last, let firstB = lb.first, let lastB = lb.last else {
            return la == nil && lb == nil
        }
        let channel = abs(lastA - firstA) / Double(max(la.count - 1, 1))
        return abs(firstA - firstB) <= sameGridTolerance * channel && abs(lastA - lastB) <= sameGridTolerance * channel
    }

    /// For each image of `file` a cut takes, the companion's image on the
    /// same pixels — the one image of each when each has one, else the one
    /// at the same HDU — or why it cannot be cut with it.
    public static func companionImages(of file: FITSFile, in companion: FITSFile) -> Result<[Int: Int], CompanionProblem> {
        let mine = images(of: file), theirs = images(of: companion)
        guard !theirs.isEmpty else { return .failure(.noImage) }
        var map: [Int: Int] = [:]
        for image in mine {
            let twin = mine.count == 1 && theirs.count == 1 ? theirs[0] : theirs.first { $0.id == image.id }
            guard let twin else { return .failure(.noImageLike(name(of: image))) }
            guard sameGrid(image, twin) else { return .failure(.otherGrid(name(of: twin))) }
            map[image.id] = twin.id
        }
        return .success(map)
    }

    /// Why a companion cannot be cut with a file.
    public enum CompanionProblem: Error, Equatable, Sendable {
        case noImage
        case noImageLike(String)
        case otherGrid(String)

        public var message: String {
            switch self {
            case .noImage: return "it has no image with sky coordinates to cut"
            case .noImageLike(let name): return "it has no image like \(name) of the file cut"
            case .otherGrid(let name): return "its image \(name) is not on the same pixels as the file cut, so the same box would not be the same sky"
            }
        }
    }

    /// `parts` of a file as the same boxes of a companion's images.
    public static func companionParts(_ parts: [Part], images map: [Int: Int], in companion: FITSFile) -> [Part] {
        parts.compactMap { part in
            guard let index = map[part.index], let hdu = companion.hdus.first(where: { $0.id == index }) else { return nil }
            return Part(index: index, name: name(of: hdu), box: part.box, channels: part.channels)
        }
    }

    // MARK: - Cards

    /// The header's own card images, END excluded.
    static func cards(of hdu: FITSHDUnit, in data: Data) throws(Failure) -> [String] {
        guard hdu.headerOffset >= 0, hdu.dataOffset <= data.count, hdu.headerOffset < hdu.dataOffset else {
            throw .unreadable("the header is outside the file")
        }
        var cards: [String] = []
        var at = hdu.headerOffset
        while at + 80 <= hdu.dataOffset {
            // A byte that is not FITS's printable ASCII keeps its place as one that is.
            let card = String(decoding: data[at..<(at + 80)].map { printable(UInt32($0)) }, as: UTF8.self)
            if card.hasPrefix("END") && card.dropFirst(3).allSatisfy({ $0 == " " }) { return cards }
            cards.append(card)
            at += 80
        }
        throw .unreadable("the header has no END")
    }

    /// A card is 80 bytes, so each character has to be one: space for a
    /// control, `?` for anything past ASCII.
    private static func printable(_ scalar: UInt32) -> UInt8 {
        scalar < 0x20 ? 0x20 : scalar < 0x7F ? UInt8(scalar) : 0x3F
    }

    /// `text` as one card: printable ASCII, cut or filled to 80.
    private static func fixed(_ text: String) -> String {
        let bytes = text.unicodeScalars.prefix(80).map { printable($0.value) }
        return String(decoding: bytes, as: UTF8.self).padding(toLength: 80, withPad: " ", startingAt: 0)
    }

    static func keyword(of card: String) -> String {
        String(card.prefix(8)).trimmingCharacters(in: .whitespaces)
    }

    /// A value card, fixed format: numbers right-justified to column 30.
    static func card(_ keyword: String, _ value: String, _ comment: String = "") -> String {
        let key = keyword.padding(toLength: 8, withPad: " ", startingAt: 0)
        let isString = value.hasPrefix("'")
        var text = key + "= " + (isString ? value.padding(toLength: max(20, value.count), withPad: " ", startingAt: 0)
                                          : String(repeating: " ", count: max(0, 20 - value.count)) + value)
        if !comment.isEmpty { text += " / " + comment }
        return fixed(text)
    }

    static func number(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e15 ? String(format: "%.1f", value) : "\(value)".uppercased()
    }

    /// `cards` with `keyword` set to `value`: in place when present,
    /// otherwise after `after` (or before the end).
    static func setting(_ keyword: String, to value: String, in cards: [String], after: String? = nil, comment: String = "") -> [String] {
        var cards = cards
        if let i = cards.firstIndex(where: { self.keyword(of: $0) == keyword }) {
            cards[i] = card(keyword, value, comment.isEmpty ? existingComment(cards[i]) : comment)
        } else if let after, let i = cards.lastIndex(where: { self.keyword(of: $0) == after }) {
            cards.insert(card(keyword, value, comment), at: i + 1)
        } else {
            cards.append(card(keyword, value, comment))
        }
        return cards
    }

    private static func existingComment(_ card: String) -> String {
        guard let slash = card.range(of: " / ") else { return "" }
        return String(card[slash.upperBound...]).trimmingCharacters(in: .whitespaces)
    }

    /// The header of a cut image: its size, where its reference pixel now
    /// is, how its pixels map back to the whole image, and what was done.
    static func rewrite(_ original: [String], hdu: FITSHDUnit, box: PixelBox, channels: Range<Int>? = nil, history: String) -> [String] {
        let h = hdu.header
        var cards = original.filter { !["CHECKSUM", "DATASUM"].contains(keyword(of: $0)) }
        cards = setting("NAXIS1", to: "\(box.width)", in: cards)
        cards = setting("NAXIS2", to: "\(box.height)", in: cards)
        // Every WCS's reference pixel, the primary and the alternates (CRPIX1A…).
        for card in cards {
            let key = keyword(of: card)
            guard isReferencePixel(key, axis: 1) || isReferencePixel(key, axis: 2) else { continue }
            let shift = Double(key.hasPrefix("CRPIX1") ? box.x0 : box.y0)
            cards = setting(key, to: number(h.double(key) - shift), in: cards)
        }
        let hadLTV = h.contains("LTV1") || h.contains("LTV2")
        cards = setting("LTV1", to: number(h.double("LTV1") - Double(box.x0)), in: cards, comment: hadLTV ? "" : "offset of this cutout in the image")
        cards = setting("LTV2", to: number(h.double("LTV2") - Double(box.y0)), in: cards)
        if !h.contains("LTM1_1") { cards = setting("LTM1_1", to: "1.0", in: cards) }
        if !h.contains("LTM2_2") { cards = setting("LTM2_2", to: "1.0", in: cards) }
        var section = "[\(box.x0 + 1):\(box.x1),\(box.y0 + 1):\(box.y1)"
        if let channels {
            cards = setting("NAXIS3", to: "\(channels.count)", in: cards)
            if h.contains("LTV3") {
                cards = setting("LTV3", to: number(h.double("LTV3") - Double(channels.lowerBound)), in: cards)
            }
            for card in cards where isReferencePixel(keyword(of: card), axis: 3) {
                let key = keyword(of: card)
                cards = setting(key, to: number(h.double(key) - Double(channels.lowerBound)), in: cards)
            }
            section += ",\(channels.lowerBound + 1):\(channels.upperBound)"
        } else if h.naxis == 3 {
            section += ",*"
        }
        cards.append(fixed("HISTORY \(history) \(section)]"))
        return cards
    }

    /// `CRPIXn`, or an alternate's `CRPIXnA`…`Z` — not `CRPIX10`, another axis.
    private static func isReferencePixel(_ key: String, axis: Int) -> Bool {
        let name = "CRPIX\(axis)"
        guard key.hasPrefix(name) else { return false }
        let letter = key.dropFirst(name.count)
        return letter.isEmpty || (letter.count == 1 && letter.allSatisfy { ("A"..."Z").contains($0) })
    }

    /// The image a tile-compressed table holds, as its own header: its
    /// shape from the image's header, then the table's cards as written,
    /// each by its fate in the convention (`TileCompression.fate`) — ZBLANK
    /// the BLANK, the table's structure gone, a real keyword such as ZD kept.
    static func uncompressedCards(_ table: [String], hdu: FITSHDUnit) -> [String] {
        let h = hdu.header
        var cards = [card("XTENSION", "'IMAGE   '", "image extension"), card("BITPIX", "\(h.bitpix)"), card("NAXIS", "\(h.naxis)")]
        cards += (1...max(h.naxis, 1)).map { card("NAXIS\($0)", "\(h.int("NAXIS\($0)"))") }
        cards += [card("PCOUNT", "0"), card("GCOUNT", "1")]
        for original in table {
            switch TileCompression.fate(of: FITSParser.parseCard(original)) {
            case .keep: cards.append(original)
            case .rename(let name): cards.append(name.padding(toLength: 8, withPad: " ", startingAt: 0) + original.dropFirst(8))
            case .drop: continue
            }
        }
        return cards
    }

    /// A primary header with no data: its keywords, without the image's shape.
    static func dataless(_ original: [String]) -> [String] {
        let dropped: Set<String> = ["BSCALE", "BZERO", "BLANK", "CHECKSUM", "DATASUM"]
        var cards = original.filter { card in
            let key = keyword(of: card)
            return !dropped.contains(key) && !(key.hasPrefix("NAXIS") && key != "NAXIS")
        }
        cards = setting("NAXIS", to: "0", in: cards)
        return setting("EXTEND", to: "T", in: cards, after: "NAXIS")
    }

    // MARK: - Pixels and blocks

    static func pixels(of hdu: FITSHDUnit, box: PixelBox, channels: Range<Int>? = nil, in data: Data) throws(Failure) -> Data {
        if hdu.isCompressed {
            // Only the tiles the box touches are decoded; the cut is written
            // plain, at the image's own width (its BITPIX is ZBITPIX).
            let values: [Int32]
            do { values = try FITSDecompressor.storedValues(from: data, hdu: hdu, box: box) } catch {
                throw .unreadable(error.localizedDescription)
            }
            let bytes = hdu.header.bitpix / 8
            var out = Data(capacity: values.count * bytes)
            for value in values {
                switch bytes {
                case 1: out.append(UInt8(truncatingIfNeeded: value))
                case 2: withUnsafeBytes(of: Int16(truncatingIfNeeded: value).bigEndian) { out.append(contentsOf: $0) }
                default: withUnsafeBytes(of: value.bigEndian) { out.append(contentsOf: $0) }
                }
            }
            return out
        }
        let width = hdu.header.naxis1, height = hdu.header.naxis2
        let bpp = abs(hdu.header.bitpix) / 8
        let depth = hdu.header.naxis == 3 ? hdu.header.int("NAXIS3") : 1
        let planes = channels ?? 0..<depth
        guard bpp > 0, depth > 0, planes.lowerBound >= 0, planes.upperBound <= depth,
              box.x0 >= 0, box.y0 >= 0, box.x0 <= box.x1, box.y0 <= box.y1, box.x1 <= width, box.y1 <= height else {
            throw .unreadable("the box is outside the image")
        }
        // What the header says the image holds has to be in the file.
        let (rowLength, rowOverflow) = width.multipliedReportingOverflow(by: bpp)
        let (planeLength, planeOverflow) = rowLength.multipliedReportingOverflow(by: height)
        let (length, lengthOverflow) = planeLength.multipliedReportingOverflow(by: depth)
        guard !rowOverflow, !planeOverflow, !lengthOverflow,
              hdu.dataOffset >= 0, length <= data.count - hdu.dataOffset else {
            throw .unreadable("the image's data is shorter than its header says")
        }
        var out = Data(capacity: box.width * box.height * bpp * planes.count)
        for z in planes {
            for y in box.y0..<box.y1 {
                let start = hdu.dataOffset + z * planeLength + y * rowLength + box.x0 * bpp
                out.append(data[start..<(start + box.width * bpp)])
            }
        }
        return out
    }

    /// One HDU: header cards with CHECKSUM and DATASUM, END, padding, data.
    static func block(cards: [String], data: Data) -> Data {
        var out = Data()
        appendBlock(cards: cards, data: data, to: &out)
        return out
    }

    /// `block` written at the end of `out`, the pixels copied once.
    private static func appendBlock(cards: [String], data: Data, to out: inout Data) {
        // The zeros that fill out the last block add nothing to the sum.
        let dataSum = FITSChecksum.sum(data)
        var withSums = cards + [card("CHECKSUM", "'0000000000000000'", "HDU checksum"),
                                card("DATASUM", "'\(dataSum)'", "data unit checksum")]
        let headerSum = FITSChecksum.sum(headerBytes(withSums))
        let checksum = FITSChecksum.encode(FITSChecksum.add(headerSum, dataSum))
        withSums[withSums.count - 2] = card("CHECKSUM", "'\(checksum)'", "HDU checksum")
        out += headerBytes(withSums)
        out += data
        let remainder = data.count % 2880
        if remainder != 0 { out.append(Data(repeating: 0, count: 2880 - remainder)) }
    }

    private static func headerBytes(_ cards: [String]) -> Data {
        var bytes = Data((cards + ["END".padding(toLength: 80, withPad: " ", startingAt: 0)]).joined().utf8)
        let remainder = bytes.count % 2880
        if remainder != 0 { bytes.append(Data(repeating: 0x20, count: 2880 - remainder)) }
        return bytes
    }
}

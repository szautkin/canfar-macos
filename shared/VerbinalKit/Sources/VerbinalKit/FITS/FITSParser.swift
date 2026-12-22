// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Accelerate

/// Stream-based FITS file parser. Block-aligned (2880 bytes per FITS spec).
public enum FITSParser {
    private static let blockSize = 2880
    private static let cardSize = 80
    private static let cardsPerBlock = blockSize / cardSize // 36

    /// Parse a FITS file into HDUs from a URL.
    public static func parse(url: URL) throws -> FITSFile {
        let data = try Gzip.mapped(url)
        return try parse(from: data, url: url)
    }

    /// Parse FITS from pre-loaded data (avoids double file load): a file's
    /// bytes as `Gzip.mapped` reads them. The HDUs' offsets are into `data`,
    /// so a gzip is never uncompressed here, out of its reader's sight.
    public static func parse(from data: Data, url: URL? = nil) throws -> FITSFile {
        if Gzip.holds(data) { throw FITSError.gzipCompressed(name: url?.lastPathComponent) }
        // Offsets count from the first byte, which in a slice is not index 0.
        let data = data.startIndex == 0 ? data : Data(data)
        // A text file named .fits, and a FITS file cut short, were "No image HDU found" (QA 79 F-B5b).
        guard data.starts(with: Data("SIMPLE".utf8)) else { throw FITSError.notFITS(name: url?.lastPathComponent) }
        let fileURL = url ?? URL(fileURLWithPath: "/unknown.fits")
        var offset = 0
        var hdus: [FITSHDUnit] = []
        var hduIndex = 0

        while offset <= data.count - blockSize {
            // Try to parse next HDU header. Stop if we hit padding or invalid data.
            let header: FITSHeader
            let headerEndOffset: Int
            do {
                (header, headerEndOffset) = try parseHeader(data: data, from: offset)
            } catch {
                // Trailing padding or non-standard block — stop parsing, not an error
                break
            }
            let dataOffset = headerEndOffset

            // Calculate data length per the FITS 4.4.1 formula:
            //   (|BITPIX|/8) × max(1, GCOUNT) × (PCOUNT + ∏ NAXISi)
            // PCOUNT is the heap size in bytes for a (tile-compressed) BINTABLE;
            // omitting it advances the next-HDU offset into the middle of the
            // heap and silently drops every trailing extension in a
            // multi-extension fpack MEF (e.g. a 36-CCD MegaCam mosaic).
            // PCOUNT/GCOUNT are read from the RAW header here, before the
            // ZCMPTYPE remap below overwrites NAXIS/BITPIX — that remap never
            // touches PCOUNT/GCOUNT. Absent PCOUNT → 0 and absent GCOUNT →
            // max(1, 0) = 1 keep plain images and NAXIS=3 cubes unchanged.
            let dataLength: Int
            if header.naxis == 0 {
                dataLength = 0
            } else {
                guard header.naxis >= 1, header.naxis <= 999 else {
                    throw FITSError.invalidFile("NAXIS \(header.naxis) out of range [1, 999]")
                }
                guard [8, 16, 32, 64, -32, -64].contains(header.bitpix) else {
                    throw FITSError.unsupportedBitpix(header.bitpix)
                }
                // Pure product of the axis lengths: ∏ NAXISi (i = 1…NAXIS).
                var axesProduct = 1
                for i in 1...header.naxis {
                    let axisSize = header.int("NAXIS\(i)")
                    // A negative length is no data: taken as written, it walked back
                    // through the file, for ever in some shapes.
                    let (newProduct, overflow) = axesProduct.multipliedReportingOverflow(by: max(0, axisSize))
                    guard !overflow else {
                        throw FITSError.invalidFile("NAXIS product overflow at axis \(i)")
                    }
                    axesProduct = newProduct
                }
                // Negative PCOUNT is illegal and would underflow the
                // length math into a huge UInt-wrap / infinite walk.
                let pcount = max(0, header.int("PCOUNT"))    // absent → 0
                let gcount = max(1, header.int("GCOUNT"))    // absent → max(1, 0) = 1
                let (elements, elementsOverflow) = axesProduct.addingReportingOverflow(pcount)
                guard !elementsOverflow else {
                    throw FITSError.invalidFile("PCOUNT + NAXIS product overflow")
                }
                let (groupBytes, gcountOverflow) = (abs(header.bitpix) / 8).multipliedReportingOverflow(by: gcount)
                guard !gcountOverflow else {
                    throw FITSError.invalidFile("GCOUNT product overflow")
                }
                let (size, sizeOverflow) = groupBytes.multipliedReportingOverflow(by: elements)
                guard !sizeOverflow else {
                    throw FITSError.invalidFile("Data length overflow")
                }
                dataLength = size
            }

            // A tile-compressed image (fpack): readers see the image's own
            // header; where its tiles are travels beside it.
            let compression = TileCompression.Layout(table: header)
            let effectiveHeader = compression == nil ? header : TileCompression.imageHeader(fromTable: header)

            let wcs = FITSWCSTransform.fromHeader(effectiveHeader)

            hdus.append(FITSHDUnit(
                id: hduIndex,
                header: effectiveHeader,
                dataOffset: dataOffset,
                dataLength: dataLength,
                wcs: wcs,
                headerOffset: offset,
                compression: compression
            ))

            // Advance to next 2880-byte boundary; past the file when the
            // header claims more than can be counted.
            let totalDataBlocks = dataLength / blockSize + (dataLength % blockSize == 0 ? 0 : 1)
            let (paddedLength, paddedOverflow) = totalDataBlocks.multipliedReportingOverflow(by: blockSize)
            let (next, nextOverflow) = dataOffset.addingReportingOverflow(paddedLength)
            offset = paddedOverflow || nextOverflow ? data.count : next
            hduIndex += 1
        }

        // Every FITS file has a primary header: none read is a file that ends before it does.
        if hdus.isEmpty { throw FITSError.cutShort(name: url?.lastPathComponent) }
        return FITSFile(url: fileURL, hdus: hdus)
    }

    private static let blankOrNUL = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\0"))

    /// Parse header cards until END keyword. No artificial limit on header size.
    /// Tolerates trailing padding blocks that lack a valid FITS keyword.
    private static func parseHeader(data: Data, from start: Int) throws -> (FITSHeader, Int) {
        var header = FITSHeader()
        var offset = start

        while offset + blockSize <= data.count {
            // Check first card of this block — if it's all spaces/nulls, this is padding, not a header
            let firstCardData = data[offset..<(offset + cardSize)]
            if let firstCard = String(data: firstCardData, encoding: .ascii) {
                let firstKeyword = firstCard.prefix(8).trimmingCharacters(in: Self.blankOrNUL)
                if firstKeyword.isEmpty && header.orderedCards.isEmpty {
                    // Padding block at start of a would-be HDU — not a real header
                    throw FITSError.invalidFile("No valid header (padding block)")
                }
            }

            for cardIdx in 0..<cardsPerBlock {
                let cardStart = offset + cardIdx * cardSize
                guard cardStart + cardSize <= data.count else { break }

                let cardData = data[cardStart..<(cardStart + cardSize)]
                guard let cardString = String(data: cardData, encoding: .ascii) else { continue }

                let keyword = String(cardString.prefix(8)).trimmingCharacters(in: .whitespaces)

                if keyword == "END" {
                    let headerEndOffset = offset + blockSize // next block boundary
                    return (header, headerEndOffset)
                }

                let card = parseCard(cardString)
                header.add(card)
            }

            offset += blockSize
        }

        throw FITSError.invalidFile("Unexpected end of file in header (no END card found)")
    }

    /// Parse a single 80-character FITS card.
    static func parseCard(_ cardString: String) -> FITSCard {
        let keyword = String(cardString.prefix(8)).trimmingCharacters(in: .whitespaces)

        guard cardString.count >= 10, cardString[cardString.index(cardString.startIndex, offsetBy: 8)] == "=" else {
            return FITSCard(keyword: keyword, value: String(cardString.dropFirst(8)), comment: "")
        }

        let rest = String(cardString.dropFirst(10))

        // String value: starts with '
        // FITS spec (section 4.2.1): a single quote is represented as '' (two consecutive quotes).
        if rest.trimmingCharacters(in: .whitespaces).hasPrefix("'") {
            let stripped = rest.trimmingCharacters(in: .whitespaces).dropFirst()
            var value = ""
            var idx = stripped.startIndex
            var foundEnd = false
            while idx < stripped.endIndex {
                if stripped[idx] == "'" {
                    let next = stripped.index(after: idx)
                    if next < stripped.endIndex && stripped[next] == "'" {
                        // Escaped single quote — include one literal ' and skip both chars
                        value.append("'")
                        idx = stripped.index(after: next)
                    } else {
                        // Real closing quote
                        foundEnd = true
                        idx = next
                        break
                    }
                } else {
                    value.append(stripped[idx])
                    idx = stripped.index(after: idx)
                }
            }
            if foundEnd {
                let afterQuote = stripped[idx...]
                let comment: String
                if let slashIdx = afterQuote.firstIndex(of: "/") {
                    comment = String(afterQuote[afterQuote.index(after: slashIdx)...]).trimmingCharacters(in: .whitespaces)
                } else {
                    comment = ""
                }
                // Strip trailing spaces from value per FITS spec
                while value.last?.isWhitespace == true { value.removeLast() }
                return FITSCard(keyword: keyword, value: value, comment: comment)
            }
        }

        // Numeric/boolean value: split by /. An empty value stays a part, so
        // that what follows the slash is not read as the value.
        let parts = rest.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
        let value = String(parts[0]).trimmingCharacters(in: .whitespaces)
        let comment = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
        return FITSCard(keyword: keyword, value: value, comment: comment)
    }

    // MARK: - Pixel Data Extraction

    /// Extract pixel data from a FITS HDU as Float32 array with BSCALE/BZERO applied.
    public static func extractPixels(from data: Data, hdu: FITSHDUnit) throws -> [Float] {
        let header = hdu.header
        let data = data.startIndex == 0 ? data : Data(data)

        // fpack-compressed: delegate to the Rice decompressor
        if hdu.isCompressed {
            return try FITSDecompressor.decompress(from: data, hdu: hdu)
        }

        let (count, countOverflow) = header.naxis1.multipliedReportingOverflow(by: header.naxis2)
        guard !countOverflow else {
            throw FITSError.invalidFile("Image dimensions overflow: \(header.naxis1) × \(header.naxis2)")
        }
        guard count > 0, header.naxis1 > 0 else { throw FITSError.invalidFile("Empty image") }
        if let refusal = FITSMemoryBudget.refusal(width: header.naxis1, height: header.naxis2) {
            throw FITSError.invalidFile(refusal)
        }

        guard [8, 16, 32, -32, -64].contains(header.bitpix) else {
            throw FITSError.unsupportedBitpix(header.bitpix)
        }
        let bytesPerPixel = abs(header.bitpix) / 8
        let expectedBytes = count * bytesPerPixel
        guard hdu.dataLength >= expectedBytes else {
            throw FITSError.invalidFile("Truncated data: expected \(expectedBytes) bytes, got \(hdu.dataLength)")
        }
        guard hdu.dataOffset >= 0, hdu.dataLength <= data.count - hdu.dataOffset else {
            throw FITSError.invalidFile("Data segment extends beyond file")
        }

        let dataSlice = data[hdu.dataOffset..<(hdu.dataOffset + hdu.dataLength)]
        return try decodeSamples(
            dataSlice,
            bitpix: header.bitpix,
            count: count,
            blank: nil, // 2D image path keeps legacy behavior (no BLANK→NaN mapping)
            bscale: Float(header.bscale),
            bzero: Float(header.bzero)
        )
    }

    /// Decode `count` big-endian FITS samples from the start of `slice` into a
    /// `Float` array: honors BITPIX (8/16/32/-32/-64), an optional integer
    /// `blank` sentinel (mapped to NaN — used for cube channels), then applies
    /// BSCALE/BZERO via vDSP. Shared by `extractPixels` (2D images) and
    /// `FITSCube.extractPlane` (cube channels) so both decode identically.
    static func decodeSamples(
        _ slice: Data,
        bitpix: Int,
        count: Int,
        blank: Int?,
        bscale: Float,
        bzero: Float
    ) throws -> [Float] {
        guard count > 0 else { return [] }
        let supported: Set<Int> = [8, 16, 32, -32, -64]
        guard supported.contains(bitpix) else { throw FITSError.unsupportedBitpix(bitpix) }
        let (needed, neededOverflow) = count.multipliedReportingOverflow(by: abs(bitpix) / 8)
        guard !neededOverflow, slice.count >= needed else { throw FITSError.invalidFile("Truncated data") }

        var pixels = [Float](repeating: 0, count: count)
        pixels.withUnsafeMutableBufferPointer { out in
            // Unaligned, as a slice of a file may be.
            slice.withUnsafeBytes { raw in
                switch bitpix {
                case 8:
                    if let blank {
                        for i in 0..<count { let v = Int(raw[i]); out[i] = v == blank ? .nan : Float(v) }
                    } else {
                        for i in 0..<count { out[i] = Float(raw[i]) }
                    }
                case 16:
                    func sample(_ i: Int) -> Int16 { Int16(bigEndian: raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)) }
                    if let blank {
                        for i in 0..<count { let v = Int(sample(i)); out[i] = v == blank ? .nan : Float(v) }
                    } else {
                        for i in 0..<count { out[i] = Float(sample(i)) }
                    }
                case 32:
                    func sample(_ i: Int) -> Int32 { Int32(bigEndian: raw.loadUnaligned(fromByteOffset: i * 4, as: Int32.self)) }
                    if let blank {
                        for i in 0..<count { let v = Int(sample(i)); out[i] = v == blank ? .nan : Float(v) }
                    } else {
                        for i in 0..<count { out[i] = Float(sample(i)) }
                    }
                case -32: // IEEE 754 float, big-endian
                    for i in 0..<count {
                        out[i] = Float(bitPattern: UInt32(bigEndian: raw.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self)))
                    }
                default: // -64: IEEE 754 double, big-endian
                    for i in 0..<count {
                        out[i] = Float(Double(bitPattern: UInt64(bigEndian: raw.loadUnaligned(fromByteOffset: i * 8, as: UInt64.self))))
                    }
                }
            }
        }

        // Apply BSCALE/BZERO: physical = bzero + bscale * raw
        if bscale != 1.0 || bzero != 0.0 {
            var scale = bscale
            var zero = bzero
            pixels.withUnsafeMutableBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                vDSP_vsmsa(base, 1, &scale, &zero, base, 1, vDSP_Length(count))
            }
        }

        return pixels
    }

    /// `count` big-endian samples from the start of `slice` as Doubles, with
    /// an integer `blank` as NaN and BSCALE/BZERO applied — `decodeSamples`'
    /// twin for a spectrum's rows, whose wavelengths a Float would round
    /// (plan 55 tier 0.3). Reads unaligned, as a slice of a file may be.
    static func decodeDoubles(_ slice: Data, bitpix: Int, count: Int, blank: Int64?,
                              bscale: Double, bzero: Double) throws -> [Double] {
        guard count > 0 else { return [] }
        guard [8, 16, 32, 64, -32, -64].contains(bitpix) else { throw FITSError.unsupportedBitpix(bitpix) }
        let width = abs(bitpix) / 8
        let (needed, neededOverflow) = count.multipliedReportingOverflow(by: width)
        guard !neededOverflow, slice.count >= needed else { throw FITSError.invalidFile("Truncated data") }
        return slice.withUnsafeBytes { raw -> [Double] in
            (0..<count).map { i in
                let at = i * width
                let integer: Int64?
                let value: Double
                switch bitpix {
                case 8: integer = Int64(raw.load(fromByteOffset: at, as: UInt8.self))
                case 16: integer = Int64(Int16(bigEndian: raw.loadUnaligned(fromByteOffset: at, as: Int16.self)))
                case 32: integer = Int64(Int32(bigEndian: raw.loadUnaligned(fromByteOffset: at, as: Int32.self)))
                case 64: integer = Int64(bigEndian: raw.loadUnaligned(fromByteOffset: at, as: Int64.self))
                default: integer = nil
                }
                if let integer {
                    if integer == blank { return .nan }
                    value = Double(integer)
                } else if bitpix == -32 {
                    value = Double(Float(bitPattern: UInt32(bigEndian: raw.loadUnaligned(fromByteOffset: at, as: UInt32.self))))
                } else {
                    value = Double(bitPattern: UInt64(bigEndian: raw.loadUnaligned(fromByteOffset: at, as: UInt64.self)))
                }
                return bzero + bscale * value
            }
        }
    }

    /// The viewer's first look and its Auto button: ``LinearCut/firstLook(samples:)``.
    public static func autoCut(pixels: [Float]) -> (min: Float, max: Float) {
        let cut = LinearCut.firstLook(samples: pixels)
        return (cut.lo, cut.hi)
    }
}

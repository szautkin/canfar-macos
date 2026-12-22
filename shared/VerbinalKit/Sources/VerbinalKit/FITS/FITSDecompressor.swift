// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Accelerate

// MARK: - Public API

/// Decompresses fpack (Rice/RICE_1) compressed FITS image extensions.
///
/// fpack stores compressed image tiles in a FITS binary table extension.
/// Each table row contains a variable-length byte array with one Rice-compressed
/// image tile. This type reads the binary table heap, extracts per-tile compressed
/// bytes, and decodes them using the Rice adaptive entropy coding algorithm.
public enum FITSDecompressor {

    // MARK: Errors

    public enum Error: LocalizedError {
        case unsupportedCompression(String)
        case malformedDescriptor(row: Int)
        case truncatedHeap(row: Int, needed: Int, available: Int)
        case unsupportedBitpix(Int)
        case decodingFailed(row: Int, message: String)

        public var errorDescription: String? {
            switch self {
            case .unsupportedCompression(let type):
                return "Unsupported FITS compression type: \(type). Only RICE_1 is supported."
            case .malformedDescriptor(let row):
                return "Malformed variable-length array descriptor in binary table row \(row)."
            case .truncatedHeap(let row, let needed, let available):
                return "Compressed tile \(row): need \(needed) bytes but heap has \(available)."
            case .unsupportedBitpix(let bp):
                return "This fpack image has ZBITPIX=\(bp); RICE_1 integer images of 8, 16 and 32 bits can be read, quantised floating point cannot yet."
            case .decodingFailed(let row, let message):
                return "Rice decode failed for tile \(row): \(message)"
            }
        }
    }

    // MARK: Entry Point

    /// Decompress a RICE_1 compressed image HDU to a Float32 pixel array.
    ///
    /// - Parameters:
    ///   - data: Full FITS file data (memory-mapped is fine).
    ///   - hdu:  The compressed-image HDU, with its `compression` layout.
    /// - Returns: Decompressed pixels as Float32, in row-major order, BSCALE/BZERO applied.
    /// - Throws:  `FITSDecompressor.Error` or `FITSError` on malformed data.
    public static func decompress(from data: Data, hdu: FITSHDUnit) throws -> [Float] {
        // Converted as each tile is decoded and scaled in place: one buffer
        // of the image, not three.
        var pixels = try image(from: data, hdu: hdu, box: nil, zero: Float(0)) { Float($0) }
        // BSCALE/BZERO apply to the stored integers, as in a plain image;
        // BZERO=32768 is the usual unsigned 16-bit.
        let bscale = Float(hdu.header.bscale)
        let bzero  = Float(hdu.header.bzero)
        if bscale != 1.0 || bzero != 0.0 {
            var scale = bscale
            var zero  = bzero
            pixels.withUnsafeMutableBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                vDSP_vsmsa(base, 1, &scale, &zero, base, 1, vDSP_Length(buffer.count))
            }
        }
        return pixels
    }

    /// The image's stored integer values, row-major — of the whole image, or
    /// of `box` only, decoding just the tiles it touches (a small cutout of
    /// a large fpack tile reads a few rows, not the file).
    public static func storedValues(from data: Data, hdu: FITSHDUnit, box: PixelBox? = nil) throws -> [Int32] {
        try image(from: data, hdu: hdu, box: box, zero: Int32(0)) { $0 }
    }

    /// The tiles `box` touches decoded, each value passed through `value`
    /// into its place.
    private static func image<Value>(from data: Data, hdu: FITSHDUnit, box: PixelBox?, zero: Value,
                                     value: (Int32) -> Value) throws -> [Value] {
        guard let layout = hdu.compression else { throw Error.unsupportedCompression("(none)") }

        guard layout.algorithm == "RICE_1" else {
            throw Error.unsupportedCompression(layout.algorithm.isEmpty ? "(none)" : layout.algorithm)
        }
        // Integer images of 8, 16 or 32 bits; quantised floating point is not read yet.
        guard [8, 16, 32].contains(layout.bitpix) else {
            throw Error.unsupportedBitpix(layout.bitpix)
        }

        // The image's own size — its header is the image's.
        let imageWidth  = hdu.header.naxis1
        let imageHeight = hdu.header.naxis2
        guard imageWidth > 0, imageHeight > 0 else { throw FITSError.invalidFile("Compressed FITS: an image of no size") }
        let area = box ?? PixelBox(x0: 0, y0: 0, x1: imageWidth, y1: imageHeight)
        guard area.x0 >= 0, area.y0 >= 0, area.x0 < area.x1, area.y0 < area.y1,
              area.x1 <= imageWidth, area.y1 <= imageHeight else {
            throw FITSError.invalidFile("Compressed FITS: the box is outside the image")
        }

        let tileWidth  = layout.tileWidth
        let tileHeight = layout.tileHeight
        guard tileWidth > 0, tileHeight > 0 else { throw FITSError.invalidFile("Compressed FITS: tiles of no size") }
        let blockSize = layout.blockSize
        guard blockSize > 0 else { throw FITSError.invalidFile("Compressed FITS: blocks of no size") }
        let bytePix = layout.bytePix

        let tableRowBytes = layout.rowBytes
        let tableNRows    = layout.rows
        let pcount        = layout.heapBytes

        // A row holds its tile's descriptor: two 32-bit integers (P), or 64-bit (Q).
        let integerBytes = layout.wideDescriptor ? 8 : 4
        guard tableNRows >= 0, layout.descriptorOffset >= 0, tableRowBytes >= 2 * integerBytes,
              layout.descriptorOffset <= tableRowBytes - 2 * integerBytes, hdu.dataOffset >= 0 else {
            throw FITSError.invalidFile("Compressed FITS: the table has no room for its descriptors (\(tableNRows) rows of \(tableRowBytes) bytes)")
        }

        // The heap follows the main table, or starts where THEAP says.
        let tableStart = hdu.dataOffset
        let (tableBytes, tableBytesOverflow) = tableRowBytes.multipliedReportingOverflow(by: tableNRows)
        guard !tableBytesOverflow else {
            throw FITSError.invalidFile("Compressed FITS: table size overflow (tableRowBytes=\(tableRowBytes), tableNRows=\(tableNRows))")
        }
        let (tableEnd, endOverflow) = tableStart.addingReportingOverflow(tableBytes)

        // PCOUNT is what follows the table: any gap before the heap, and the heap.
        guard !endOverflow, pcount >= 0, tableEnd <= data.count - pcount else {
            throw FITSError.invalidFile(
                "Compressed FITS: heap extends beyond file (table ends at \(tableEnd), pcount=\(pcount), fileSize=\(data.count))"
            )
        }
        let theap = layout.heapOffset ?? tableBytes
        guard theap >= tableBytes, theap - tableBytes <= pcount else {
            throw FITSError.invalidFile("Compressed FITS: THEAP \(theap) is outside the table's data")
        }
        let heapStart = tableStart + theap
        let heapSize = pcount - (theap - tableBytes)

        // Pixel count of what is returned
        let (totalPixels, totalPixelsOverflow) = area.width.multipliedReportingOverflow(by: area.height)
        guard !totalPixelsOverflow else {
            throw FITSError.invalidFile("Compressed FITS: image dimensions overflow (\(area.width)×\(area.height))")
        }
        if let refusal = FITSMemoryBudget.refusal(width: area.width, height: area.height) {
            throw FITSError.invalidFile(refusal)
        }
        var stored = [Value](repeating: zero, count: totalPixels)

        // Number of tiles along each axis
        let nTilesX = (imageWidth  - 1) / tileWidth  + 1
        let nTilesY = (imageHeight - 1) / tileHeight + 1
        let (nTiles, nTilesOverflow) = nTilesX.multipliedReportingOverflow(by: nTilesY)
        guard !nTilesOverflow else { throw FITSError.invalidFile("Compressed FITS: too many tiles") }

        // Some non-standard fpack files may have a descriptor/tile count mismatch;
        // process only the tiles that exist in both axes.
        let tilesToDecode = min(nTiles, tableNRows)

        for tileIdx in 0..<tilesToDecode {
            // Where the tile is; tiles the area does not touch are not decoded.
            let tileCol = tileIdx % nTilesX
            let tileRow = tileIdx / nTilesX
            let tileX0 = tileCol * tileWidth, tileY0 = tileRow * tileHeight
            let tilePxWidth  = max(0, min(tileWidth,  imageWidth  - tileX0))
            let tilePxHeight = max(0, min(tileHeight, imageHeight - tileY0))
            guard tilePxWidth > 0, tilePxHeight > 0,
                  tileX0 < area.x1, tileX0 + tilePxWidth > area.x0,
                  tileY0 < area.y1, tileY0 + tilePxHeight > area.y0 else { continue }

            // The variable-length array descriptor in this tile's row:
            // (nelem, offset into the heap), both big-endian.
            let descriptor = tableStart + tileIdx * tableRowBytes + layout.descriptorOffset
            guard let nelem = data.bigEndianInteger(at: descriptor, bytes: integerBytes),
                  let offset = data.bigEndianInteger(at: descriptor + integerBytes, bytes: integerBytes),
                  nelem >= 0, offset >= 0 else {
                throw Error.malformedDescriptor(row: tileIdx)
            }
            guard nelem <= FITSLimits.maxTileBytes else {
                throw Error.decodingFailed(row: tileIdx, message: "nelem \(nelem) exceeds 64 MB per tile cap")
            }
            guard nelem <= heapSize, offset <= heapSize - nelem else {
                throw Error.truncatedHeap(row: tileIdx, needed: nelem, available: max(0, heapSize - offset))
            }
            let tileDataStart = heapStart + offset

            // Compressed bytes for this tile
            let tileBytes = data[tileDataStart..<(tileDataStart + nelem)]
            // A tile is decoded whole, however small the box: a few bytes
            // can claim billions of pixels.
            if let refusal = FITSMemoryBudget.refusal(width: tilePxWidth, height: tilePxHeight) {
                throw FITSError.invalidFile(refusal)
            }
            let tilePxCount  = tilePxWidth * tilePxHeight

            let decoded: [Int32]
            do {
                decoded = try RiceDecoder.decode(
                    bytes: tileBytes,
                    pixelCount: tilePxCount,
                    blockSize: blockSize,
                    bytePix: bytePix
                )
            } catch let riceError as RiceDecoder.Error {
                throw Error.decodingFailed(row: tileIdx, message: "\(riceError.description) (tilePxCount=\(tilePxCount), tileBytes=\(tileBytes.count), blockSize=\(blockSize))")
            }

            // Copy the tile's pixels that fall in the area to their place in it
            for py in max(0, area.y0 - tileY0)..<min(tilePxHeight, area.y1 - tileY0) {
                let srcBase = py * tilePxWidth
                let destBase = (tileY0 + py - area.y0) * area.width
                for px in max(0, area.x0 - tileX0)..<min(tilePxWidth, area.x1 - tileX0) where srcBase + px < decoded.count {
                    stored[destBase + tileX0 + px - area.x0] = value(decoded[srcBase + px])
                }
            }
        }
        return stored
    }
}

// MARK: - Rice Decoder

/// cfitsio's Rice parameters for one pixel width (`fits_rdecomp`,
/// `_short`, `_byte`): how many bits name a block's `fs`, which `fs` means
/// the block is stored raw, and how wide a raw value is.
struct RiceParameters: Equatable {
    let bytePix: Int
    let fsBits: Int
    /// A block whose `fs` is this is high-entropy: its differences are
    /// stored raw, `bBits` each, with no Rice code.
    let fsMax: Int
    var bBits: Int { bytePix * 8 }

    init?(bytePix: Int) {
        switch bytePix {
        case 1: (fsBits, fsMax) = (3, 6)
        case 2: (fsBits, fsMax) = (4, 14)
        case 4: (fsBits, fsMax) = (5, 25)
        default: return nil
        }
        self.bytePix = bytePix
    }
}

/// The FITS RICE_1 decoder, as cfitsio's `fits_rdecomp` family decodes
/// (Pence et al. 2010, A&A 524, A51):
/// - the first value of a tile is stored literally, `bytePix` bytes big-endian;
/// - the rest are differences, in blocks of `blockSize`, each block led by
///   its `fs` (`fsBits` bits, stored plus one): below zero, every difference
///   is zero; at `fsMax`, each is stored raw in `bBits` bits; otherwise each
///   is a unary quotient and an `fs`-bit remainder;
/// - a difference is folded (0, −1, 1, −2, … as 0, 1, 2, 3, …), and values
///   wrap at the pixel width.
enum RiceDecoder {

    enum Error: Swift.Error {
        case bufferUnderrun
        case unsupportedWidth(Int)
        case blockSize(Int)
        case corrupt(String)

        var description: String {
            switch self {
            case .bufferUnderrun: return "compressed data ended unexpectedly"
            case .unsupportedWidth(let bytes): return "no Rice decoding for \(bytes)-byte pixels"
            case .blockSize(let size): return "blocks of \(size) pixels"
            case .corrupt(let what): return "the compressed data is corrupt: \(what)"
            }
        }
    }

    /// Decodes one tile into its stored values, as signed integers of the
    /// pixel width (unsigned for 8-bit, as BITPIX 8 is).
    static func decode(bytes: Data.SubSequence, pixelCount: Int, blockSize: Int, bytePix: Int) throws -> [Int32] {
        guard pixelCount > 0 else { return [] }
        guard let rice = RiceParameters(bytePix: bytePix) else { throw Error.unsupportedWidth(bytePix) }
        guard blockSize > 0 else { throw Error.blockSize(blockSize) }
        let mask: UInt32 = rice.bBits == 32 ? .max : (1 << rice.bBits) - 1
        var reader = BitReader(data: bytes)
        guard var last = reader.readBits(rice.bBits) else { throw Error.bufferUnderrun }

        var output = [Int32]()
        output.reserveCapacity(pixelCount)
        func append(_ difference: UInt32) {
            // Unfold, add, and wrap at the width — unsigned, as cfitsio does.
            let delta = unfold(difference)
            last = (last &+ delta) & mask
            output.append(signed(last, bytePix: bytePix))
        }

        while output.count < pixelCount {
            let blockEnd = min(output.count + blockSize, pixelCount)
            guard let stored = reader.readBits(rice.fsBits) else { throw Error.bufferUnderrun }
            let fs = Int(stored) - 1
            if fs < 0 {
                while output.count < blockEnd { output.append(signed(last, bytePix: bytePix)) }
            } else if fs == rice.fsMax {
                while output.count < blockEnd {
                    guard let raw = reader.readBits(rice.bBits) else { throw Error.bufferUnderrun }
                    append(raw)
                }
            } else {
                // No encoder writes more than fsMax, or a difference wider than the pixel.
                guard fs < rice.fsMax else { throw Error.corrupt("a block names \(fs) remainder bits") }
                while output.count < blockEnd {
                    guard let quotient = reader.readUnary(), let remainder = reader.readBits(fs) else {
                        throw Error.bufferUnderrun
                    }
                    guard quotient <= Int(mask >> fs) else { throw Error.corrupt("a difference wider than the pixel") }
                    append(UInt32(quotient) << fs | remainder)
                }
            }
        }
        return output
    }

    /// A stored value of the pixel width as a signed integer.
    private static func signed(_ value: UInt32, bytePix: Int) -> Int32 {
        switch bytePix {
        case 1: return Int32(value & 0xFF)
        case 2: return Int32(Int16(bitPattern: UInt16(truncatingIfNeeded: value)))
        default: return Int32(bitPattern: value)
        }
    }

    // MARK: - Fold/Unfold Mapping

    /// Unfold unsigned Rice-coded delta to signed integer.
    ///
    /// The fold mapping (Golomb/Rice): 0→0, 1→−1, 2→1, 3→−2, 4→2, …
    /// Inverse: even n → n/2, odd n → −(n+1)/2
    @inline(__always)
    static func unfold<Value: FixedWidthInteger>(_ n: Value) -> Value {
        n & 1 == 0 ? n >> 1 : ~(n >> 1)
    }
}

// MARK: - Bit Reader

/// An MSB-first bit reader over a continuous stream, a word at a time.
struct BitReader {
    private let bytes: Data.SubSequence
    private var next: Data.Index
    /// Bits not yet read, left-aligned.
    private var buffer: UInt64 = 0
    private var buffered = 0

    init(data: Data.SubSequence) {
        bytes = data
        next = data.startIndex
    }

    private mutating func refill() {
        while buffered <= 56, next < bytes.endIndex {
            buffer |= UInt64(bytes[next]) << (56 - buffered)
            next += 1
            buffered += 8
        }
    }

    /// The next `n` bits (0…32), or nil if fewer remain.
    mutating func readBits(_ n: Int) -> UInt32? {
        guard n > 0 else { return 0 }
        guard n <= 32 else { return nil }
        if buffered < n { refill() }
        guard buffered >= n else { return nil }
        let value = UInt32(buffer >> (64 - n))
        buffer <<= n
        buffered -= n
        return value
    }

    /// The number of zeros before the next 1, which is read too; nil when
    /// the stream ends first.
    mutating func readUnary() -> Int? {
        var zeros = 0
        while true {
            refill()
            guard buffered > 0 else { return nil }
            let leading = buffer.leadingZeroBitCount
            if leading < buffered {
                zeros += leading
                buffer <<= (leading + 1)
                buffered -= leading + 1
                return zeros
            }
            zeros += buffered
            buffer = 0
            buffered = 0
        }
    }
}

// MARK: - Data Extension

private extension Data {
    /// A big-endian signed integer of 4 or 8 bytes at `offset` (absolute byte
    /// index in self); nil when the bytes are not all there.
    func bigEndianInteger(at offset: Int, bytes: Int) -> Int? {
        guard offset >= 0, offset <= count - bytes else { return nil }
        let raw = self[offset..<(offset + bytes)].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        return bytes == 4 ? Int(Int32(bitPattern: UInt32(truncatingIfNeeded: raw))) : Int(Int64(bitPattern: raw))
    }
}

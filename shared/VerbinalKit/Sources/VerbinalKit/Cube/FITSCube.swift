// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Cube-aware FITS reading, ported from the v-cube web viewer (src/fits/parser.ts).
// Pixel decoding is delegated to `FITSParser.decodeSamples` so cubes and 2D
// images decode through one path.

import Foundation

/// Streaming FITS reader for spectral cubes: parses the HDU table over a
/// `CubeDataSource` (any conforming byte source), finds cube HDUs,
/// extracts individual channel planes, and reads WAVE-TAB lookup columns.
public enum FITSCube {
    static let blockSize = 2880
    static let cardSize = 80

    /// Compressed bytes read of a gzip read where it is, and the most of
    /// its start kept uncompressed: its first headers, not its data.
    static let gzipRead = 1 << 20, gzipStart = 8 << 20

    /// Parse the HDU table (headers + data geometry) by streaming 2880-byte
    /// blocks from `source`. Does not read pixel data. A gzip read where it
    /// is, by ranges, gives the HDUs its uncompressed start holds, their
    /// offsets the uncompressed file's (QA 76 V2); a file on this Mac is
    /// uncompressed whole before (`LocalFileCubeSource`).
    public static func parseStructure(source: CubeDataSource, maxHDUs: Int = 64) async throws -> [FITSHDUnit] {
        // A gzip of a small FITS file is smaller than one block.
        if (2..<blockSize).contains(source.size), Gzip.holds(try await source.read(offset: 0, length: source.size)) {
            return try await structure(ofGzip: source, maxHDUs: maxHDUs)
        }
        return try await parseStructure(source: source, maxHDUs: maxHDUs, partial: false)
    }

    /// The HDUs of `source`, a gzip: those its first `gzipRead` bytes hold.
    private static func structure(ofGzip source: CubeDataSource, maxHDUs: Int) async throws -> [FITSHDUnit] {
        let compressed = try await source.read(offset: 0, length: min(source.size, gzipRead))
        let start = Gzip.start(of: compressed, name: source.name, limit: gzipStart)
        return try await parseStructure(source: LocalFileCubeSource(name: source.name, data: start), maxHDUs: maxHDUs, partial: true)
    }

    /// `partial`: `source` is the start of a file, so a header it cuts short
    /// ends the HDUs rather than the reading.
    private static func parseStructure(source: CubeDataSource, maxHDUs: Int, partial: Bool) async throws -> [FITSHDUnit] {
        var hdus: [FITSHDUnit] = []
        var offset = 0
        var index = 0

        while index < maxHDUs, offset + blockSize <= source.size {
            var header = FITSHeader()
            var ended = false
            var sawAnyCard = false
            let headerOffset = offset

            while !ended {
                guard offset + blockSize <= source.size else {
                    if partial { return hdus }
                    throw FITSError.invalidFile("Truncated header in HDU \(index)")
                }
                let block = try await source.read(offset: offset, length: blockSize)
                if offset == 0, Gzip.holds(block) {
                    if partial { throw FITSError.gzipCompressed(name: source.name) }
                    return try await structure(ofGzip: source, maxHDUs: maxHDUs)
                }
                guard block.count >= blockSize else {
                    throw FITSError.invalidFile("Short header block in HDU \(index)")
                }
                offset += blockSize

                // Every header begins with its own word. A first block without
                // it is no FITS file (reading on would read the whole of it);
                // after an HDU it is trailing padding, and the HDUs end.
                if !sawAnyCard {
                    let first = asciiCard(block, 0)
                    if index == 0 {
                        guard first?.hasPrefix("SIMPLE  ") == true else { throw FITSError.notFITS(name: source.name) }
                    } else if first?.hasPrefix("XTENSION") != true {
                        return hdus
                    }
                }

                for c in stride(from: 0, to: blockSize, by: cardSize) {
                    guard let card = asciiCard(block, c) else { continue }
                    let keyword = card.prefix(8).trimmingCharacters(in: .whitespaces)
                    if keyword == "END" { ended = true; break }
                    if keyword.isEmpty { continue }
                    header.add(FITSParser.parseCard(card))
                    sawAnyCard = true
                }
            }

            let dataOffset = offset
            let dataBytes = try dataLength(of: header)
            let wcs = FITSWCSTransform.fromHeader(header)
            hdus.append(FITSHDUnit(id: index, header: header, dataOffset: dataOffset, dataLength: dataBytes, wcs: wcs,
                                   headerOffset: headerOffset))

            let dataBlocks = (dataBytes + blockSize - 1) / blockSize
            offset = dataOffset + dataBlocks * blockSize
            index += 1
        }
        return hdus
    }

    /// HDUs with at least three real (>1) axes — cube candidates. Skips tables.
    public static func findCubeHDUs(_ hdus: [FITSHDUnit]) -> [FITSHDUnit] {
        hdus.filter { hdu in
            let h = hdu.header
            if let x = h.string("XTENSION"), x.hasPrefix("BINTABLE") || x.hasPrefix("TABLE") { return false }
            guard h.naxis >= 3 else { return false }
            return h.naxis1 > 1 && h.naxis2 > 1 && h.int("NAXIS3") > 1
        }
    }

    /// Prefer a science cube (SCI/PRIMARY/DATA) when several cube HDUs exist.
    public static func preferredCube(_ cubes: [FITSHDUnit]) -> FITSHDUnit? {
        cubes.first { hdu in
            let ext = hdu.header.string("EXTNAME")?.uppercased() ?? ""
            return ext.hasPrefix("SCI") || ext.hasPrefix("PRIMARY") || ext.hasPrefix("DATA")
        } ?? cubes.first
    }

    /// Read one spatial channel plane (0-based) of a cube as Float32, with
    /// BLANK→NaN and BSCALE/BZERO applied.
    public static func extractPlane(source: CubeDataSource, hdu: FITSHDUnit, channel: Int) async throws -> [Float] {
        let h = hdu.header
        let nx = h.naxis1
        let ny = h.naxis2
        let nz = h.int("NAXIS3")
        guard channel >= 0, channel < Swift.max(nz, 1) else {
            throw FITSError.invalidFile("Channel \(channel) out of range [0, \(nz))")
        }
        let (planeElems, overflow) = nx.multipliedReportingOverflow(by: ny)
        guard !overflow, nx > 0, ny > 0 else {
            throw FITSError.invalidFile("Bad cube plane dimensions \(nx)×\(ny)")
        }
        guard planeElems <= FITSLimits.maxPixels else {
            throw FITSError.invalidFile("Cube plane too large: \(planeElems) px exceeds 500 Mpx cap")
        }
        let bytesPer = h.bitpix.magnitude / 8
        guard bytesPer <= 8 else { throw FITSError.unsupportedBitpix(h.bitpix) }
        let planeBytes = planeElems * Int(bytesPer)
        // The plane lies inside its HDU: past it are another HDU's bytes.
        let (before, tooFar) = channel.multipliedReportingOverflow(by: planeBytes)
        let (offset, pastEnd) = hdu.dataOffset.addingReportingOverflow(before)
        guard !tooFar, !pastEnd, planeBytes <= hdu.dataLength, before <= hdu.dataLength - planeBytes else {
            throw FITSError.invalidFile("Truncated cube plane \(channel)")
        }
        let slice = try await source.read(offset: offset, length: planeBytes)
        guard slice.count >= planeBytes else {
            throw FITSError.invalidFile("Truncated cube plane \(channel)")
        }
        let blank = h.contains("BLANK") ? h.int("BLANK") : nil
        return try FITSParser.decodeSamples(
            slice,
            bitpix: h.bitpix,
            count: planeElems,
            blank: blank,
            bscale: Float(h.bscale),
            bzero: Float(h.bzero)
        )
    }

    /// A single-row BINTABLE's real-valued column — enough for JWST
    /// WAVE-TAB wavelength lookup tables (one array-valued column).
    public static func readBintableColumn(source: CubeDataSource, hdu: FITSHDUnit, column: String) async throws -> [Double]? {
        guard let table = FITSBinaryTable(header: hdu.header), table.rows >= 1,
              let wanted = table.column(named: column), wanted.type == "E" || wanted.type == "D" else { return nil }
        let row = try await source.read(offset: hdu.dataOffset, length: table.rowBytes)
        return table.values(of: wanted, inRow: row)
    }

    // MARK: - Helpers

    private static func asciiCard(_ block: Data, _ cardOffset: Int) -> String? {
        let start = block.startIndex + cardOffset
        let end = start + cardSize
        guard end <= block.endIndex else { return nil }
        return String(data: block[start..<end], encoding: .ascii)
    }

    /// FITS data-segment byte length: |BITPIX|/8 × GCOUNT × (PCOUNT + ΠNAXISᵢ).
    /// Throws for a header whose numbers give no length a file can have.
    private static func dataLength(of header: FITSHeader) throws -> Int {
        let naxis = header.naxis
        guard naxis != 0, header.bitpix != 0 else { return 0 }
        let pcount = header.int("PCOUNT")
        let gcount = header.int("GCOUNT", fallback: 1)
        // 999 axes is the most FITS allows, and 64 bits the widest value.
        guard (1...999).contains(naxis), header.bitpix.magnitude <= 64, pcount >= 0, gcount >= 0 else {
            throw FITSError.invalidFile("Bad data dimensions")
        }
        var nelem = 1
        for i in 1...naxis {
            let (product, overflow) = nelem.multipliedReportingOverflow(by: Swift.max(header.int("NAXIS\(i)", fallback: 1), 0))
            guard !overflow else { throw FITSError.invalidFile("Data too large") }
            nelem = product
        }
        let (elements, o1) = nelem.addingReportingOverflow(pcount)
        let (groupBytes, o2) = Int(header.bitpix.magnitude / 8).multipliedReportingOverflow(by: gcount)
        let (bytes, o3) = groupBytes.multipliedReportingOverflow(by: elements)
        // Half of `Int`, so the next HDU's offset can be counted too.
        guard !o1, !o2, !o3, bytes <= Int.max / 2 else { throw FITSError.invalidFile("Data too large") }
        return bytes
    }
}

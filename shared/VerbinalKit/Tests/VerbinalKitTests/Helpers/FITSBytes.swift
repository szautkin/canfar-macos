// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// FITS files made in memory for tests: headers of 80-character cards in
/// 2880-byte blocks, big-endian data padded with zeros.
enum FITSBytes {
    /// A card: `KEY = value / comment`. String values come quoted by the caller ("'nm'").
    static func card(_ key: String, _ value: String, _ comment: String = "") -> String {
        let keyword = key.padding(toLength: 8, withPad: " ", startingAt: 0)
        let body = comment.isEmpty ? value : "\(value) / \(comment)"
        return (keyword + "= " + body).padding(toLength: 80, withPad: " ", startingAt: 0)
    }

    /// A COMMENT card.
    static func comment(_ text: String) -> String {
        ("COMMENT " + text).padding(toLength: 80, withPad: " ", startingAt: 0)
    }

    /// One HDU: its cards (END added) and data, each padded to 2880 bytes.
    static func hdu(_ cards: [String], data: Data = Data()) -> Data {
        var bytes = Data((cards.joined() + "END".padding(toLength: 80, withPad: " ", startingAt: 0)).utf8)
        if bytes.count % 2880 != 0 { bytes.append(Data(repeating: 0x20, count: 2880 - bytes.count % 2880)) }
        var body = data
        if body.count % 2880 != 0 { body.append(Data(repeating: 0, count: 2880 - body.count % 2880)) }
        bytes.append(body)
        return bytes
    }

    static func float32(_ values: [Float]) -> Data {
        var data = Data(capacity: values.count * 4)
        for v in values { withUnsafeBytes(of: v.bitPattern.bigEndian) { data.append(contentsOf: $0) } }
        return data
    }

    static func float64(_ values: [Double]) -> Data {
        var data = Data(capacity: values.count * 8)
        for v in values { withUnsafeBytes(of: v.bitPattern.bigEndian) { data.append(contentsOf: $0) } }
        return data
    }

    static func int16(_ values: [Int16]) -> Data {
        var data = Data(capacity: values.count * 2)
        for v in values { withUnsafeBytes(of: v.bigEndian) { data.append(contentsOf: $0) } }
        return data
    }

    /// A primary HDU holding an image of `width` × `rows` (rows of the same length).
    static func image(_ cards: [String], rows: [[Double]], bitpix: Int = -32) -> Data {
        let width = rows.first?.count ?? 0
        let flat = rows.flatMap { $0 }
        let naxis = rows.count == 1
            ? [card("NAXIS", "1"), card("NAXIS1", "\(width)")]
            : [card("NAXIS", "2"), card("NAXIS1", "\(width)"), card("NAXIS2", "\(rows.count)")]
        let data: Data
        switch bitpix {
        case -64: data = float64(flat)
        case -32: data = float32(flat.map(Float.init))
        case 16: data = int16(flat.map { Int16($0) })
        default: preconditionFailure("no pixels of BITPIX \(bitpix) here")
        }
        return hdu([card("SIMPLE", "T"), card("BITPIX", "\(bitpix)")] + naxis + cards, data: data)
    }
}

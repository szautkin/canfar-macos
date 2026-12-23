// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit
import XCTest

/// The FITS viewer's Verify (plan 47 4.3): a file's checksums from its own
/// bytes, and its values.
final class FITSVerifyTests: XCTestCase {
    private func card(_ text: String) -> String { text.padding(toLength: 80, withPad: " ", startingAt: 0) }

    /// A one-HDU file of eight bytes, with a DATASUM and a CHECKSUM made as
    /// Verbinal's own cutouts make them.
    private func file() -> Data {
        summed([card("SIMPLE  =                    T"), card("BITPIX  =                    8"),
                card("NAXIS   =                    1"), card("NAXIS1  =                    8")])
    }

    /// An HDU of eight bytes under `cards`, with its DATASUM and CHECKSUM.
    private func summed(_ cards: [String]) -> Data {
        var data = Data([1, 2, 3, 4, 5, 6, 7, 8])
        data.append(Data(count: 2880 - data.count))
        let dataSum = FITSChecksum.sum(data)
        func header(checksum: String) -> Data {
            block(cards + [card("DATASUM = '\(dataSum)'"), card("CHECKSUM= '\(checksum)'")])
        }
        let checksum = FITSChecksum.encode(FITSChecksum.add(FITSChecksum.sum(header(checksum: "0000000000000000")), dataSum))
        return header(checksum: checksum) + data
    }

    /// `cards` and END, padded to a whole header block.
    private func block(_ cards: [String]) -> Data {
        var text = (cards + [card("END")]).joined()
        text += String(repeating: " ", count: 2880 - text.count)
        return Data(text.utf8)
    }

    private func hdus(_ bytes: Data) async throws -> [FITSHDUnit] {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".fits")
        try bytes.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try await FITSCube.parseStructure(source: LocalFileCubeSource(url: url))
    }

    func testAWholeFileIsIntact() async throws {
        let bytes = file()
        let units = try await hdus(bytes)
        XCTAssertEqual(units[0].headerOffset, 0)
        XCTAssertEqual(FITSVerify.integrity(of: units[0], headerStart: 0, in: bytes), .intact)
    }

    func testAChangedByteIsCaught() async throws {
        var bytes = file()
        let units = try await hdus(bytes)
        bytes[2880 + 3] ^= 0xFF
        guard case .damaged = FITSVerify.integrity(of: units[0], headerStart: 0, in: bytes) else {
            return XCTFail("a changed data byte must not pass")
        }
    }

    /// The data still sums to DATASUM: only CHECKSUM, over the header too, can see it.
    func testAChangedHeaderByteIsCaught() async throws {
        var bytes = file()
        let units = try await hdus(bytes)
        bytes[2000] = UInt8(ascii: "x")
        guard case .damaged = FITSVerify.integrity(of: units[0], headerStart: 0, in: bytes) else {
            return XCTFail("a changed header byte must not pass")
        }
    }

    func testEachHDUIsCheckedFromItsOwnHeader() async throws {
        let primary = block([card("SIMPLE  =                    T"), card("BITPIX  =                    8"),
                             card("NAXIS   =                    0")])
        var bytes = primary + summed([card("XTENSION= 'IMAGE   '"), card("BITPIX  =                    8"),
                                      card("NAXIS   =                    1"), card("NAXIS1  =                    8"),
                                      card("PCOUNT  =                    0"), card("GCOUNT  =                    1")])
        let units = try await hdus(bytes)
        XCTAssertEqual(units.map(\.headerOffset), [0, 2880])
        guard units.count == 2 else { return }
        XCTAssertEqual(FITSVerify.integrity(of: units[0], headerStart: 0, in: bytes), .noChecksum)
        XCTAssertEqual(FITSVerify.integrity(of: units[1], headerStart: 2880, in: bytes), .intact)
        bytes[2 * 2880] ^= 0xFF
        guard case .damaged = FITSVerify.integrity(of: units[1], headerStart: 2880, in: bytes) else {
            return XCTFail("a changed byte in the extension must not pass")
        }
    }

    /// An HDU with one of the two sums says which it checked.
    func testOneSumAloneIsNamed() async throws {
        var data = Data([1, 2, 3, 4, 5, 6, 7, 8])
        data.append(Data(count: 2880 - data.count))
        let cards = [card("SIMPLE  =                    T"), card("BITPIX  =                    8"),
                     card("NAXIS   =                    1"), card("NAXIS1  =                    8")]
        func file(_ datasum: String) -> Data {
            var text = (cards + [card("DATASUM = '\(datasum)'"), card("END")]).joined()
            text += String(repeating: " ", count: 2880 - text.count)
            return Data(text.utf8) + data
        }
        let good = file("\(FITSChecksum.sum(data))")
        let units = try await hdus(good)
        XCTAssertEqual(FITSVerify.integrity(of: units[0], headerStart: 0, in: good), .dataIntact)

        let unreadable = file("unknown")
        let others = try await hdus(unreadable)
        guard case .notChecked = FITSVerify.integrity(of: others[0], headerStart: 0, in: unreadable) else {
            return XCTFail("a DATASUM that is no number was not checked")
        }
    }

    func testASampleHoldsNoMoreThanTheLimit() {
        let pixels = [Float](repeating: 1, count: 19)
        XCTAssertLessThanOrEqual(FITSVerify.evenSample(pixels, limit: 10).count, 10)
    }

    func testTheSpreadOfValuesFarFromZero() {
        let stats = FITSVerify.stats([100_000_000, 100_000_008, 100_000_000, 100_000_008])
        XCTAssertEqual(stats.sigma, 4, accuracy: 1e-6)
    }

    func testValues() {
        let stats = FITSVerify.stats([1, 2, 3, .nan, 4, 10], saturate: 4)
        XCTAssertEqual(stats.count, 6)
        XCTAssertEqual(stats.blank, 1)
        XCTAssertEqual(stats.min, 1)
        XCTAssertEqual(stats.max, 10)
        XCTAssertEqual(stats.mean, 4, accuracy: 1e-9)
        XCTAssertEqual(stats.median, 3)
        XCTAssertEqual(stats.saturated, 2)
        XCTAssertFalse(stats.medianSampled)
    }

    func testPercentileCutAndHistogram() throws {
        let values = (0..<1000).map(Float.init)
        let cut = try XCTUnwrap(FITSVerify.percentileCut(values, kept: 0.99))
        XCTAssertEqual(cut.min, 4)
        XCTAssertEqual(cut.max, 994)
        XCTAssertEqual(FITSVerify.histogram((0..<10).map(Float.init), lo: 0, hi: 10, bins: 10), Array(repeating: 1, count: 10))
        XCTAssertNil(FITSVerify.percentileCut([5, 5, 5], kept: 0.99), "no spread, no cut")
    }
}

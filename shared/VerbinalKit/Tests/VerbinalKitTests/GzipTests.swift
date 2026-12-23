// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// gzip files open (the person's word, 2026-11-21): CADC keeps ESPaDOnS
/// `1941103i.fits` gzip-compressed under that name (QA 76 V2). The fixture
/// was made by the gzip tool itself (`gzip -c -9`), which writes the name
/// in the header as CADC's file has it: what zlib reads here is what gzip
/// wrote, not what this kit would write.
final class GzipTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("gzip-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        // The copies `Gzip.mapped` made among the app's own, told apart by this test's folder name in theirs.
        if let folder {
            let shared = (try? FileManager.default.contentsOfDirectory(at: Gzip.folder, includingPropertiesForKeys: nil)) ?? []
            for copy in shared where copy.lastPathComponent.contains(folder.lastPathComponent) {
                try? FileManager.default.removeItem(at: copy)
            }
            try? FileManager.default.removeItem(at: folder)
        }
    }

    private func fixture() throws -> (fits: Data, gzip: Data) {
        let gz = try XCTUnwrap(Bundle.module.url(forResource: "x1d-echelle.fits", withExtension: "gz", subdirectory: "Fixtures"))
        return (try SpectrumReaderTests.fixture("x1d-echelle"), try Data(contentsOf: gz))
    }

    func testTheGzipToolsFileIsItsFITSFile() throws {
        let (fits, gzip) = try fixture()
        XCTAssertTrue(Gzip.holds(gzip))
        XCTAssertFalse(Gzip.holds(fits))
        XCTAssertEqual(try Gzip.inflated(gzip, name: "x"), fits)
        // Two members one after the other, as `cat a.gz b.gz` makes: both, in turn.
        XCTAssertEqual(try Gzip.inflated(gzip + gzip, name: "x"), fits + fits)
        // Zeros after the last member are padding, as gzip takes them.
        XCTAssertEqual(try Gzip.inflated(gzip + Data(count: 512), name: "x"), fits)
    }

    func testADamagedOrCutGzipIsSaidToBe() throws {
        let (fits, gzip) = try fixture()
        let damaged = Gzip.Problem.damaged("1941103i.fits")
        XCTAssertThrowsError(try Gzip.inflated(gzip.dropLast(20), name: "1941103i.fits"), "cut short") {
            XCTAssertEqual($0 as? Gzip.Problem, damaged)
        }
        var flipped = gzip
        flipped[flipped.count - 6] ^= 0xff  // in the CRC, which zlib checks
        XCTAssertThrowsError(try Gzip.inflated(flipped, name: "1941103i.fits")) { XCTAssertEqual($0 as? Gzip.Problem, damaged) }
        XCTAssertEqual(damaged.localizedDescription,
                       "1941103i.fits is gzip-compressed, but its data is damaged or cut short: download it again")
        XCTAssertThrowsError(try Gzip.inflated(gzip, name: "big.fits", limit: 1000)) {
            XCTAssertEqual($0 as? Gzip.Problem, .tooLarge("big.fits"))
        }
        // The start a header read needs, as much as there is.
        XCTAssertEqual(Gzip.start(of: gzip, name: "x", limit: 2880), fits.prefix(2880))
        let cut = Gzip.start(of: gzip.prefix(300), name: "x", limit: 1 << 20)
        XCTAssertFalse(cut.isEmpty, "a cut gzip's start")
        XCTAssertEqual(cut, fits.prefix(cut.count), "and it is the file's start")
    }

    /// A file is read uncompressed, from one copy made for it, whatever its
    /// name: `.fits.gz`, or CADC's `.fits`.
    func testAFileIsReadFromItsOneCopy() throws {
        let (fits, gzip) = try fixture()
        let named = folder.appendingPathComponent("\(folder.lastPathComponent)-1941103i.fits")
        try gzip.write(to: named)
        let copies = folder.appendingPathComponent("copies", isDirectory: true)
        let first = try Gzip.copy(of: named, data: gzip, limit: 1 << 30, in: copies)
        XCTAssertEqual(try Data(contentsOf: first), fits)
        XCTAssertEqual(first.lastPathComponent.hasSuffix("-1941103i.fits"), true, first.lastPathComponent)
        XCTAssertEqual(try Gzip.copy(of: named, data: gzip, limit: 1 << 30, in: copies), first, "made once")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: copies.path).count, 1, "no partial left")

        let dotGz = folder.appendingPathComponent("\(folder.lastPathComponent)-x1d-echelle.fits.gz")
        try gzip.write(to: dotGz)
        XCTAssertEqual(try Gzip.copy(of: dotGz, data: gzip, limit: 1 << 30, in: copies).lastPathComponent.hasSuffix("-x1d-echelle.fits"), true)
        XCTAssertEqual(try Gzip.mapped(dotGz), fits)
        XCTAssertEqual(try FITSParser.parse(url: dotGz).hdus.count, try FITSParser.parse(from: fits).hdus.count)
        XCTAssertEqual(try LocalFileCubeSource(url: named).size, fits.count, "the Cube Viewer's reader too")
        let plain = folder.appendingPathComponent("plain.fits")
        try fits.write(to: plain)
        XCTAssertEqual(try Gzip.mapped(plain), fits, "a file that is no gzip, as it is")

        // A copy not read for three days goes when another is made.
        let old = try XCTUnwrap(try FileManager.default.contentsOfDirectory(at: copies, includingPropertiesForKeys: nil).first)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -4 * 86_400)], ofItemAtPath: old.path)
        Gzip.removeUnread(in: copies)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertEqual(Gzip.inner("a.FITS.gz"), "a.FITS")
        XCTAssertEqual(Gzip.inner("a.fits.fz"), "a.fits.fz", "fpack is FITS itself")
    }

    /// A gzip read where it is, by ranges (find_spectrum_files, the iPhone's
    /// storage): its headers from its start, at the uncompressed offsets,
    /// smaller than a block or not.
    func testARemoteGzipsHeadersAreReadFromItsStart() async throws {
        let (fits, gzip) = try fixture()
        let local = try await FITSCube.parseStructure(source: LocalFileCubeSource(name: "x", data: fits))
        // Each header starts at the block after the data before it.
        let starts = [0] + local.dropLast().map { ($0.dataOffset + $0.dataLength + 2879) / 2880 * 2880 }
        XCTAssertGreaterThan(local.count, 1)
        XCTAssertEqual(local.map(\.headerOffset), starts)
        let five = Data((0..<5).flatMap { _ in gzip })
        XCTAssertLessThan(gzip.count, 2880)
        XCTAssertGreaterThan(five.count, 2880)
        for compressed in [gzip, five] {
            let remote = try await FITSCube.parseStructure(source: LocalFileCubeSource(name: "x1d.fits", data: compressed))
            XCTAssertEqual(remote.prefix(local.count).map(\.dataOffset), local.map(\.dataOffset))
            XCTAssertEqual(remote.prefix(local.count).map(\.headerOffset), starts)
            XCTAssertEqual(remote.first?.header.string("TELESCOP"), local.first?.header.string("TELESCOP"))
        }
    }

    /// A text file named .fits and a FITS file cut short before its first
    /// header ends were both "No image HDU found" (QA 79 F-B5b).
    func testAFileThatIsNoFITSOrCutShortIsSaidToBe() throws {
        XCTAssertThrowsError(try FITSParser.parse(from: Data("qa79 one sentence".utf8), url: URL(fileURLWithPath: "/x/text.fits"))) {
            XCTAssertEqual($0.localizedDescription, "text.fits is not a FITS file: it does not begin with SIMPLE, as every FITS file does")
        }
        let cards = ["SIMPLE  =                    T", "BITPIX  =                   16", "NAXIS   =                    2"]
            .map { $0.padding(toLength: 80, withPad: " ", startingAt: 0) }.joined()
        XCTAssertThrowsError(try FITSParser.parse(from: Data(cards.utf8), url: URL(fileURLWithPath: "/x/short.fits"))) {
            XCTAssertEqual($0.localizedDescription, "short.fits is cut short: it ends before its first FITS header does")
        }
        // A block of cards with no END: begun, never ended.
        let block = Data(cards.padding(toLength: 2880 * 2, withPad: " ", startingAt: 0).utf8)
        XCTAssertThrowsError(try FITSParser.parse(from: block, url: URL(fileURLWithPath: "/x/short.fits"))) {
            XCTAssertEqual($0.localizedDescription, "short.fits is cut short: it ends before its first FITS header does")
        }
        XCTAssertNoThrow(try FITSParser.parse(from: try fixture().fits), "a FITS file is read")
    }

    /// Bytes handed to the parser still compressed are refused: its HDUs'
    /// offsets would be into bytes their reader does not hold.
    func testTheParserIsHandedNoGzip() throws {
        XCTAssertThrowsError(try FITSParser.parse(from: try fixture().gzip, url: URL(fileURLWithPath: "/x/a.fits"))) {
            XCTAssertEqual($0.localizedDescription, "a.fits was read still gzip-compressed")
        }
    }
}

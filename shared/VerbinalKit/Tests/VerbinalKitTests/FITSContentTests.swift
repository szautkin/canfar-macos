// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

private func c(_ key: String, _ value: String) -> String { FITSBytes.card(key, value) }

/// Which viewer a file is for, from its headers alone (plan 56): each
/// reader's `recognises` agrees with what it reads.
final class FITSContentTests: XCTestCase {
    private func content(_ data: Data) throws -> FITSContent {
        FITSContent.of(try FITSParser.parse(from: data).hdus)
    }

    func testEachShapeGoesToItsViewer() throws {
        XCTAssertEqual(try content(SpectrumReaderTests.espadons()), .spectrum, "ESPaDOnS rows")
        let line = FITSBytes.image([c("CTYPE1", "'WAVE'"), c("CRVAL1", "4000.0"), c("CDELT1", "2.0")], rows: [[1, 2, 3, 4]])
        XCTAssertEqual(try content(line), .spectrum, "a 1D image with a spectral WCS")
        XCTAssertEqual(try content(SpectrumReaderTests.fixture("x1d-echelle")), .spectrum, "an HST _x1d")
        XCTAssertEqual(try content(SpectrumReaderTests.fixture("x1d-rows")), .spectrum, "a JWST x1d")
        let picture = FITSBytes.image([c("CTYPE1", "'RA---TAN'"), c("CRVAL1", "10.0"), c("CDELT1", "0.001")],
                                      rows: [[1, 2, 3], [4, 5, 6], [7, 8, 9]])
        XCTAssertEqual(try content(picture), .image)
        XCTAssertEqual(try content(SpectrumReaderTests.fixture("table-no-spectrum")), .table)
        let cube = FITSBytes.hdu([c("SIMPLE", "T"), c("BITPIX", "-32"), c("NAXIS", "3"),
                                  c("NAXIS1", "2"), c("NAXIS2", "2"), c("NAXIS3", "3")],
                                 data: FITSBytes.float32(Array(repeating: 1, count: 12)))
        XCTAssertEqual(try content(cube), .cube)
        let empty = FITSBytes.hdu([c("SIMPLE", "T"), c("BITPIX", "8"), c("NAXIS", "0")])
        XCTAssertEqual(try content(empty), .nothing)
    }

    /// A refusal to show an HDU as an image says what it is instead (QA 76-F-2:
    /// "HDU 1 is not an image HDU" of an _x1d's table).
    func testAnHDUSaysWhatItHolds() {
        func hdu(_ cards: [(String, String)]) -> FITSHDUnit {
            var header = FITSHeader()
            for (key, value) in cards { header.add(FITSCard(keyword: key, value: value, comment: "")) }
            return FITSHDUnit(id: 1, header: header, dataOffset: 0, dataLength: 0, wcs: nil)
        }
        let table = [("NAXIS", "2"), ("NAXIS1", "24"), ("NAXIS2", "2")]
        XCTAssertEqual(hdu([("XTENSION", "'BINTABLE'"), ("EXTNAME", "'SCI     '")] + table).whatItHolds, "a binary table (SCI)")
        XCTAssertEqual(hdu([("XTENSION", "'TABLE   '")] + table).whatItHolds, "an ASCII table")
        XCTAssertEqual(hdu([("XTENSION", "'IMAGE   '"), ("EXTNAME", "'ERR'")] + table).whatItHolds, "an image (ERR)")
        XCTAssertEqual(hdu([("SIMPLE", "T"), ("NAXIS", "1"), ("NAXIS1", "2000")]).whatItHolds, "one row of 2000 values")
        XCTAssertEqual(hdu([("SIMPLE", "T"), ("NAXIS", "0")]).whatItHolds, "a header with no data")
    }

    /// A gzip is said to be one, whatever its name: CADC sent an ESPaDOnS
    /// product compressed as `1941103i.fits`, and Spec Viewer said it held
    /// nothing it could read (QA 76 V2).
    func testAGzipIsSaidToBeOne() async throws {
        let gzip = Data([0x1f, 0x8b, 0x08, 0x08]) + Data(repeating: 0x20, count: 2880 * 2)
        let said = "1941103i.fits is compressed with gzip, and Verbinal opens files only uncompressed"
        XCTAssertThrowsError(try FITSParser.parse(from: gzip, url: URL(fileURLWithPath: "/x/1941103i.fits"))) {
            XCTAssertEqual($0.localizedDescription, said)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("gzip-\(UUID().uuidString)/1941103i.fits")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try gzip.write(to: url)
        do {
            _ = try await FITSCube.parseStructure(source: try LocalFileCubeSource(url: url))
            XCTFail("the cube's reader read a gzip")
        } catch {
            XCTAssertEqual(error.localizedDescription, said, "the Cube Viewer's reader says it too")
        }
        XCTAssertNoThrow(try FITSParser.parse(from: SpectrumReaderTests.espadons()), "a FITS file is still read")
        XCTAssertTrue(Gzip.named("1525350p.FITS.GZ"))
        XCTAssertFalse(Gzip.named("1525350p.fits.fz"), "fpack is FITS, and read")
    }

    /// Recognised from the header is what is read from the data: never a
    /// file sent to Spec Viewer that holds no spectrum, or the reverse.
    func testRecognisingAgreesWithReading() throws {
        let files = [SpectrumReaderTests.espadons(),
                     try SpectrumReaderTests.fixture("x1d-echelle"), try SpectrumReaderTests.fixture("x1d-rows"),
                     try SpectrumReaderTests.fixture("table-no-spectrum"),
                     FITSBytes.image([c("CTYPE1", "'RA---TAN'"), c("CRVAL1", "10.0"), c("CDELT1", "0.001")], rows: [[1, 2], [3, 4]])]
        for data in files {
            let file = try FITSParser.parse(from: data)
            for hdu in file.hdus {
                for reader in SpectrumFile.readers {
                    XCTAssertEqual(reader.recognises(hdu), reader.read(hdu, in: file, data: data) != nil,
                                   "\(reader.name), HDU \(hdu.id)")
                }
            }
        }
    }
}

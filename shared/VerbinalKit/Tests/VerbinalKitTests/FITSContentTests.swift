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

    private static let spectralLine = FITSBytes.image(
        [c("CTYPE1", "'WAVE'"), c("CRVAL1", "4000.0"), c("CDELT1", "2.0")], rows: [[1, 2, 3, 4]])
    private static let cube = FITSBytes.hdu([c("SIMPLE", "T"), c("BITPIX", "-32"), c("NAXIS", "3"),
                                             c("NAXIS1", "2"), c("NAXIS2", "2"), c("NAXIS3", "3")],
                                            data: FITSBytes.float32(Array(repeating: 1, count: 12)))

    func testEachShapeGoesToItsViewer() throws {
        XCTAssertEqual(try content(SpectrumReaderTests.espadons()), .spectrum, "ESPaDOnS rows")
        let line = Self.spectralLine
        XCTAssertEqual(try content(line), .spectrum, "a 1D image with a spectral WCS")
        XCTAssertEqual(try content(SpectrumReaderTests.fixture("x1d-echelle")), .spectrum, "an HST _x1d")
        XCTAssertEqual(try content(SpectrumReaderTests.fixture("x1d-rows")), .spectrum, "a JWST x1d")
        let picture = FITSBytes.image([c("CTYPE1", "'RA---TAN'"), c("CRVAL1", "10.0"), c("CDELT1", "0.001")],
                                      rows: [[1, 2, 3], [4, 5, 6], [7, 8, 9]])
        XCTAssertEqual(try content(picture), .image)
        XCTAssertEqual(try content(SpectrumReaderTests.fixture("table-no-spectrum")), .table)
        let cube = Self.cube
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

    /// Recognised from the header is what is read from the data: never a
    /// file sent to Spec Viewer that holds no spectrum, or the reverse.
    func testRecognisingAgreesWithReading() throws {
        let files = [SpectrumReaderTests.espadons(),
                     try SpectrumReaderTests.fixture("x1d-echelle"), try SpectrumReaderTests.fixture("x1d-rows"),
                     try SpectrumReaderTests.fixture("table-no-spectrum"), Self.spectralLine, Self.cube,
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

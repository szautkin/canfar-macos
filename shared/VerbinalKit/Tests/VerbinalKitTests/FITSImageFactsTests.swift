// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// An image as a source (plan 55 2.10): what its header says of it.
final class FITSImageFactsTests: XCTestCase {
    private let wcs = [
        FITSBytes.card("CTYPE1", "'RA---TAN'"), FITSBytes.card("CTYPE2", "'DEC--TAN'"),
        FITSBytes.card("CRVAL1", "10.0"), FITSBytes.card("CRVAL2", "40.0"),
        FITSBytes.card("CRPIX1", "3.0"), FITSBytes.card("CRPIX2", "2.5"),
        FITSBytes.card("CDELT1", "-0.0001"), FITSBytes.card("CDELT2", "0.0001"),
    ]

    func testAnImagesHeaderSaysWhatWhereWhenAndThroughWhat() throws {
        let rows = (0..<4).map { y in (0..<5).map { Double($0 + y) } }
        let data = FITSBytes.image(wcs + [
            FITSBytes.card("OBJECT", "'M31'"), FITSBytes.card("FILTER", "'r.MP9601'"),
            FITSBytes.card("DATE-OBS", "'2019-10-21T08:01:02'"), FITSBytes.card("EXPTIME", "300.0"),
            FITSBytes.card("INSTRUME", "'MegaPrime'"), FITSBytes.card("TELESCOP", "'CFHT 3.6m'"),
        ], rows: rows)
        let facts = try XCTUnwrap(FITSImageFacts(try FITSParser.parse(from: data)))
        XCTAssertEqual(facts.hdu, 0)
        XCTAssertEqual(facts.width, 5)
        XCTAssertEqual(facts.height, 4)
        XCTAssertEqual(facts.object, "M31")
        XCTAssertEqual(facts.filter, "r.MP9601")
        XCTAssertEqual(facts.observed, "2019-10-21T08:01:02")
        XCTAssertEqual(facts.exposureSeconds, 300)
        XCTAssertEqual(facts.instrument, "MegaPrime")
        XCTAssertEqual(try XCTUnwrap(facts.centreRA), 10.0, accuracy: 1e-3)
        XCTAssertEqual(try XCTUnwrap(facts.centreDec), 40.0, accuracy: 1e-3)
        XCTAssertEqual(try XCTUnwrap(facts.pixelScale), 0.36, accuracy: 1e-3, "0.0001° a pixel")
    }

    func testTheCentreIsTheMiddlePixelAndAnExtensionInheritsThePrimary() throws {
        let primary = FITSBytes.hdu([FITSBytes.card("SIMPLE", "T"), FITSBytes.card("BITPIX", "8"), FITSBytes.card("NAXIS", "0"),
                                     FITSBytes.card("OBJECT", "'M31'"), FITSBytes.card("FILTER", "'g'''")])
        let extensionCards = [FITSBytes.card("XTENSION", "'IMAGE   '"), FITSBytes.card("BITPIX", "-32"),
                              FITSBytes.card("NAXIS", "2"), FITSBytes.card("NAXIS1", "5"), FITSBytes.card("NAXIS2", "4")] + wcs
        let data = primary + FITSBytes.hdu(extensionCards, data: FITSBytes.float32(Array(repeating: 1, count: 20)))
        let facts = try XCTUnwrap(FITSImageFacts(try FITSParser.parse(from: data)))
        XCTAssertEqual(facts.object, "M31")
        XCTAssertEqual(facts.filter, "g'")
        // CRPIX (3, 2.5) is the middle of 5 × 4 pixels.
        XCTAssertEqual(try XCTUnwrap(facts.centreRA), 10.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(facts.centreDec), 40.0, accuracy: 1e-9)
    }

    func testAFileWithNoImageHasNoFacts() throws {
        let spectrum = FITSBytes.image([], rows: [[1, 2, 3, 4]])
        XCTAssertNil(FITSImageFacts(try FITSParser.parse(from: spectrum)), "one axis is a spectrum, not an image")
    }
}

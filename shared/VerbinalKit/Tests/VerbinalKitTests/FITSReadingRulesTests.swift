// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import simd
@testable import VerbinalKit

private func c(_ key: String, _ value: String) -> String { FITSBytes.card(key, value) }

/// Files that lie, and the cases a reader got wrong.
final class FITSReadingRulesTests: XCTestCase {
    private func image(_ cards: [String], data: Data = Data(count: 2880)) -> Data {
        FITSBytes.hdu([c("SIMPLE", "T")] + cards, data: data)
    }

    func testImpossibleShapesAreErrorsNotTraps() {
        for cards in [[c("BITPIX", "-9223372036854775808"), c("NAXIS", "1"), c("NAXIS1", "1")],
                      [c("BITPIX", "4"), c("NAXIS", "1"), c("NAXIS1", "1")]] {
            XCTAssertThrowsError(try FITSParser.parse(from: image(cards)), "\(cards)")
        }
    }

    /// Two blocks of negative length walked back to the same header, for ever.
    func testANegativeLengthIsNoData() throws {
        let file = try FITSParser.parse(from: image([c("BITPIX", "16"), c("NAXIS", "2"), c("NAXIS1", "-5760"), c("NAXIS2", "1")]))
        XCTAssertEqual(file.hdus.map(\.dataLength), [0])
        XCTAssertThrowsError(try FITSParser.extractPixels(from: Data(count: 5760), hdu: file.hdus[0]))
    }

    func testAnHDULongerThanCanBeCountedIsReadOnce() throws {
        let file = try FITSParser.parse(from: image([c("BITPIX", "8"), c("NAXIS", "1"), c("NAXIS1", "9223372036854775000")]))
        XCTAssertEqual(file.hdus.count, 1)
        XCTAssertThrowsError(try FITSParser.extractPixels(from: Data(count: 5760), hdu: file.hdus[0]))
    }

    func testASliceReadsAsItsOwnData() throws {
        let data = image([c("BITPIX", "16"), c("NAXIS", "2"), c("NAXIS1", "2"), c("NAXIS2", "1")],
                         data: FITSBytes.int16([3, 4]))
        let slice = (Data([9]) + data).dropFirst()
        let file = try FITSParser.parse(from: slice)
        XCTAssertEqual(try FITSParser.extractPixels(from: slice, hdu: file.hdus[0]), [3, 4])
    }

    func testAnEmptyValueIsNotItsComment() {
        for text in ["KEY     = / a comment", "KEY     = ////"] {
            XCTAssertEqual(FITSParser.parseCard(text).value, "", text)
        }
        XCTAssertEqual(FITSParser.parseCard("KEY     = / a comment").comment, "a comment")
    }

    func testAnImageTooBigToCountIsRefused() {
        XCTAssertNotNil(FITSMemoryBudget.refusal(width: 3_000_000_000, height: 1_000_000_000, availableBytes: 1 << 34))
    }

    func testMaskedPixelsAreTheFloorUnderANegativeCut() throws {
        let params = FITSRenderParams(minCut: -10, maxCut: 10, stretch: .linear, colormap: .grayscale)
        let picture = try XCTUnwrap(FITSRenderEngine.render(pixels: [.nan], width: 1, height: 1, params: params))
        XCTAssertEqual(try XCTUnwrap(picture.dataProvider?.data as Data?).first, 0)
        XCTAssertNil(FITSRenderEngine.render(pixels: [1], width: -1, height: -1, params: params))
    }

    func testTheHeatRampEndsInWhite() {
        XCTAssertEqual(Array(FITSRenderEngine.colormapRGBA(.heat).suffix(4)), [255, 255, 255, 255])
    }

    func testTheSamplesAreNoMoreThanSaidAndNoDivisorOfARoundWidth() {
        XCTAssertEqual(LinearCut.stride(for: 100_000), 1)
        XCTAssertEqual(LinearCut.stride(for: 199_999), 2)
        XCTAssertEqual(LinearCut.stride(for: 1_000_000), 11)
    }

    func testTheSpreadIsTheMedianDeviationFromTheMedian() {
        for values: [Float] in [[1], [1, 2], [1, 2, 3, 10, 50], [-4, 0, 0, 1, 7, 8]] {
            let median = values[values.count / 2]
            let deviations = values.map { abs($0 - median) }.sorted()
            XCTAssertEqual(LinearCut.centreAndSpread(values).spread, deviations[deviations.count / 2] * 1.4826, "\(values)")
        }
    }

    private func wcs(_ ctype: String, cd: simd_double2x2 = simd_double2x2(diagonal: [-1e-3, 1e-3]),
                     sip: SIPDistortion? = nil) -> FITSWCSTransform {
        FITSWCSTransform(crpix1: 0, crpix2: 0, crval1: 10, crval2: 0, cd: cd, cdInv: cd.inverse,
                         ctype1: "RA---\(ctype)", ctype2: "DEC--\(ctype)", sip: sip)
    }

    func testTheFarSideOfASINSkyHasNoPixel() {
        XCTAssertNil(wcs("SIN").worldToPixel(ra: 190, dec: 0))
        XCTAssertNotNil(wcs("SIN").worldToPixel(ra: 100, dec: 0), "the limb itself")
    }

    /// Right ascension is within one turn, at the reference pixel and beside it.
    func testARightAscensionIsWithinOneTurn() throws {
        let cd = simd_double2x2(diagonal: [-1e-3, 1e-3])
        for (written, read) in [(10.0, 10.0), (0, 0), (350, 350), (-10, 350), (370, 10), (-370, 350)] {
            let sky = FITSWCSTransform(crpix1: 0, crpix2: 0, crval1: written, crval2: 20, cd: cd, cdInv: cd.inverse,
                                       ctype1: "RA---TAN", ctype2: "DEC--TAN")
            let reference = try XCTUnwrap(sky.worldToPixel(ra: read, dec: 20))
            XCTAssertEqual(sky.pixelToWorld(x: reference.x.rounded(), y: reference.y.rounded()).ra, read, "\(written)")
            let beside = sky.pixelToWorld(x: reference.x.rounded() - 1, y: reference.y.rounded()).ra
            XCTAssertEqual(beside, read, accuracy: 0.01, "\(written)")
        }
    }

    func testAPixelScaleIsOfTheColumnsOfCD() {
        let skewed = simd_double2x2(columns: (simd_double2(1e-3, 0), simd_double2(2e-3, 2e-3)))
        XCTAssertEqual(wcs("TAN", cd: skewed).pixelScaleArcsec, (1e-3 * 2e-3 * 2.0.squareRoot()).squareRoot() * 3600,
                       accuracy: 1e-9)
    }

    func testLowercaseProjectionsAreRead() {
        XCTAssertEqual(wcs("tan").projection, .tan)
    }

    func testAnInfiniteMatrixIsNoWCS() {
        XCTAssertFalse(wcs("TAN", cd: simd_double2x2(diagonal: [.infinity, 1])).isValid)
    }

    func testADistortionWithNoInverseThereSaysSo() {
        // u + u² never goes below -1/4.
        let sip = SIPDistortion(a: [.init(p: 2, q: 0, coefficient: 1)], b: [])
        XCTAssertNil(sip.distortedOffsets(U: -100, V: 0))
        XCTAssertEqual(sip.distortedOffsets(U: 6, V: 3)?.u ?? 0, 2, accuracy: 1e-9)
        // And along the other axis.
        let other = SIPDistortion(a: [], b: [.init(p: 0, q: 2, coefficient: 1)])
        XCTAssertNil(other.distortedOffsets(U: 0, V: -100))
        XCTAssertEqual(other.distortedOffsets(U: 3, V: 6)?.v ?? 0, 2, accuracy: 1e-9)
    }
}

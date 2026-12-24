// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import simd
@testable import Verbinal
import VerbinalKit

/// Tests for BlinkAligner, mirroring Windows BlinkAlignerTests.cs.
final class BlinkAlignerTests: XCTestCase {

    private let tolerance = 1.5  // sub-pixel accuracy is sufficient for blink alignment

    // MARK: - Helpers

    /// Create a simple WCS at `(crval1, crval2)` with pixel scale `cdelt` (deg/px)
    /// and optional rotation `rotaDeg` degrees.
    private func makeWCS(
        crval1: Double, crval2: Double,
        cdelt: Double,
        rotaDeg: Double = 0,
        crpix1: Double = 512, crpix2: Double = 512
    ) -> FITSWCSTransform {
        let rota = rotaDeg * .pi / 180.0
        // Typical astronomical CD matrix (RA increases leftward → CD1_1 negative)
        let cd = simd_double2x2(columns: (
            simd_double2(-cdelt * cos(rota), cdelt * sin(rota)),  // (CD1_1, CD2_1)
            simd_double2( cdelt * sin(rota), cdelt * cos(rota))   // (CD1_2, CD2_2)
        ))
        return FITSWCSTransform(
            crpix1: crpix1 - 1,  // FITS 1-based → 0-based
            crpix2: crpix2 - 1,
            crval1: crval1,
            crval2: crval2,
            cd: cd,
            cdInv: simd_inverse(cd),
            ctype1: "RA---TAN",
            ctype2: "DEC--TAN"
        )
    }

    // MARK: - computeMatchedZoom

    func testMatchedZoom_SameField_ReturnsSameZoom() {
        // Equal angular fields → overlay matches A's zoom exactly.
        let zoom = BlinkAligner.computeMatchedZoom(zoomA: 2.0, angularFieldA: 1024, angularFieldB: 1024)
        XCTAssertEqual(zoom, 2.0, accuracy: 1e-10)
    }

    func testMatchedZoom_WiderFieldB_MoreZoom() {
        // B covers a 2x wider sky field → stretched into A's box it looks 2x
        // smaller, so it needs double the zoom to match A's on-screen scale.
        let zoom = BlinkAligner.computeMatchedZoom(zoomA: 2.0, angularFieldA: 1024, angularFieldB: 2048)
        XCTAssertEqual(zoom, 4.0, accuracy: 1e-10)
    }

    func testMatchedZoom_NarrowerFieldB_LessZoom() {
        // B covers half the sky field → needs half the zoom.
        let zoom = BlinkAligner.computeMatchedZoom(zoomA: 2.0, angularFieldA: 1024, angularFieldB: 512)
        XCTAssertEqual(zoom, 1.0, accuracy: 1e-10)
    }

    func testMatchedZoom_EqualPixelScaleDifferentWidth_ScalesWithField() {
        // Regression for the "tiny square" bug: with EQUAL pixel scales but very
        // different image widths, the field-width term must still drive the
        // match. The old pixel-scale-ratio form ignored width and returned
        // zoomA unchanged, shrinking a wide-vs-narrow overlay to a speck.
        // angularFieldA = 200·1", angularFieldB = 4000·1" → 20x wider field.
        let zoom = BlinkAligner.computeMatchedZoom(zoomA: 1.0, angularFieldA: 200, angularFieldB: 4000)
        XCTAssertEqual(zoom, 20.0, accuracy: 1e-10)
    }

    func testMatchedZoom_ZeroFieldA_ReturnsSameZoom() {
        // Guard against division by zero on either field.
        XCTAssertEqual(
            BlinkAligner.computeMatchedZoom(zoomA: 1.5, angularFieldA: 0.0, angularFieldB: 100),
            1.5, accuracy: 1e-10
        )
        XCTAssertEqual(
            BlinkAligner.computeMatchedZoom(zoomA: 1.5, angularFieldA: 100, angularFieldB: 0.0),
            1.5, accuracy: 1e-10
        )
    }

    // MARK: - computeCenterTranslate

    func testCenterTranslate_ImageCenter_ZeroTranslate() {
        // When the reference point is at the image center and scale=1, rotation=0,
        // translate should be zero (image is already centered on canvas if imgW==canvasW).
        let (tx, ty) = BlinkAligner.computeCenterTranslate(
            localX: 512, localY: 512,
            scaleX: 1.0, scaleY: 1.0,
            rotation: 0,
            imgW: 1024, imgH: 1024
        )
        XCTAssertEqual(tx, 0, accuracy: 1e-6)
        XCTAssertEqual(ty, 0, accuracy: 1e-6)
    }

    /// A point off the centre, scaled and turned, comes back to the centre.
    func testCenterTranslate_OffCentreScaledAndTurned() {
        let straight = BlinkAligner.computeCenterTranslate(localX: 612, localY: 562, scaleX: -2, scaleY: 3,
                                                           rotation: 0, imgW: 1024, imgH: 1024)
        XCTAssertEqual(straight.translateX, 200, accuracy: 1e-6)
        XCTAssertEqual(straight.translateY, -150, accuracy: 1e-6)
        let turned = BlinkAligner.computeCenterTranslate(localX: 612, localY: 512, scaleX: 2, scaleY: 2,
                                                         rotation: .pi / 2, imgW: 1024, imgH: 1024)
        XCTAssertEqual(turned.translateX, 0, accuracy: 1e-6)
        XCTAssertEqual(turned.translateY, -200, accuracy: 1e-6)
    }

    // MARK: - computeAlignedTransform

    func testAlignedTransform_SameWCS_CentersReferencePoint() throws {
        // With identical WCS, the reference point (crval) should map to canvas center.
        let wcs = makeWCS(crval1: 180, crval2: 45, cdelt: 0.001)

        let result = BlinkAligner.computeAlignedTransform(
            wcsA: wcs, wcsB: wcs,
            rotationA: 0, zoomA: 1.0,
            referenceRA: 180, referenceDec: 45,
            imageWidthB: 1024, imageHeightB: 1024
        )

        let transform = try XCTUnwrap(result)
        XCTAssertEqual(transform.scaleX, 1, accuracy: 1e-9)
        XCTAssertEqual(transform.scaleY, 1, accuracy: 1e-9)
        XCTAssertEqual(transform.rotation, 0, accuracy: 1e-9)
        // The reference's place in the image, moved by the translate, is the canvas centre.
        let pixel = try XCTUnwrap(wcs.worldToPixel(ra: 180, dec: 45))
        let display = FITSDisplayGrid(width: 1024, height: 1024).display(ofPixel: pixel.x, pixel.y)
        XCTAssertEqual(display.x - 512 + transform.translateX, 0, accuracy: 1e-6)
        XCTAssertEqual(display.y - 512 + transform.translateY, 0, accuracy: 1e-6)
    }

    func testAlignedTransform_DifferentPixelScale_MatchesZoom() throws {
        // B has 2x coarser pixels (same width) → 2x wider field → matched zoom = 2·A's zoom.
        let wcsA = makeWCS(crval1: 180, crval2: 45, cdelt: 0.001) // ~3.6"/px
        let wcsB = makeWCS(crval1: 180, crval2: 45, cdelt: 0.002) // ~7.2"/px
        let zoomA = 2.0
        // Both images are 1024 px wide, so the field ratio equals the pixel-scale
        // ratio here (B 2x coarser → 2x wider field → matched zoom = 2·zoomA).
        let result = BlinkAligner.computeAlignedTransform(
            wcsA: wcsA, wcsB: wcsB,
            rotationA: 0, zoomA: zoomA,
            referenceRA: 180, referenceDec: 45,
            imageWidthB: 1024, imageHeightB: 1024
        )

        let transform = try XCTUnwrap(result)
        XCTAssertEqual(transform.scaleY, 4, accuracy: 1e-6)
        XCTAssertEqual(transform.scaleX, 4, accuracy: 1e-6)
    }

    func testAlignedTransform_SameParity_ScaleXPositive() throws {
        // Both images have same parity flip (both have negative det) → scaleX positive.
        // A standard astronomical CD matrix with negative CD1_1 has det > 0 (parity flip).
        // Create two images with same parity.
        let wcsA = makeWCS(crval1: 180, crval2: 45, cdelt: 0.001)
        let wcsB = makeWCS(crval1: 180, crval2: 45, cdelt: 0.001)
        XCTAssertEqual(wcsA.hasParityFlip, wcsB.hasParityFlip,
                       "Both test WCS should have same parity")

        let result = BlinkAligner.computeAlignedTransform(
            wcsA: wcsA, wcsB: wcsB,
            rotationA: 0, zoomA: 1.0,
            referenceRA: 180, referenceDec: 45,
            imageWidthB: 1024, imageHeightB: 1024
        )

        // Same parity → no mirror → scaleX is positive
        XCTAssertGreaterThan(try XCTUnwrap(result).scaleX, 0, "scaleX should be positive when parity matches")
    }

    func testAlignedTransform_OppositeParity_ScaleXNegative() throws {
        let wcs = makeWCS(crval1: 180, crval2: 45, cdelt: 0.001)
        let other = mirrored(wcs)
        XCTAssertNotEqual(wcs.hasParityFlip, other.hasParityFlip)
        let result = BlinkAligner.computeAlignedTransform(
            wcsA: wcs, wcsB: other,
            rotationA: 0, zoomA: 1.0,
            referenceRA: 180, referenceDec: 45,
            imageWidthB: 1024, imageHeightB: 1024
        )
        XCTAssertEqual(try XCTUnwrap(result).scaleX, -1, accuracy: 1e-9, "mirrored")
    }

    /// Every point of the sky that A shows falls at the same place in the
    /// overlay of B, whatever way each is turned, mirrored or scaled.
    func testAlignedTransform_PutsTheSameSkyUnderTheSamePointOfTheCanvas() throws {
        let wcsA = makeWCS(crval1: 180, crval2: 45, cdelt: 0.001, rotaDeg: 20)
        let others = [makeWCS(crval1: 180.01, crval2: 45.005, cdelt: 0.002, rotaDeg: 50, crpix1: 300, crpix2: 400),
                      mirrored(makeWCS(crval1: 180, crval2: 45, cdelt: 0.0005, rotaDeg: -35))]
        let size = CGSize(width: 1024, height: 768), canvas = CGSize(width: 1200, height: 900)
        for wcsB in others {
            for flipped in [false, true] {
                let view = ViewportTransform(zoom: 1.5, rotation: 0.4, flipX: flipped, panX: 40, panY: -25,
                                             imageSize: size, canvasSize: canvas)
                let gridA = FITSDisplayGrid(width: 1024, height: 768), gridB = FITSDisplayGrid(width: 600, height: 900)
                func onScreenA(_ ra: Double, _ dec: Double) throws -> CGPoint {
                    let pixel = try XCTUnwrap(wcsA.worldToPixel(ra: ra, dec: dec))
                    return view.imageToScreen(gridA.display(ofPixel: pixel.x, pixel.y))
                }
                let reference = try onScreenA(180.002, 45.001)
                let overlay = try XCTUnwrap(BlinkAligner.computeAlignedTransform(
                    wcsA: wcsA, wcsB: wcsB, rotationA: view.rotation, flipXA: flipped, zoomA: view.zoom,
                    referenceRA: 180.002, referenceDec: 45.001, imageWidthB: 600, imageHeightB: 900,
                    anchor: CGPoint(x: reference.x - canvas.width / 2, y: reference.y - canvas.height / 2)))
                for (ra, dec) in [(180.002, 45.001), (180.002, 45.06), (180.08, 45.001)] {
                    let pixel = try XCTUnwrap(wcsB.worldToPixel(ra: ra, dec: dec))
                    let display = gridB.display(ofPixel: pixel.x, pixel.y)
                    let dx = (display.x - 300) * overlay.scaleX, dy = (display.y - 450) * overlay.scaleY
                    let c = cos(overlay.rotation), sn = sin(overlay.rotation)
                    let inB = CGPoint(x: canvas.width / 2 + overlay.translateX + dx * c - dy * sn,
                                      y: canvas.height / 2 + overlay.translateY + dx * sn + dy * c)
                    let inA = try onScreenA(ra, dec)
                    XCTAssertEqual(inB.x, inA.x, accuracy: tolerance, "x of \(ra), \(dec), flipped \(flipped)")
                    XCTAssertEqual(inB.y, inA.y, accuracy: tolerance, "y of \(ra), \(dec), flipped \(flipped)")
                }
            }
        }
    }

    /// `wcs` with RA running the other way across the pixels.
    private func mirrored(_ wcs: FITSWCSTransform) -> FITSWCSTransform {
        let cd = simd_double2x2(columns: (-wcs.cd.columns.0, wcs.cd.columns.1))
        return FITSWCSTransform(crpix1: wcs.crpix1, crpix2: wcs.crpix2, crval1: wcs.crval1, crval2: wcs.crval2,
                                cd: cd, cdInv: simd_inverse(cd), ctype1: wcs.ctype1, ctype2: wcs.ctype2)
    }

    func testAlignedTransform_DistantReference_ReturnsFiniteTransform() throws {
        // A reference far from image B still gives a transform, centred as best it can.
        let wcsA = makeWCS(crval1: 180, crval2: 45, cdelt: 0.001)
        let wcsB = makeWCS(crval1: 90, crval2: 0, cdelt: 0.001) // far away

        let result = BlinkAligner.computeAlignedTransform(
            wcsA: wcsA, wcsB: wcsB,
            rotationA: 0, zoomA: 1.0,
            referenceRA: 180, referenceDec: 45,
            imageWidthB: 1024, imageHeightB: 1024
        )

        // A transform (possibly with large translate) rather than nil
        let transform = try XCTUnwrap(result)
        for value in [transform.scaleX, transform.scaleY, transform.rotation, transform.translateX, transform.translateY] {
            XCTAssertTrue(value.isFinite, "\(transform)")
        }
    }

    // MARK: - FITSTabHostModel blink state machine

    @MainActor
    func testStartBlink_SetsIsBlinking() {
        let host = FITSTabHostModel()
        _ = host.addTab()
        _ = host.addTab()
        host.startBlink(tabA: 0, tabB: 1)
        XCTAssertTrue(host.blink.isOn)
        XCTAssertFalse(host.blink.isPaused)
        host.blink.stop()
    }

    @MainActor
    func testStartBlink_SetsActiveTabToA() {
        let host = FITSTabHostModel()
        _ = host.addTab()
        _ = host.addTab()
        host.activeTabIndex = 1
        host.startBlink(tabA: 0, tabB: 1)
        // Active tab should stay on A (0), not switch
        XCTAssertEqual(host.activeTabIndex, 0)
        host.blink.stop()
    }

    @MainActor
    func testStopBlink_ClearsState() {
        let host = FITSTabHostModel()
        _ = host.addTab()
        _ = host.addTab()
        host.startBlink(tabA: 0, tabB: 1)
        host.blink.stop()
        XCTAssertFalse(host.blink.isOn)
        XCTAssertFalse(host.blink.isPaused)
        XCTAssertNil(host.blink.overlay)
        XCTAssertNil(host.blink.transform)
        XCTAssertEqual(host.blink.opacity, 0)
    }

    @MainActor
    func testShowBlinkA_FreezesAtZero() {
        let host = FITSTabHostModel()
        _ = host.addTab()
        _ = host.addTab()
        host.startBlink(tabA: 0, tabB: 1)
        host.blink.showA()
        XCTAssertEqual(host.blink.opacity, 0)
        XCTAssertTrue(host.blink.isPaused)
        host.blink.stop()
    }

    @MainActor
    func testShowBlinkB_FreezesAtOne() {
        let host = FITSTabHostModel()
        _ = host.addTab()
        _ = host.addTab()
        host.startBlink(tabA: 0, tabB: 1)
        host.blink.showB()
        XCTAssertEqual(host.blink.opacity, 1)
        XCTAssertTrue(host.blink.isPaused)
        host.blink.stop()
    }

    @MainActor
    func testStartBlink_InvalidIndices_DoesNotStart() {
        let host = FITSTabHostModel()
        _ = host.addTab()
        host.startBlink(tabA: 0, tabB: 99)  // tabB out of range
        XCTAssertFalse(host.blink.isOn)
    }

    @MainActor
    func testStartBlink_SameTab_DoesNotStart() {
        let host = FITSTabHostModel()
        _ = host.addTab()
        _ = host.addTab()
        host.startBlink(tabA: 0, tabB: 0)  // same tab
        XCTAssertFalse(host.blink.isOn)
    }

    @MainActor
    func testCloseTabWhileBlinking_StopsBlink() {
        let host = FITSTabHostModel()
        _ = host.addTab()
        _ = host.addTab()
        host.startBlink(tabA: 0, tabB: 1)
        XCTAssertTrue(host.blink.isOn)
        host.closeTab(at: 1)
        XCTAssertFalse(host.blink.isOn, "Closing a blink tab should stop blink")
    }
}

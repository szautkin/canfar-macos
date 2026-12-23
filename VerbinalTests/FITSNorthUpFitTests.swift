// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CoreGraphics
import XCTest
import VerbinalKit
@testable import Verbinal

/// North Up turns the image; a view that showed all of it still does
/// (plan 15 V4, QA M6: on the JADES frame, north at 61.47°, the corners
/// were cut off).
@MainActor
final class FITSNorthUpFitTests: XCTestCase {

    private let canvas = CGSize(width: 800, height: 600)

    /// A 2000×1000 image whose north is 61.47° from up.
    private func model() -> FITSViewerModel {
        let model = FITSViewerModel()
        let theta = 61.47 * Double.pi / 180, scale = 0.00001
        FITSTestFixtures.loadRamp(into: model, width: 2000, height: 1000, wcsCards: [
            ("CTYPE1", "'RA---TAN'"), ("CTYPE2", "'DEC--TAN'"),
            ("CRVAL1", "53.16"), ("CRVAL2", "-27.78"), ("CRPIX1", "1000"), ("CRPIX2", "500"),
            ("CD1_1", "\(-scale * cos(theta))"), ("CD1_2", "\(scale * sin(theta))"),
            ("CD2_1", "\(scale * sin(theta))"), ("CD2_2", "\(scale * cos(theta))"),
        ])
        model.lastCanvasSize = canvas
        return model
    }

    private func cornersOnCanvas(_ model: FITSViewerModel) throws -> Bool {
        let v = model.viewport
        let transform = ViewportTransform(zoom: v.zoom, rotation: v.rotation, flipX: v.flipX, panX: v.panX, panY: v.panY,
                                          imageSize: CGSize(width: 2000, height: 1000), canvasSize: canvas)
        let corners = [CGPoint(x: 0, y: 0), CGPoint(x: 2000, y: 0), CGPoint(x: 0, y: 1000), CGPoint(x: 2000, y: 1000)]
        return corners.map(transform.imageToScreen).allSatisfy {
            $0.x >= -0.5 && $0.x <= canvas.width + 0.5 && $0.y >= -0.5 && $0.y <= canvas.height + 0.5
        }
    }

    func testAFittedViewStaysWholeWhenTurnedNorthUp() throws {
        let model = model()
        model.fitToWindow(canvasSize: canvas)
        XCTAssertTrue(try cornersOnCanvas(model))

        model.applyNorthUp()

        XCTAssertNotEqual(model.viewport.rotation, 0, accuracy: 0.1)
        XCTAssertTrue(try cornersOnCanvas(model), "every corner still on the canvas")
        XCTAssertTrue(model.isFitted(canvasSize: canvas))
    }

    /// North is up and east is left, whichever way the image is turned and
    /// whether or not its axes are mirrored: read from where the WCS puts a
    /// point a little north, and one a little east, on screen.
    func testNorthIsUpAndEastIsLeft() throws {
        for degrees in [0.0, 30, 61.47, 179, -120] {
            for mirrored in [false, true] {
                let model = turned(degrees, mirrored: mirrored)
                model.applyNorthUp()
                let (north, east) = try directions(of: model)
                let what = "north at \(degrees)°, mirrored \(mirrored)"
                XCTAssertEqual(north.dx, 0, accuracy: 0.01, what)
                XCTAssertLessThan(north.dy, -0.99, what)
                XCTAssertEqual(east.dy, 0, accuracy: 0.01, what)
                XCTAssertLessThan(east.dx, -0.99, what)
            }
        }
    }

    /// A linked tab shows the same north as the one it follows.
    func testALinkedTabTurnsToTheSameNorth() throws {
        for mirrored in [false, true] {
            let host = FITSTabHostModel()
            let first = turned(20, mirrored: false, in: host.addTab())
            let second = turned(75, mirrored: mirrored, in: host.addTab())
            host.linkedState.linkZoom = true
            host.activeTabIndex = 0
            first.applyNorthUp()
            first.viewport.rotation += 0.3
            host.writeToStore(zoomFrom: first)
            host.activeTabIndex = 1
            let (a, b) = (try directions(of: first).north, try directions(of: second).north)
            XCTAssertEqual(a.dx, b.dx, accuracy: 0.01, "mirrored \(mirrored)")
            XCTAssertEqual(a.dy, b.dy, accuracy: 0.01, "mirrored \(mirrored)")
        }
    }

    /// An image whose north is `degrees` clockwise from up, east to its left
    /// or, `mirrored`, to its right.
    @discardableResult
    private func turned(_ degrees: Double, mirrored: Bool, in model: FITSViewerModel? = nil) -> FITSViewerModel {
        let model = model ?? FITSViewerModel()
        let theta = degrees * Double.pi / 180, scale = 0.00001, hand = mirrored ? 1.0 : -1.0
        FITSTestFixtures.loadRamp(into: model, width: 2000, height: 1000, wcsCards: [
            ("CTYPE1", "'RA---TAN'"), ("CTYPE2", "'DEC--TAN'"),
            ("CRVAL1", "53.16"), ("CRVAL2", "-27.78"), ("CRPIX1", "1000"), ("CRPIX2", "500"),
            ("CD1_1", "\(hand * scale * cos(theta))"), ("CD1_2", "\(-hand * scale * sin(theta))"),
            ("CD2_1", "\(scale * sin(theta))"), ("CD2_2", "\(scale * cos(theta))"),
        ])
        model.lastCanvasSize = canvas
        return model
    }

    /// Which way north and east go on the canvas, as unit steps.
    private func directions(of model: FITSViewerModel) throws -> (north: CGVector, east: CGVector) {
        let wcs = try XCTUnwrap(model.wcs), size = CGSize(width: 2000, height: 1000)
        let here = wcs.pixelToWorld(x: 1000, y: 500)
        func onScreen(_ ra: Double, _ dec: Double) throws -> CGPoint {
            let pixel = try XCTUnwrap(wcs.worldToPixel(ra: ra, dec: dec))
            return model.imageToScreen(FITSViewerModel.displayPoint(ofFITS: pixel, naxis2: 1000), imgSize: size, canvasSize: canvas)
        }
        let from = try onScreen(here.ra, here.dec)
        func step(to point: CGPoint) -> CGVector {
            let dx = point.x - from.x, dy = point.y - from.y, length = hypot(dx, dy)
            return CGVector(dx: dx / length, dy: dy / length)
        }
        return (step(to: try onScreen(here.ra, here.dec + 0.001)), step(to: try onScreen(here.ra + 0.001, here.dec)))
    }

    func testAZoomedInViewKeepsItsZoom() throws {
        let model = model()
        model.fitToWindow(canvasSize: canvas)
        model.viewport.zoom *= 3
        let zoom = model.viewport.zoom

        model.applyNorthUp()

        XCTAssertEqual(model.viewport.zoom, zoom, "the person's zoom is theirs")
    }

    func testTheTurnedBoxIsWhatIsFitted() {
        let size = CGSize(width: 2000, height: 1000)
        XCTAssertEqual(ViewportTransform.fitZoom(imageSize: size, canvasSize: canvas), 0.4)
        let turned = ViewportTransform.fitZoom(imageSize: size, canvasSize: canvas, rotation: .pi / 2)
        XCTAssertEqual(turned ?? 0, 0.3, accuracy: 1e-9, "a quarter turn fits 1000 wide by 2000 high")
    }
}

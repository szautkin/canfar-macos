// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import AppKit
import SwiftUI
import VerbinalKit
@testable import Verbinal

/// Select Area (Windows parity): a box dragged on the FITS image — armed
/// from its button, or with ⌘ held — opens Export Figure on the pixels it
/// covers.
@MainActor
final class FITSAreaSelectionTests: XCTestCase {

    /// A 100×100 image at 4 points a pixel on an 800×600 canvas: it covers
    /// x 200…600 and y 100…500 of the canvas.
    private func tab() -> FITSViewerModel {
        let model = FITSViewerModel()
        FITSTestFixtures.loadRamp(into: model)
        model.renderedImage = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.makeImage()
        model.lastCanvasSize = screen
        model.viewport.zoom = 4
        model.viewport.panX = 0
        model.viewport.panY = 0
        return model
    }

    private let screen = CGSize(width: 800, height: 600)

    // MARK: - The pixels a box covers

    func testABoxCoversWholePixelsInFITSRowsGoingUp() throws {
        let model = tab()
        let region = model.areaRegion(from: CGPoint(x: 240, y: 140), to: CGPoint(x: 360, y: 300), canvasSize: screen)
        XCTAssertEqual(region, .box(x: 10, y: 50, width: 30, height: 40), "display rows 10…50 are FITS rows 50…90")
        XCTAssertEqual(try model.figureRect(XCTUnwrap(region), marks: []), CGRect(x: 10, y: 10, width: 30, height: 40),
                       "the figure is of the pixels under the box")
        XCTAssertEqual(model.areaRegion(from: CGPoint(x: 360, y: 300), to: CGPoint(x: 240, y: 140), canvasSize: screen), region,
                       "dragged either way")
        XCTAssertEqual(model.areaRegion(from: CGPoint(x: 241, y: 141), to: CGPoint(x: 359, y: 299), canvasSize: screen), region,
                       "a part of a pixel is the whole pixel")
    }

    func testABoxPartlyOffTheImageIsCutToItAndOneOffItIsNothing() {
        let model = tab()
        XCTAssertEqual(model.areaRegion(from: CGPoint(x: 100, y: 50), to: CGPoint(x: 240, y: 140), canvasSize: screen),
                       .box(x: 0, y: 90, width: 10, height: 10))
        XCTAssertNil(model.areaRegion(from: .zero, to: CGPoint(x: 100, y: 50), canvasSize: screen))
        XCTAssertNil(FITSViewerModel().areaRegion(from: .zero, to: CGPoint(x: 10, y: 10), canvasSize: screen), "no image")
    }

    func testAFlippedViewIsReadAsItIsShown() {
        let model = tab()
        model.viewport.flipX = true
        XCTAssertEqual(model.areaRegion(from: CGPoint(x: 240, y: 140), to: CGPoint(x: 360, y: 300), canvasSize: screen),
                       .box(x: 60, y: 50, width: 30, height: 40), "the left of the canvas is the right of the image")
    }

    func testLettingGoOpensExportFigureOnTheBoxAndGoesBackToPanning() {
        let model = tab()
        let canvas = MarkEditor(store: MarkStore(persistence: nil))
        canvas.tool = .selectArea
        model.areaBand = CGRect(x: 240, y: 140, width: 120, height: 160)
        XCTAssertNil(model.finishArea(from: CGPoint(x: 240, y: 140), to: CGPoint(x: 360, y: 300), canvasSize: screen, canvas: canvas))
        XCTAssertEqual(model.figureRegion, .box(x: 10, y: 50, width: 30, height: 40))
        XCTAssertEqual(canvas.tool, .pan)
        XCTAssertNil(model.areaBand)
        XCTAssertEqual(model.figureRegion?.boxSize?.width, 30)

        let off = tab()
        canvas.tool = .selectArea
        XCTAssertNotNil(off.finishArea(from: .zero, to: CGPoint(x: 100, y: 50), canvasSize: screen, canvas: canvas))
        XCTAssertNil(off.figureRegion, "nothing to export")
        XCTAssertEqual(canvas.tool, .selectArea, "still armed, to try again")
    }

    /// Plan 38 P1a: one tool at a time — the pencil and Select Area never
    /// both claim a press.
    func testSelectAreaAndDrawingAreOneToolAtATime() {
        let model = tab()
        let canvas = MarkEditor(store: MarkStore(persistence: nil))
        canvas.drawArmed = true
        XCTAssertNil(canvas.setSelectingArea(true, over: model))
        XCTAssertEqual(canvas.tool, .selectArea)
        XCTAssertFalse(canvas.drawArmed, "arming Select Area puts the pencil down")
        canvas.drawArmed = true
        XCTAssertFalse(canvas.selectingArea, "and the pencil puts Select Area down")
        canvas.drawArmed = false
        XCTAssertEqual(canvas.tool, .pan)
        XCTAssertNotNil(canvas.setSelectingArea(true, over: FITSViewerModel()), "no image, no area")
    }

    // MARK: - The gesture

    private final class Seen {
        var bands: [CGRect?] = []
        var ended: [(CGPoint, CGPoint)] = []
        var clicks: [CGPoint] = []
        var drags = 0
        var disarmed = 0
    }

    private func canvasView(armed: Bool, _ seen: Seen) -> ScrollCaptureNSView {
        let view = ScrollCaptureNSView(frame: NSRect(origin: .zero, size: screen))
        view.onClick = { seen.clicks.append($0) }
        view.onDrag = { _, _ in seen.drags += 1 }
        view.area = .init(armed: armed, changed: { seen.bands.append($0) }, ended: { seen.ended.append(($0, $1)) },
                          disarm: { seen.disarmed += 1 })
        return view
    }

    /// A mouse event at `point` on the canvas (y down, as the canvas reads it).
    private func mouse(_ type: NSEvent.EventType, _ point: CGPoint, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: CGPoint(x: point.x, y: screen.height - point.y), modifierFlags: flags,
                           timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    func testCommandDragDrawsABoxAndABareDragPans() {
        let seen = Seen()
        let view = canvasView(armed: false, seen)
        view.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 240, y: 140), .command))
        view.mouseDragged(with: mouse(.leftMouseDragged, CGPoint(x: 360, y: 300), .command))
        view.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: 360, y: 300), .command))
        XCTAssertEqual(seen.bands.last, CGRect(x: 240, y: 140, width: 120, height: 160))
        XCTAssertEqual(seen.ended.map(\.0), [CGPoint(x: 240, y: 140)])
        XCTAssertEqual(seen.ended.map(\.1), [CGPoint(x: 360, y: 300)])
        XCTAssertEqual(seen.drags, 0, "no pan")

        view.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 240, y: 140)))
        view.mouseDragged(with: mouse(.leftMouseDragged, CGPoint(x: 360, y: 300)))
        view.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: 360, y: 300)))
        XCTAssertEqual(seen.drags, 1, "a bare drag pans, as before")
        XCTAssertEqual(seen.ended.count, 1)
    }

    /// What is dragged or scrolled goes with the hand, both ways: up and down were turned around in the
    /// FITS and Cube Viewers (the person, QA 100, V12).
    func testADragAndAScrollMoveTheImageWithTheHand() throws {
        let view = canvasView(armed: false, Seen())
        var moved = CGSize.zero
        view.onDrag = { moved = CGSize(width: moved.width + $0, height: moved.height + $1) }
        view.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 240, y: 140)))
        for point in [CGPoint(x: 260, y: 170), CGPoint(x: 300, y: 260), CGPoint(x: 290, y: 240)] {
            view.mouseDragged(with: mouse(.leftMouseDragged, point))
        }
        view.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: 290, y: 240)))
        XCTAssertEqual(moved, CGSize(width: 50, height: 100), "right and down, as far as the pointer")

        // Fingers going right and down: macOS's own scroll views show what is above, so it comes down.
        let wheel = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 30, wheel2: 10, wheel3: 0))
        var panned = CGSize.zero
        view.onPan = { panned = CGSize(width: $0, height: $1) }
        view.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: wheel)))
        XCTAssertEqual(panned, CGSize(width: 10, height: 30))
    }

    /// In the viewer itself: the pixel taken is the pixel under the pointer all along.
    func testThePixelTakenStaysUnderThePointer() throws {
        let model = tab()
        model.renderedImage = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.makeImage()
        let canvas = CGSize(width: 400, height: 300)
        try LaidOut.window(FITSImageView(model: model), canvas) { host in
            let view = try XCTUnwrap(LaidOut.views(ScrollCaptureNSView.self, in: host).first)
            let size = view.bounds.size, image = try XCTUnwrap(model.imageSize)
            @MainActor func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: view.convert(CGPoint(x: point.x, y: size.height - point.y), to: nil),
                                   modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                                   clickCount: 1, pressure: 1)!
            }
            let from = CGPoint(x: 150, y: 100), to = CGPoint(x: 190, y: 170)
            let taken = model.screenToImage(from, imgSize: image, canvasSize: size)
            view.mouseDown(with: event(.leftMouseDown, from))
            view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 170, y: 120)))
            view.mouseDragged(with: event(.leftMouseDragged, to))
            view.mouseUp(with: event(.leftMouseUp, to))
            let now = model.screenToImage(to, imgSize: image, canvasSize: size)
            XCTAssertEqual(now.x, taken.x, accuracy: 0.01)
            XCTAssertEqual(now.y, taken.y, accuracy: 0.01)
        }
    }

    func testArmedEveryDragDrawsABox() {
        let seen = Seen()
        let view = canvasView(armed: true, seen)
        view.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 240, y: 140)))
        view.mouseDragged(with: mouse(.leftMouseDragged, CGPoint(x: 300, y: 200)))
        view.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: 300, y: 200)))
        XCTAssertEqual(seen.ended.count, 1)
        XCTAssertEqual(seen.drags, 0)
    }

    func testACommandClickIsStillAClickAndEscapePutsSelectAreaDown() {
        let seen = Seen()
        let view = canvasView(armed: false, seen)
        view.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 240, y: 140), .command))
        view.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: 240, y: 140), .command))
        XCTAssertEqual(seen.clicks, [CGPoint(x: 240, y: 140)])
        XCTAssertTrue(seen.ended.isEmpty)

        let armed = Seen()
        let armedView = canvasView(armed: true, armed)
        armedView.mouseDown(with: mouse(.leftMouseDown, CGPoint(x: 240, y: 140)))
        armedView.mouseUp(with: mouse(.leftMouseUp, CGPoint(x: 240, y: 140)))
        XCTAssertTrue(armed.clicks.isEmpty, "armed, a click places nothing")
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                      context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                      isARepeat: false, keyCode: 53)!
        armedView.keyDown(with: escape)
        XCTAssertEqual(armed.disarmed, 1)
    }

    // MARK: - An assistant

    private func ctx() -> AIToolContext {
        AIToolContext(origin: .external(clientID: "test"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
    }

    func testAnAssistantArmsSelectAreaForThePersonAndReadsIt() async throws {
        let state = AppState()
        let model = state.fitsTabHost.addTab()
        FITSTestFixtures.loadRamp(into: model, path: "/tmp/area.fits")
        model.renderedImage = tab().renderedImage
        let set = state.makeSetFITSViewTool()
        _ = await set.invoke(arguments: Data(#"{"selectArea": true}"#.utf8), context: ctx())
        XCTAssertTrue(state.fitsMarkEditor.selectingArea)
        let get = try XCTUnwrap(state.makeAgentTools().first { $0.name == "get_fits_view" })
        guard case .data(let data) = await get.invoke(arguments: Data("{}".utf8), context: ctx()) else {
            return XCTFail("no view")
        }
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["selectingArea"] as? Bool, true, "kept, marked for deletion")
        XCTAssertEqual(json["canvasTool"] as? String, "selectArea")
        _ = await set.invoke(arguments: Data(#"{"selectArea": false}"#.utf8), context: ctx())
        XCTAssertFalse(state.fitsMarkEditor.selectingArea)
    }
}

/// The FITS viewer's panel is 220 to 320 points wide; a row wider than that
/// pushes the whole panel off both edges — the five-segment Stretch picker
/// did (291 points), seen 2026-10-13.
@MainActor
final class FITSPanelWidthTests: XCTestCase {
    func testTheRenderControlsFitTheNarrowestPanel() {
        let model = FITSViewerModel()
        FITSTestFixtures.loadRamp(into: model)
        model.renderedImage = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.makeImage()
        let host = NSHostingController(rootView: FITSRenderControlsView(model: model, marks: nil))
        for width in [220.0, 260, 320] {
            let size = host.sizeThatFits(in: CGSize(width: width, height: 2000))
            // A third of a point is text rounding, not a row that cannot shrink.
            XCTAssertLessThanOrEqual(size.width, width + 1, "the controls are wider than a \(Int(width))-point panel")
        }
    }
}

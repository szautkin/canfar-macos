// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import ScreenCaptureKit
import SwiftUI
import XCTest
@testable import Verbinal

/// `capture_view` shows what is on screen, text on materials included (plan
/// 19 C1, QA N16: the Portal header and the Cube side panel came out as
/// grey bars).
@MainActor
final class WindowCaptureTests: XCTestCase {

    private var opened: [NSWindow] = []

    override func tearDown() async throws {
        opened.forEach(ShownWindow.close)
        opened = []
    }

    /// A window of words on a box and on a material.
    private func window() -> NSWindow {
        window(VStack {
            GroupBox { Text("Batch Jobs 0 running · 0 pending") }
            Text("Plain text").padding().background(.regularMaterial)
        }.padding(), size: CGSize(width: 420, height: 160))
    }

    /// A window of `size` holding `view`, closed with the test.
    private func window(_ view: some View, size: CGSize) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: CGPoint(x: 120, y: 120), size: size),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.sizingOptions = [.minSize]
        window.contentView = host
        opened.append(window)
        return window
    }

    /// Skips where this Mac gives no window pictures at all. Asked of the window server itself, so a
    /// capture that fails for Verbinal's own reason fails.
    private func requireWindowPictures() async throws {
        try await AXReadable.require()
        let listed = await WindowCapture.answered(within: .seconds(10)) {
            (try? await SCShareableContent.currentProcess) != nil
        }
        try XCTSkipUnless(listed == true, "no window server picture here (headless)")
    }

    /// What `take` gives, asked until `done` says it is as awaited or 10 s are up: the assertions then
    /// say what is wrong.
    private func awaited<T>(_ take: () async -> T?, until done: (T) -> Bool = { _ in true }) async throws -> T? {
        let end = ContinuousClock.now + .seconds(10)
        while true {
            let taken = await take()
            if let taken, done(taken) { return taken }
            guard ContinuousClock.now < end else { return taken }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    func testAWindowOnScreenIsTakenAsComposited() async throws {
        try await requireWindowPictures()
        let window = window()
        window.orderFrontRegardless()
        let taken = try await awaited { await WindowCapture.composited(window, maxSide: 400) }
        let image = try XCTUnwrap(taken, "a picture of a window on screen")
        XCTAssertLessThanOrEqual(max(image.width, image.height), 400)
        let hidden = self.window()
        let unseen = await WindowCapture.composited(hidden, maxSide: 400)
        XCTAssertNil(unseen, "not on screen: the layers are drawn instead")
        XCTAssertTrue(WindowCapture.shown(window) === window)
    }

    /// With the screen locked the window server never answered: the suite
    /// waited 5½ hours on the test above (2026-11-14), and `capture_view`
    /// would have. It is waited for a while, then left: the layers are drawn.
    func testAWindowServerThatNeverAnswersIsNotWaitedFor() async throws {
        let window = window()
        window.orderFrontRegardless()
        let (patience, server) = (WindowCapture.patience, WindowCapture.windowServer)
        defer { WindowCapture.patience = patience; WindowCapture.windowServer = server }
        WindowCapture.patience = .milliseconds(200)
        // Deaf to being given up on, as the window server was; let go with the test.
        let deaf = Task.detached { _ = try? await Task.sleep(for: .seconds(30)) }
        defer { deaf.cancel() }
        WindowCapture.windowServer = { _ in
            await deaf.value
            return []
        }
        let start = ContinuousClock.now
        let image = await WindowCapture.composited(window, maxSide: 400)
        XCTAssertNil(image, "none: the layers are drawn instead")
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(15), "not waited for")
    }

    /// A capture given up on answers at once, though its time is not up.
    func testAGivenUpCaptureIsNotWaitedFor() async {
        let start = ContinuousClock.now
        let deaf = Task.detached { _ = try? await Task.sleep(for: .seconds(30)) }
        defer { deaf.cancel() }
        let asked = Task { @MainActor in
            await WindowCapture.answered(within: .seconds(30)) {
                await deaf.value
                return 1
            }
        }
        await Task.yield()
        asked.cancel()
        let answer = await asked.value
        XCTAssertNil(answer)
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(15))
    }

    /// Plan 30 C: the hints over a window are in its picture, as the person sees them.
    func testTheHintsOverAWindowAreInItsPicture() async throws {
        try await requireWindowPictures()
        let window = window()
        window.orderFrontRegardless()
        let hints = NSPanel(contentRect: window.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        hints.identifier = NSUserInterfaceItemIdentifier(PointableID.Window.hints.identifier)
        hints.isOpaque = false
        hints.backgroundColor = .clear
        hints.isReleasedWhenClosed = false
        hints.contentView = NSHostingView(rootView: Color.red.frame(width: 120, height: 80)
            .frame(maxWidth: .infinity, maxHeight: .infinity))
        let drawn = try await awaited({ await WindowCapture.composited(window, maxSide: 400) },
                                      until: { !self.isClear(atCentreOf: $0) })
        let plain = try XCTUnwrap(drawn, "a picture of the window")
        XCTAssertFalse(isClear(atCentreOf: plain), "the window is in its picture")
        window.addChildWindow(hints, ordered: .above)
        hints.orderFront(nil)
        defer { hints.close() }
        try await eventually("the hints to be over the window") { WindowCapture.hintPanels(over: window) == [hints] }
        let picture = try await awaited({ await WindowCapture.composited(window, maxSide: 400) },
                                        until: { self.isRed(atCentreOf: $0) })
        let hinted = try XCTUnwrap(picture)
        XCTAssertFalse(isRed(atCentreOf: plain), "the window alone")
        XCTAssertTrue(isRed(atCentreOf: hinted), "the hint drawn over it")
    }

    private func isRed(atCentreOf image: CGImage) -> Bool {
        let pixel = centre(of: image)
        return pixel[0] > 200 && pixel[1] < 80 && pixel[2] < 80
    }

    private func isClear(atCentreOf image: CGImage) -> Bool { centre(of: image) == [0, 0, 0, 0] }

    /// A confirmation over a window is taken as the person sees it, its
    /// words on it — live, 2026-11-14, Delete the Project? came out white:
    /// the sheet alone was taken, which the window server draws into its window.
    func testAConfirmationIsTakenWithItsWords() async throws {
        try await requireWindowPictures()
        // One flat colour, so what has words in it is the confirmation.
        let window = window(Color.orange, size: CGSize(width: 520, height: 320))
        window.orderFrontRegardless()
        let drawn = try await awaited({ await WindowCapture.composited(window, maxSide: 400) },
                                      until: { !self.isClear(atCentreOf: $0) })
        XCTAssertNotNil(drawn, "a picture of the window")
        let alert = NSAlert()
        alert.messageText = "Delete the Project “Gone soon”?"
        alert.informativeText = "It goes from this Mac, with its runs. The files it refers to stay where they are."
        alert.addButton(withTitle: "Delete Project")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { _ in }
        defer { window.endSheet(alert.window) }
        try await eventually("the confirmation to be over the window") { WindowCapture.shown(window) === alert.window }

        // The words come as the sheet does: asked until they are on the picture.
        let taken = try await awaited({ await WindowCapture.seen(window, maxSide: 1200) },
                                      until: { self.words(of: alert, over: window, in: $0).map { self.spread(of: $0) > 0.5 } ?? false })
        let seen = try XCTUnwrap(taken)
        XCTAssertTrue(seen.byScreen)
        XCTAssertTrue(seen.window === window, "the window, with its confirmation over it")
        let crop = try XCTUnwrap(words(of: alert, over: window, in: seen))
        XCTAssertGreaterThan(spread(of: crop), 0.5, "its words are on it, not one flat colour")
    }

    /// The part of `seen` where the confirmation lies over the window's content.
    private func words(of alert: NSAlert, over window: NSWindow, in seen: WindowCapture.Seen) -> CGImage? {
        // The picture's pixels, top down.
        let lies = alert.window.frame.intersection(window.contentRect(forFrameRect: window.frame))
        let perPoint = CGFloat(seen.image.width) / window.frame.width
        return seen.image.cropping(to: CGRect(x: (lies.minX - window.frame.minX) * perPoint,
                                              y: (window.frame.maxY - lies.maxY) * perPoint,
                                              width: lies.width * perPoint, height: lies.height * perPoint))
    }

    /// A sheet SwiftUI presents is drawn into its window by the window
    /// server, and the picture of the sheet alone is a small copy of the
    /// whole window: laid over the sheet, it put a window inside the window
    /// (live, 2026-11-14, Export Spectrum). The sheet is as the person sees it.
    func testASheetIsTakenAsItIsNotAsACopyOfItsWindow() async throws {
        try await requireWindowPictures()
        expectOlderMacOSControls("a sheet's picture is not the sheet")
        let window = window(Color.orange.sheet(isPresented: .constant(true)) { Color.green.frame(width: 300, height: 200) },
                            size: CGSize(width: 600, height: 400))
        window.orderFrontRegardless()
        defer { window.attachedSheet.map { window.endSheet($0) } }
        try await eventually("the sheet to be shown") { window.attachedSheet != nil }
        let sheet = try XCTUnwrap(window.attachedSheet)
        // A point well inside the sheet, near its top-left: green, the sheet's own — not the window's orange.
        func point(in seen: WindowCapture.Seen) -> CGPoint {
            let perPoint = CGFloat(seen.image.width) / window.frame.width
            return CGPoint(x: (sheet.frame.minX + sheet.frame.width * 0.2 - window.frame.minX) * perPoint,
                           y: (window.frame.maxY - (sheet.frame.maxY - sheet.frame.height * 0.3)) * perPoint)
        }
        func isGreen(_ pixel: [UInt8]?) -> Bool { pixel.map { $0[1] > 150 && $0[0] < 120 } ?? false }
        let taken = try await awaited({ await WindowCapture.seen(window, maxSide: 1200) },
                                      until: { $0.byScreen && isGreen(self.colour(of: $0.image, at: point(in: $0))) })
        let seen = try XCTUnwrap(taken)
        XCTAssertTrue(seen.byScreen)
        let pixel = colour(of: seen.image, at: point(in: seen))
        XCTAssertTrue(isGreen(pixel), "the sheet's green, not a copy of the window: \(String(describing: pixel))")
    }

    /// The pixel at `point` (top-down), RGBA.
    private func colour(of image: CGImage, at point: CGPoint) -> [UInt8]? {
        guard let one = image.cropping(to: CGRect(x: Int(point.x), y: Int(point.y), width: 1, height: 1)) else { return nil }
        return centre(of: one)
    }

    /// The range of brightness in `image`, 0 for one flat colour, 1 for black and white.
    private func spread(of image: CGImage) -> Double {
        let (width, height) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var (low, high) = (255.0, 0.0)
        for start in stride(from: 0, to: pixels.count, by: 4) where pixels[start + 3] > 200 {
            let luma = 0.2126 * Double(pixels[start]) + 0.7152 * Double(pixels[start + 1]) + 0.0722 * Double(pixels[start + 2])
            (low, high) = (min(low, luma), max(high, luma))
        }
        return max(0, high - low) / 255
    }

    /// The centre pixel, RGBA.
    private func centre(of image: CGImage) -> [UInt8] {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let one = image.cropping(to: CGRect(x: image.width / 2, y: image.height / 2, width: 1, height: 1))
        else { return pixel }
        context.draw(one, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel
    }
}

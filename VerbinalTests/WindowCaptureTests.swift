// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// `capture_view` shows what is on screen, text on materials included (plan
/// 19 C1, QA N16: the Portal header and the Cube side panel came out as
/// grey bars).
@MainActor
final class WindowCaptureTests: XCTestCase {

    private func window() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 120, y: 120, width: 420, height: 160), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: VStack {
            GroupBox { Text("Batch Jobs 0 running · 0 pending") }
            Text("Plain text").padding().background(.regularMaterial)
        }.padding().frame(width: 420, height: 160))
        return window
    }

    func testAWindowOnScreenIsTakenAsComposited() async throws {
        let window = window()
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(300))
        guard let image = await WindowCapture.composited(window, maxSide: 400) else {
            throw XCTSkip("no window server picture here (headless)")
        }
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
        defer { window.orderOut(nil) }
        let (patience, server) = (WindowCapture.patience, WindowCapture.windowServer)
        defer { WindowCapture.patience = patience; WindowCapture.windowServer = server }
        WindowCapture.patience = .milliseconds(200)
        // Deaf to being given up on, as the window server was.
        WindowCapture.windowServer = { _ in
            await Task.detached { try? await Task.sleep(for: .seconds(30)) }.value
            return []
        }
        let start = ContinuousClock.now
        let image = await WindowCapture.composited(window, maxSide: 400)
        XCTAssertNil(image, "none: the layers are drawn instead")
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(5), "not waited for")
    }

    /// A capture given up on answers at once, though its time is not up.
    func testAGivenUpCaptureIsNotWaitedFor() async {
        let start = ContinuousClock.now
        let asked = Task { @MainActor in
            await WindowCapture.answered(within: .seconds(30)) {
                await Task.detached { try? await Task.sleep(for: .seconds(30)) }.value
                return 1
            }
        }
        await Task.yield()
        asked.cancel()
        let answer = await asked.value
        XCTAssertNil(answer)
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(5))
    }

    /// Plan 30 C: the hints over a window are in its picture, as the person sees them.
    func testTheHintsOverAWindowAreInItsPicture() async throws {
        let window = window()
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        let hints = NSPanel(contentRect: window.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        hints.identifier = NSUserInterfaceItemIdentifier(PointableID.Window.hints.identifier)
        hints.isOpaque = false
        hints.backgroundColor = .clear
        hints.isReleasedWhenClosed = false
        hints.contentView = NSHostingView(rootView: Color.red.frame(width: 120, height: 80)
            .frame(maxWidth: .infinity, maxHeight: .infinity))
        try await Task.sleep(for: .milliseconds(300))
        guard let plain = await WindowCapture.composited(window, maxSide: 400) else {
            throw XCTSkip("no window server picture here (headless)")
        }
        guard !isClear(atCentreOf: plain) else {
            throw XCTSkip("the window server's pictures are blank (is the screen locked?)")
        }
        window.addChildWindow(hints, ordered: .above)
        hints.orderFront(nil)
        defer { hints.close() }
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(WindowCapture.hintPanels(over: window), [hints])
        let picture = await WindowCapture.composited(window, maxSide: 400)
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
        // One flat colour, so what has words in it is the confirmation.
        let window = NSWindow(contentRect: NSRect(x: 120, y: 120, width: 520, height: 320), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Color.orange.frame(width: 520, height: 320))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(300))
        guard let plain = await WindowCapture.composited(window, maxSide: 400), !isClear(atCentreOf: plain) else {
            throw XCTSkip("no window server picture here (headless, or the screen locked)")
        }
        let alert = NSAlert()
        alert.messageText = "Delete the Project “Gone soon”?"
        alert.informativeText = "It goes from this Mac, with its runs. The files it refers to stay where they are."
        alert.addButton(withTitle: "Delete Project")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { _ in }
        defer { window.endSheet(alert.window) }
        try await Task.sleep(for: .milliseconds(1200))
        XCTAssertTrue(WindowCapture.shown(window) === alert.window)

        let taken = await WindowCapture.seen(window, maxSide: 1200)
        let seen = try XCTUnwrap(taken)
        XCTAssertTrue(seen.byScreen)
        XCTAssertTrue(seen.window === window, "the window, with its confirmation over it")
        // Where the confirmation lies over the window's content, in the picture's pixels, top down.
        let lies = alert.window.frame.intersection(window.contentRect(forFrameRect: window.frame))
        let perPoint = CGFloat(seen.image.width) / window.frame.width
        let crop = try XCTUnwrap(seen.image.cropping(to: CGRect(x: (lies.minX - window.frame.minX) * perPoint,
                                                                y: (window.frame.maxY - lies.maxY) * perPoint,
                                                                width: lies.width * perPoint, height: lies.height * perPoint)))
        XCTAssertGreaterThan(spread(of: crop), 0.5, "its words are on it, not one flat colour")
    }

    /// A sheet SwiftUI presents is drawn into its window by the window
    /// server, and the picture of the sheet alone is a small copy of the
    /// whole window: laid over the sheet, it put a window inside the window
    /// (live, 2026-11-14, Export Spectrum). The sheet is as the person sees it.
    func testASheetIsTakenAsItIsNotAsACopyOfItsWindow() async throws {
        expectOlderMacOSControls("a sheet's picture is not the sheet")
        let window = NSWindow(contentRect: NSRect(x: 120, y: 120, width: 600, height: 400), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Color.orange.frame(width: 600, height: 400)
            .sheet(isPresented: .constant(true)) { Color.green.frame(width: 300, height: 200) })
        window.orderFrontRegardless()
        defer { window.attachedSheet.map { window.endSheet($0) }; window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(1500))
        let sheet = try XCTUnwrap(window.attachedSheet, "the sheet is shown")
        guard let seen = await WindowCapture.seen(window, maxSide: 1200), seen.byScreen else {
            throw XCTSkip("no window server picture here (headless, or the screen locked)")
        }
        // A point well inside the sheet, near its top-left: green, the sheet's own — not the window's orange.
        let perPoint = CGFloat(seen.image.width) / window.frame.width
        let point = CGPoint(x: (sheet.frame.minX + sheet.frame.width * 0.2 - window.frame.minX) * perPoint,
                            y: (window.frame.maxY - (sheet.frame.maxY - sheet.frame.height * 0.3)) * perPoint)
        let pixel = colour(of: seen.image, at: point)
        XCTAssertTrue(pixel[1] > 150 && pixel[0] < 120, "the sheet's green, not a copy of the window: \(pixel)")
    }

    /// The pixel at `point` (top-down), RGBA.
    private func colour(of image: CGImage, at point: CGPoint) -> [UInt8] {
        guard let one = image.cropping(to: CGRect(x: Int(point.x), y: Int(point.y), width: 1, height: 1)) else { return [] }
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

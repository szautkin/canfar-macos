// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import CoreGraphics
@testable import Verbinal

/// Ticket 003: the FITS blink fade lifecycle — `tickBlink()` must be a no-op
/// when not blinking/paused, step + bounce correctly, and `stopBlink()` /
/// `closeTab()` must deterministically clear all blink state so a torn-down
/// session can't keep animating.
@MainActor
final class FITSBlinkLifecycleTests: XCTestCase {

    private func onePixelImage() -> CGImage? {
        let cs = CGColorSpaceCreateDeviceGray()
        let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                            bytesPerRow: 1, space: cs,
                            bitmapInfo: CGImageAlphaInfo.none.rawValue)
        return ctx?.makeImage()
    }

    func testTickIsNoOpWhenNotBlinking() {
        let host = FITSTabHostModel()
        host.blink = .off
        host.blinkOpacity = 0.3
        host.tickBlink()
        XCTAssertEqual(host.blinkOpacity, 0.3, "tick must not mutate opacity when not blinking")
    }

    func testTickIsNoOpWhenPaused() {
        let host = FITSTabHostModel()
        host.blink = .paused
        host.blinkOpacity = 0.3
        host.tickBlink()
        XCTAssertEqual(host.blinkOpacity, 0.3, "tick must not mutate opacity while paused")
    }

    func testTickStepSize() {
        let host = FITSTabHostModel()
        host.blinkInterval = 1.0           // step = 0.05 / max(1.0, 0.1) = 0.05
        host.blink = .running
        host.blinkOpacity = 0
        // blinkFadeDirection defaults to +1 at construction, so the first
        // tick adds one step.
        host.tickBlink()
        XCTAssertEqual(host.blinkOpacity, 0.05, accuracy: 1e-9)
    }

    func testTickBouncesWithinBounds() {
        let host = FITSTabHostModel()
        host.blinkInterval = 1.0           // 20 ticks per transition
        host.blink = .running
        host.blinkOpacity = 0

        var hitTop = false
        var cameBackDown = false
        var previous = host.blinkOpacity
        for _ in 0..<60 {                  // 3 transitions worth
            host.tickBlink()
            XCTAssertGreaterThanOrEqual(host.blinkOpacity, 0.0)
            XCTAssertLessThanOrEqual(host.blinkOpacity, 1.0)
            if host.blinkOpacity >= 1.0 { hitTop = true }
            if hitTop && host.blinkOpacity < previous { cameBackDown = true }
            previous = host.blinkOpacity
        }
        XCTAssertTrue(hitTop, "opacity should reach the top of the range")
        XCTAssertTrue(cameBackDown, "opacity should reverse and fade back down")
    }

    /// Two tabs with a sky position, the second a narrower field.
    private func alignedPair() -> (FITSTabHostModel, FITSViewerModel) {
        let host = FITSTabHostModel()
        var tabs: [FITSViewerModel] = []
        for scale in [0.001, 0.0005] {
            let tab = host.addTab()
            FITSTestFixtures.loadRamp(into: tab, wcsCards: [
                ("CTYPE1", "RA---TAN"), ("CTYPE2", "DEC--TAN"), ("CRVAL1", "180"), ("CRVAL2", "45"),
                ("CRPIX1", "50"), ("CRPIX2", "50"), ("CDELT1", "\(-scale)"), ("CDELT2", "\(scale)"),
            ])
            tabs.append(tab)
        }
        return (host, tabs[0])
    }

    /// A session aligns the second image and reframes the first; stopping it
    /// puts the person's framing back and nothing ticks on.
    func testStopBlinkEndsAStartedSessionAndRestoresTheView() {
        let (host, tabA) = alignedPair()
        tabA.viewport.zoom = 1.25
        host.startBlink(tabA: 0, tabB: 1)
        XCTAssertTrue(host.isBlinking)
        XCTAssertNotNil(host.blinkTransform)
        XCTAssertNotEqual(tabA.viewport.zoom, 1.25, "framed on the shared field")

        host.stopBlink()

        XCTAssertFalse(host.isBlinking)
        XCTAssertNil(host.blinkTransform)
        XCTAssertEqual(tabA.viewport.zoom, 1.25)
    }

    func testStopBlinkResetsAllState() {
        let host = FITSTabHostModel()
        host.blink = .paused
        host.blinkOpacity = 0.7
        host.blinkOverlayImage = onePixelImage()

        host.stopBlink()

        XCTAssertFalse(host.isBlinking)
        XCTAssertFalse(host.isBlinkPaused)
        XCTAssertEqual(host.blinkOpacity, 0)
        XCTAssertNil(host.blinkOverlayImage)
        XCTAssertNil(host.blinkTransform)

        // A subsequent tick must not revive opacity.
        host.tickBlink()
        XCTAssertEqual(host.blinkOpacity, 0, "tick after stop must be a no-op")
    }

    func testCloseTabStopsBlinkWhenParticipant() {
        let host = FITSTabHostModel()
        _ = host.addTab()
        _ = host.addTab()
        host.blink = .running
        host.blinkTabA = 0
        host.blinkTabB = 1

        host.closeTab(at: 0)   // closing a blink participant

        XCTAssertFalse(host.isBlinking, "closing a blink tab must stop the blink session")
        XCTAssertEqual(host.tabCount, 1)
    }

    func testCloseTabLeavesBlinkAloneForNonParticipant() {
        let host = FITSTabHostModel()
        _ = host.addTab() // 0
        _ = host.addTab() // 1
        _ = host.addTab() // 2
        host.blink = .running
        host.blinkTabA = 0
        host.blinkTabB = 1

        host.closeTab(at: 2)   // not part of the blink pair

        XCTAssertTrue(host.isBlinking, "closing an unrelated tab must not stop the blink")
        host.stopBlink()       // cleanup
    }

    /// Plan 38 P1d: off, running, paused — paused never outlives its session.
    func testBlinkIsOneStateAndPauseNeedsASession() {
        let host = FITSTabHostModel()
        host.toggleBlinkPause()
        XCTAssertEqual(host.blink, .off, "nothing to pause")
        host.showBlinkA()
        XCTAssertEqual(host.blink, .off, "showing A outside a session pauses nothing")
        host.blink = .running
        host.toggleBlinkPause()
        XCTAssertEqual(host.blink, .paused)
        host.stopBlink()
        XCTAssertEqual(host.blink, .off)
        XCTAssertFalse(host.isBlinkPaused, "no pause left over")
    }
}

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
        host.blink.state = .off
        host.blink.opacity = 0.3
        host.blink.tick()
        XCTAssertEqual(host.blink.opacity, 0.3, "tick must not mutate opacity when not blinking")
    }

    func testTickIsNoOpWhenPaused() {
        let host = FITSTabHostModel()
        host.blink.state = .paused
        host.blink.opacity = 0.3
        host.blink.tick()
        XCTAssertEqual(host.blink.opacity, 0.3, "tick must not mutate opacity while paused")
    }

    func testTickStepSize() {
        let host = FITSTabHostModel()
        host.blink.interval = 1.0           // step = 0.05 / max(1.0, 0.1) = 0.05
        host.blink.state = .running
        host.blink.opacity = 0
        // blinkFadeDirection defaults to +1 at construction, so the first
        // tick adds one step.
        host.blink.tick()
        XCTAssertEqual(host.blink.opacity, 0.05, accuracy: 1e-9)
    }

    func testTickBouncesWithinBounds() {
        let host = FITSTabHostModel()
        host.blink.interval = 1.0           // 20 ticks per transition
        host.blink.state = .running
        host.blink.opacity = 0

        var hitTop = false
        var cameBackDown = false
        var previous = host.blink.opacity
        for _ in 0..<60 {                  // 3 transitions worth
            host.blink.tick()
            XCTAssertGreaterThanOrEqual(host.blink.opacity, 0.0)
            XCTAssertLessThanOrEqual(host.blink.opacity, 1.0)
            if host.blink.opacity >= 1.0 { hitTop = true }
            if hitTop && host.blink.opacity < previous { cameBackDown = true }
            previous = host.blink.opacity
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
        XCTAssertTrue(host.blink.isOn)
        XCTAssertNotNil(host.blink.transform)
        XCTAssertNotEqual(tabA.viewport.zoom, 1.25, "framed on the shared field")

        host.blink.stop()

        XCTAssertFalse(host.blink.isOn)
        XCTAssertNil(host.blink.transform)
        XCTAssertEqual(tabA.viewport.zoom, 1.25)
    }

    func testStopBlinkResetsAllState() {
        let host = FITSTabHostModel()
        host.blink.state = .paused
        host.blink.opacity = 0.7
        host.blink.overlay = onePixelImage()

        host.blink.stop()

        XCTAssertFalse(host.blink.isOn)
        XCTAssertFalse(host.blink.isPaused)
        XCTAssertEqual(host.blink.opacity, 0)
        XCTAssertNil(host.blink.overlay)
        XCTAssertNil(host.blink.transform)

        // A subsequent tick must not revive opacity.
        host.blink.tick()
        XCTAssertEqual(host.blink.opacity, 0, "tick after stop must be a no-op")
    }

    func testCloseTabStopsBlinkWhenParticipant() {
        let host = FITSTabHostModel()
        _ = host.addTab()
        _ = host.addTab()
        host.blink.state = .running
        host.blink.pair = (host.tabs[0], host.tabs[1])

        host.closeTab(at: 0)   // closing a blink participant

        XCTAssertFalse(host.blink.isOn, "closing a blink tab must stop the blink session")
        XCTAssertEqual(host.tabCount, 1)
    }

    func testCloseTabLeavesBlinkAloneForNonParticipant() {
        let host = FITSTabHostModel()
        _ = host.addTab() // 0
        _ = host.addTab() // 1
        _ = host.addTab() // 2
        host.blink.state = .running
        host.blink.pair = (host.tabs[0], host.tabs[1])

        host.closeTab(at: 2)   // not part of the blink pair

        XCTAssertTrue(host.blink.isOn, "closing an unrelated tab must not stop the blink")
        host.blink.stop()       // cleanup
    }

    /// Plan 38 P1d: off, running, paused — paused never outlives its session.
    func testBlinkIsOneStateAndPauseNeedsASession() {
        let host = FITSTabHostModel()
        host.blink.togglePause()
        XCTAssertEqual(host.blink.state, .off, "nothing to pause")
        host.blink.showA()
        XCTAssertEqual(host.blink.state, .off, "showing A outside a session pauses nothing")
        host.blink.state = .running
        host.blink.togglePause()
        XCTAssertEqual(host.blink.state, .paused)
        host.blink.stop()
        XCTAssertEqual(host.blink.state, .off)
        XCTAssertFalse(host.blink.isPaused, "no pause left over")
    }
}

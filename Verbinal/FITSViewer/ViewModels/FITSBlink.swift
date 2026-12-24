// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CoreGraphics
import Foundation
import Observation
import os.log
import VerbinalKit

/// Blink comparison of two images (matching Windows FitsTabHost): image B,
/// drawn as a picture over image A, fades in and out. Image A stays in
/// front throughout. It knows the two images, not the tabs they are in: the
/// tab host ends it when either closes (plan 99).
@Observable
@MainActor
final class FITSBlink {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "FITSBlink")

    /// Off, running, or paused (plan 38): one value, so "paused" never
    /// outlives the session it paused.
    enum State: String, Equatable, Sendable { case off, running, paused }
    var state: State = .off
    /// While a session is on, running or paused.
    var isOn: Bool { state != .off }
    /// The overlay frozen at its opacity.
    var isPaused: Bool { state == .paused }

    /// The reference image, and the one overlaid on it.
    var pair: (a: FITSViewerModel, b: FITSViewerModel)?
    /// Rendered picture of image B, overlaid on image A. Nil when off.
    var overlay: CGImage?
    /// Image B's WCS and size, taken with its picture.
    private var source: (wcs: FITSWCSTransform, width: Int, height: Int)?
    /// Opacity of the overlay: 0 = show image A fully, 1 = show image B fully.
    var opacity: Double = 0
    /// Blink period in seconds (0.5–5.0s, matching Windows 500–5000ms range).
    var interval: TimeInterval = 1.0
    /// Current fade direction: +1 fading toward B, -1 fading toward A.
    private var fadeDirection = 1
    private var ticking: Task<Void, Never>?
    /// Image A's view before the shared-field reframe: `stop()` puts the
    /// person's framing back.
    private var viewBefore: FITSViewport?

    /// Alignment transform for the overlay, from where image A's view is now,
    /// so it holds through a pan, a zoom or a turn. Nil when off, or when
    /// either image has no WCS.
    var transform: BlinkTransform? {
        guard isOn, let source, let pair else { return nil }
        return Self.transform(over: pair.a, source: source)
    }

    /// Two images: a table has no picture to overlay, or to overlay one on.
    static func canCompare(_ a: FITSViewerModel, _ b: FITSViewerModel) -> Bool {
        a !== b && a.table == nil && b.table == nil
    }

    /// Both images need a valid WCS for alignment; when either has none, the
    /// blink still runs, unaligned (overlay centered, no parity correction).
    func start(_ a: FITSViewerModel, against b: FITSViewerModel) {
        guard Self.canCompare(a, b) else { return }
        stop()
        pair = (a, b)
        overlay = b.renderedImage
        source = b.wcs.flatMap { wcs in
            b.selectedHDU.map { (wcs, $0.header.naxis1, $0.header.naxis2) }
        }

        // Frame both images on the shared (overlap) field before aligning, so
        // a wide-vs-narrow pair is compared at the same scale. Must run before
        // the transform is first read, which reads A's (now reframed) zoom.
        reframe(a, against: b)

        state = .running
        Self.logger.info("start: overlay=\(b.renderedImage != nil) aligned=\(self.transform != nil)")
        opacity = 0
        fadeDirection = 1

        // 50ms tick timer for smooth fade (matches Windows DispatcherTimer interval)
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled else { break }
                self.tick()
            }
        }
    }

    // No custom deinit: the task captures `[weak self]` and exits on the next
    // 50 ms tick when self is deallocated, so the actor-isolated task handle
    // does not need to be touched from a nonisolated deinit.

    func stop() {
        // Undo the shared-field reframe.
        if let viewBefore { pair?.a.viewport = viewBefore }
        viewBefore = nil
        ticking?.cancel()
        ticking = nil
        state = .off
        opacity = 0
        fadeDirection = 1
        overlay = nil
        source = nil
        pair = nil
    }

    func togglePause() {
        switch state {
        case .running: state = .paused
        case .paused: state = .running
        case .off: break
        }
    }

    /// Show image A: freeze opacity at 0 (overlay fully transparent).
    func showA() {
        if isOn { state = .paused }
        opacity = 0
        fadeDirection = 1
    }

    /// Show image B: freeze opacity at 1 (overlay fully opaque).
    func showB() {
        if isOn { state = .paused }
        opacity = 1
        fadeDirection = -1
    }

    /// Advance the blink fade by one 50ms tick.
    ///
    /// Matches Windows `OnBlinkTick`: increments/decrements opacity by a fixed
    /// fraction per tick, so each fade, A to B or back, takes `interval`
    /// seconds.
    ///
    /// The `isOn` guard is the authoritative stop barrier: `stop()` cancels
    /// the task *and* clears the state, and because both this method and
    /// `stop()` are `@MainActor`-isolated (no `await` between the task's
    /// cancellation check and this call) a tick can never mutate `opacity`
    /// against a stopped session. `internal` (not `private`) only so the
    /// lifecycle can be unit-tested.
    func tick() {
        guard isOn, !isPaused else { return }

        // One 50 ms tick of a fade that takes `interval` seconds, as Windows
        // steps it (50 / IntervalMs).
        let step = 0.05 / max(interval, 0.1)
        opacity += Double(fadeDirection) * step

        if opacity >= 1.0 {
            opacity = 1.0
            fadeDirection = -1
        } else if opacity <= 0.0 {
            opacity = 0.0
            fadeDirection = 1
        }
    }

    // MARK: - Alignment

    /// Alignment transform for the overlay using both images' WCS.
    ///
    /// Uses image A's crosshair as reference sky position if available; falls
    /// back to its WCS center (CRVAL1/CRVAL2).
    private static func transform(
        over a: FITSViewerModel,
        source: (wcs: FITSWCSTransform, width: Int, height: Int)
    ) -> BlinkTransform? {
        guard let wcsA = a.wcs, let gridA = a.displayGrid, let imageSizeA = a.imageSize else {
            return nil
        }

        // Reference sky position: use crosshair if placed, else WCS center
        let reference: (ra: Double, dec: Double)
        let referencePoint: CGPoint
        if let crosshair = a.crosshairPixel, let sky = a.sky(atDisplay: crosshair) {
            reference = sky
            referencePoint = crosshair
        } else {
            reference = (wcsA.crval1, wcsA.crval2)
            guard let pixel = wcsA.worldToPixel(ra: reference.ra, dec: reference.dec) else { return nil }
            referencePoint = gridA.display(ofPixel: pixel.x, pixel.y)
        }

        // Where A's view has that position now, from the canvas centre.
        let canvas = a.lastCanvasSize
        let onScreen = a.imageToScreen(referencePoint, imgSize: imageSizeA, canvasSize: canvas)

        return BlinkAligner.computeAlignedTransform(
            wcsA: wcsA,
            wcsB: source.wcs,
            rotationA: a.viewport.rotation,
            flipXA: a.viewport.flipX,
            zoomA: a.viewport.zoom,
            referenceRA: reference.ra,
            referenceDec: reference.dec,
            imageWidthB: source.width,
            imageHeightB: source.height,
            anchor: CGPoint(x: onScreen.x - canvas.width / 2, y: onScreen.y - canvas.height / 2)
        )
    }

    /// Reframe image A onto the shared (overlap) field that both images cover,
    /// centred on the blink reference point — the macOS equivalent of Windows'
    /// `StartBlink` "frame the shared field" step. The wider frame is zoomed in
    /// to the smaller field so the narrower image fills the view instead of
    /// rendering as a tiny square; the reference-centred framing lets the
    /// overlay (positioned at the reference) co-register with image A.
    ///
    /// No-op unless both images have valid WCS — without it the unaligned
    /// overlay tracks image A's viewport directly, so a reframe would gain
    /// nothing.
    private func reframe(_ a: FITSViewerModel, against b: FITSViewerModel) {
        guard let wcsA = a.wcs, let wcsB = b.wcs,
              let hduA = a.selectedHDU, let hduB = b.selectedHDU else { return }
        let scaleA = wcsA.pixelScaleArcsec
        let scaleB = wcsB.pixelScaleArcsec
        guard scaleA > 0, scaleB > 0 else { return }

        let fieldA = Double(hduA.header.naxis1) * scaleA
        let fieldB = Double(hduB.header.naxis1) * scaleB
        let minField = min(fieldA, fieldB)
        guard minField > 0, fieldA.isFinite, fieldB.isFinite else { return }

        viewBefore = a.viewport

        // Magnify A's fit-to-window view so it shows just the shared field.
        let imgSizeA = CGSize(width: hduA.header.naxis1, height: hduA.header.naxis2)
        if let fitA = ViewportTransform.fitZoom(imageSize: imgSizeA, canvasSize: a.lastCanvasSize) {
            let reframed = fitA * FITSViewerConstants.fitMargin * (fieldA / minField)
            a.viewport.zoom = max(FITSViewerConstants.zoomMin, min(FITSViewerConstants.zoomMax, reframed))
        }

        // Centre A on the blink reference — crosshair if placed, else the WCS
        // centre — matching how `transform` derives the reference.
        if let crosshair = a.crosshairPixel {
            a.centerOnPixel(crosshair, canvasSize: a.lastCanvasSize)
        } else if let refPixel = wcsA.worldToPixel(ra: wcsA.crval1, dec: wcsA.crval2) {
            let point = FITSViewerModel.displayPoint(ofFITS: refPixel, naxis2: hduA.header.naxis2)
            a.centerOnPixel(point, canvasSize: a.lastCanvasSize)
        }
    }
}

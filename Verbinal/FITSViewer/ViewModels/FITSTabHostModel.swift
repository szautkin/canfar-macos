// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import CoreGraphics
import Observation
import os.log
import VerbinalKit

/// Manages multiple FITS viewer tabs with linked crosshair and blink comparison.
///
/// Uses a **pull-on-activation store pattern** (matching Windows):
/// - Active tab writes to shared store (RA/Dec, angular zoom) via callbacks
/// - On tab switch, the newly active tab reads from the store and applies locally
/// - Shared state is never pushed to hidden tabs
/// - Applying shared state skips callbacks to prevent feedback loops
///
/// Blink comparison uses an **overlay-fade pattern** (matching Windows FitsTabHost):
/// - Image B is rendered as a CGImage overlay on top of image A
/// - A 50ms timer smoothly animates `blinkOpacity` between 0 (show A) and 1 (show B)
/// - The active tab never switches — image A stays in the foreground
@Observable
@MainActor
final class FITSTabHostModel {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "FITSTabHost")

    var tabs: [FITSViewerModel] = []
    let linkedState = FITSLinkedState()
    /// The files opened lately, as the empty viewer lists them: the app's
    /// own, or a test's (plan 95 U4), as Cube's and Spec's models hold theirs.
    @ObservationIgnored var recentFiles = RecentFiles.fits

    /// Prevents feedback loops when applying shared state to a tab.
    private var isApplyingSharedState = false

    // MARK: - Blink State

    /// Blinking two tabs (plan 38): off, running, or paused — one value, so
    /// "paused" never outlives the session it paused.
    enum Blink: String, Equatable, Sendable { case off, running, paused }
    var blink: Blink = .off
    /// While a blink session is on, running or paused.
    var isBlinking: Bool { blink != .off }
    /// The overlay frozen at its opacity.
    var isBlinkPaused: Bool { blink == .paused }
    /// Index of the primary (reference) tab.
    var blinkTabA: Int = 0
    /// Index of the overlay (comparison) tab.
    var blinkTabB: Int = 1
    /// Rendered CGImage of image B, overlaid on image A. Nil when not blinking.
    var blinkOverlayImage: CGImage?
    /// Alignment transform for the overlay, from where image A's view is now,
    /// so it holds through a pan, a zoom or a turn. Nil when not blinking or
    /// WCS unavailable.
    var blinkTransform: BlinkTransform? {
        guard isBlinking, let source = blinkSource, tabs.indices.contains(blinkTabA) else { return nil }
        return computeBlinkTransform(tabAModel: tabs[blinkTabA], source: source)
    }
    /// Image B's WCS and size, taken with its picture.
    private var blinkSource: (wcs: FITSWCSTransform, width: Int, height: Int)?
    /// Opacity of the overlay: 0 = show image A fully, 1 = show image B fully.
    var blinkOpacity: Double = 0
    /// Blink period in seconds (0.5–5.0s, matching Windows 500–5000ms range).
    var blinkInterval: TimeInterval = 1.0
    /// Current fade direction: +1 fading toward B, -1 fading toward A.
    private var blinkFadeDirection: Int = 1
    private var blinkTask: Task<Void, Never>?

    /// Tab A's viewport captured before the shared-field reframe, so
    /// `stopBlink()` restores the user's framing. A weak tab reference (rather
    /// than an index) survives a tab reorder/close without applying the
    /// restore to the wrong tab.
    private weak var blinkRestoreTab: FITSViewerModel?
    private var blinkRestoreViewport: FITSViewport?

    /// Active tab index — applies shared state on change (pull-on-activation).
    var activeTabIndex: Int = 0 {
        didSet {
            guard activeTabIndex != oldValue, !isClosingTab else { return }
            applySharedStateToActiveTab()
        }
    }

    /// Closing a tab renumbers the active one without activating another.
    private var isClosingTab = false

    var activeTab: FITSViewerModel? {
        guard activeTabIndex >= 0, activeTabIndex < tabs.count else { return nil }
        return tabs[activeTabIndex]
    }

    func addTab() -> FITSViewerModel {
        let model = FITSViewerModel()
        // Active tab writes to store on crosshair/zoom change
        model.onCrosshairPlaced = { [weak self, weak model] ra, dec in
            guard let self, let model else { return }
            self.writeToStore(crosshairFrom: model, ra: ra, dec: dec)
        }
        model.onPixelCrosshairPlaced = { [weak self, weak model] pixel in
            guard let self, let model else { return }
            self.writePixelToStore(from: model, pixel: pixel)
        }
        model.onZoomChanged = { [weak self, weak model] in
            guard let self, let model else { return }
            self.writeToStore(zoomFrom: model)
        }
        tabs.append(model)
        activeTabIndex = tabs.count - 1
        return model
    }

    func closeTab(at index: Int) {
        guard index >= 0, index < tabs.count else { return }
        // Stop blink if the closing tab is involved in a blink session
        if isBlinking && (index == blinkTabA || index == blinkTabB) {
            stopBlink()
        }
        let shown = activeTab
        tabs.remove(at: index)
        // The blinking pair and the tab on screen keep their places.
        if index < blinkTabA { blinkTabA -= 1 }
        if index < blinkTabB { blinkTabB -= 1 }
        isClosingTab = true
        if index < activeTabIndex { activeTabIndex -= 1 }
        activeTabIndex = max(0, min(activeTabIndex, tabs.count - 1))
        isClosingTab = false
        if activeTab !== shown { applySharedStateToActiveTab() }
    }

    func closeActiveTab() {
        closeTab(at: activeTabIndex)
    }

    /// Opens `url` in a new tab. The UI keeps a failed tab so the error
    /// (and Retry) stay visible; agent callers use
    /// `openFileDiscardingFailure(url:)` so a bad file cannot remain the
    /// active document. Callers go through `openFile(url:)`, which reuses
    /// a tab already showing the file.
    @discardableResult
    func openNewTab(url: URL) async -> FITSViewerModel {
        let model = addTab()
        await model.open(url: url)
        return model
    }

    var tabCount: Int { tabs.count }
    var hasMultipleTabs: Bool { tabs.count > 1 }

    /// With a sync mode (linked crosshair or linked zoom) on, the open tabs
    /// whose WCS is missing, invalid or approximate — where the cross-tab
    /// crosshair or zoom sync may land off the true sky position. The
    /// warning next to the sync toggles names them, as it names fields apart
    /// (QA M18). Mirrors Windows `UpdateWcsSyncWarning`, which flags
    /// missing/invalid/approximate alike. Recomputes automatically
    /// (observable) on toggle, tab switch, and open.
    var tabsWithImpreciseWCS: [FITSViewerModel] {
        guard linkedState.linkCrosshair || linkedState.linkZoom, tabs.count > 1 else { return [] }
        return tabs.filter { tab in
            guard let wcs = tab.wcs else { return true }
            return !wcs.isValid || wcs.isApproximate
        }
    }

    var syncUsesImpreciseWCS: Bool { !tabsWithImpreciseWCS.isEmpty }

    /// Open tabs whose image shares no sky with the active tab's — with the
    /// crosshair linked, it has nowhere to land in them (QA M18: a JWST
    /// GOODS-S tab linked to CFHT COSMOS tabs, and nothing said so).
    var fieldsApartFromActive: [FITSViewerModel] {
        guard linkedState.linkCrosshair, tabs.count > 1, let active = activeTab,
              let here = active.selectedHDU?.skyCorners, here.count >= 3 else { return [] }
        return tabs.filter { tab in
            guard tab !== active, let there = tab.selectedHDU?.skyCorners, there.count >= 3 else { return false }
            return SkyGeometry.overlap(there, here) == .outside
        }
    }

    /// Links or unlinks the crosshair; linking turns every unrotated tab
    /// north up, so linked crosshairs land on views oriented alike. The one
    /// way the toggle and `set_tab_sync` do it.
    func setLinkCrosshair(_ on: Bool) {
        let wasOff = !linkedState.linkCrosshair
        linkedState.linkCrosshair = on
        guard on, wasOff else { return }
        for tab in tabs where tab.viewport.rotation == 0 { tab.applyNorthUp() }
    }

    // MARK: - Store: Write (active tab → store)

    // Linked-state contract (writes):
    //
    // These `writeToStore(...)` methods are **non-blocking broadcasts with no
    // ordering guarantees**. The active tab pushes its latest crosshair / zoom
    // into `linkedState`; the value is *not* pushed to other tabs and there is
    // no acknowledgement or serialization beyond what `@MainActor` already
    // provides. Both the writes here and `applySharedStateToActiveTab()` (the
    // reader) are `@MainActor`, so every individual call runs to completion
    // without interleaving — the only concurrency model is "last writer on the
    // main actor wins". The `isApplyingSharedState` guard suppresses writes
    // that would otherwise fire *while* a read is applying state to a tab
    // (preventing a feedback loop); it does **not** impose any cross-tab
    // write/read ordering. Do not assume a write here is observed by a specific
    // tab, in a specific order, or at any time other than that tab's next
    // activation. Reads happen exactly once, on tab activation (pull pattern).

    /// Write crosshair position to shared store. Only stores — does NOT touch other tabs.
    func writeToStore(crosshairFrom sourceTab: FITSViewerModel, ra: Double, dec: Double) {
        guard linkedState.linkCrosshair, !isApplyingSharedState else { return }
        linkedState.sharedCrosshair = WorldPosition(ra: ra, dec: dec)
        linkedState.sharedPixel = sourceTab.crosshairPixel
        Self.logger.info("writeToStore crosshair: RA=\(ra) Dec=\(dec)")
    }

    /// Write crosshair pixel position to shared store (for images without WCS).
    func writePixelToStore(from sourceTab: FITSViewerModel, pixel: CGPoint) {
        guard linkedState.linkCrosshair, !isApplyingSharedState else { return }
        linkedState.sharedPixel = pixel
        // The latest click has no sky: an older one must not win over it.
        linkedState.sharedCrosshair = nil
        Self.logger.info("writePixelToStore: pixel=(\(pixel.x), \(pixel.y))")
    }

    /// Write zoom/orientation to shared store. Only stores — does NOT touch other tabs.
    func writeToStore(zoomFrom sourceTab: FITSViewerModel) {
        guard linkedState.linkZoom, !isApplyingSharedState else { return }
        // A degenerate WCS has no angular scale to share.
        guard let wcs = sourceTab.wcs, wcs.isValid, wcs.pixelScaleArcsec > 0 else { return }
        linkedState.sharedAngularZoom = wcs.pixelScaleArcsec / sourceTab.viewport.zoom
        // Store the source's North-relative user rotation for orientation matching
        linkedState.sharedUserRotation = sourceTab.viewport.rotation - wcs.northUpRotation(flipX: sourceTab.viewport.flipX)
    }

    // MARK: - Store: Read (on tab activation → apply to active tab)

    /// Apply shared crosshair and zoom to the newly active tab.
    /// Called on tab switch (pull-on-activation pattern).
    ///
    /// Linked-state contract (reads): this is the *only* reader of the shared
    /// store and it runs exactly once per tab activation. It is `@MainActor`,
    /// like the `writeToStore(...)` broadcasters, so an apply never interleaves
    /// with a write — the main actor serializes the two. There is no need (and
    /// no mechanism) to wait for or order writes relative to this read: it
    /// simply consumes whatever happens to be in `linkedState` at activation
    /// time. See the "Linked-state contract (writes)" note above.
    func applySharedStateToActiveTab() {
        guard let tab = activeTab else { return }
        Self.logger.info("applySharedState: tabIdx=\(self.activeTabIndex) linkCrosshair=\(self.linkedState.linkCrosshair) hasCrosshair=\(self.linkedState.sharedCrosshair != nil) linkZoom=\(self.linkedState.linkZoom)")

        // Raise the feedback-loop guard for the duration of the apply: any
        // `writeToStore(...)` triggered re-entrantly by mutating this tab is
        // dropped (see the guard in each writer) so applying state can never
        // clobber the store we are reading from. The flag is set on entry and
        // cleared via `defer` so it is always balanced even on early `return`.
        isApplyingSharedState = true
        defer { isApplyingSharedState = false }

        // Apply shared crosshair: prefer WCS (RA/Dec), fall back to pixel position
        if linkedState.linkCrosshair {
            if let pos = linkedState.sharedCrosshair, tab.wcs != nil {
                applyCrosshair(to: tab, ra: pos.ra, dec: pos.dec)
            } else if let pixel = linkedState.sharedPixel {
                // Pixel-only fallback (no WCS on source or target)
                applyPixelCrosshair(to: tab, pixel: pixel)
            }
        }

        // Apply shared zoom + orientation
        if linkedState.linkZoom, let angularZoom = linkedState.sharedAngularZoom {
            applyZoom(to: tab, angularZoom: angularZoom)
        }
    }

    /// Apply a world coordinate crosshair to a tab without triggering callbacks.
    ///
    /// Uses `applyLinkedCrosshair` so the crosshair is rendered in linked style
    /// (dashed cyan) to distinguish it from user-placed crosshairs (solid green).
    /// If the pixel is outside the image bounds, sets `crosshairOutOfBounds` and
    /// stores the RA/Dec for display in the sidebar, but does NOT place the crosshair.
    private func applyCrosshair(to tab: FITSViewerModel, ra: Double, dec: Double) {
        guard let wcs = tab.wcs,
              let pixel = wcs.worldToPixel(ra: ra, dec: dec),
              let grid = tab.displayGrid else { return }

        let crosshairPoint = grid.display(ofPixel: pixel.x, pixel.y)
        guard grid.contains(display: crosshairPoint) else {
            Self.logger.info("Linked crosshair out of bounds: pixel=(\(pixel.x), \(pixel.y)) naxis=\(grid.width)×\(grid.height)")
            tab.clearCrosshair()
            tab.crosshairOutOfBounds = true
            tab.outOfBoundsRA = Sexagesimal.readoutHMS(degrees: ra)
            tab.outOfBoundsDec = Sexagesimal.readoutDMS(degrees: dec)
            return
        }

        tab.applyLinkedCrosshair(pixel: crosshairPoint, ra: ra, dec: dec)
        // Center viewport on crosshair so it's visible after tab switch
        tab.centerOnPixel(crosshairPoint, canvasSize: tab.lastCanvasSize)
    }

    /// Apply a pixel-position crosshair to a tab (fallback when WCS is unavailable).
    /// Checks bounds and applies as a linked crosshair.
    private func applyPixelCrosshair(to tab: FITSViewerModel, pixel: CGPoint) {
        guard let grid = tab.displayGrid else { return }

        guard grid.contains(display: pixel) else {
            Self.logger.info("Linked pixel crosshair out of bounds: (\(pixel.x), \(pixel.y)) vs \(grid.width)×\(grid.height)")
            tab.clearCrosshair()
            tab.crosshairOutOfBounds = true
            tab.outOfBoundsRA = String(format: "px %.0f", pixel.x)
            tab.outOfBoundsDec = String(format: "py %.0f", pixel.y)
            return
        }

        tab.applyLinkedCrosshair(pixel: pixel)
        // Center on crosshair so it's visible after tab switch
        tab.centerOnPixel(pixel, canvasSize: tab.lastCanvasSize)
    }

    /// Apply angular zoom and orientation to a tab without triggering callbacks.
    /// Clamps computed zoom to [0.05, 20] and sets a pending toast on the tab
    /// if the raw value was outside that range (indicating very different pixel scales).
    private func applyZoom(to tab: FITSViewerModel, angularZoom: Double) {
        guard let wcs = tab.wcs, wcs.isValid, wcs.pixelScaleArcsec > 0, angularZoom > 0 else { return }
        let rawZoom = wcs.pixelScaleArcsec / angularZoom
        let clampedZoom = max(FITSViewerConstants.zoomMin, min(FITSViewerConstants.zoomMax, rawZoom))
        if clampedZoom != rawZoom {
            Self.logger.info("Linked zoom clamped: raw=\(rawZoom) clamped=\(clampedZoom)")
            tab.pendingToast = String(localized: "Linked zoom clamped — images have very different pixel scales")
        }
        tab.viewport.zoom = clampedZoom
        if let userRotation = linkedState.sharedUserRotation {
            tab.viewport.rotation = wcs.northUpRotation(flipX: tab.viewport.flipX) + userRotation
        }
        // Center on crosshair after zoom change so it stays visible
        if let crosshair = tab.crosshairPixel {
            tab.centerOnPixel(crosshair, canvasSize: tab.lastCanvasSize)
        }
    }

    // MARK: - Blink Comparison

    /// Start blink comparison: image B overlaid on image A with smooth opacity fade.
    ///
    /// The active tab stays on tabA throughout — blink works via an overlay, not tab switching.
    /// Both images must have valid WCS for alignment; if WCS is missing on either, blink
    /// still runs but without alignment (overlay centered, no parity correction).
    func startBlink(tabA: Int, tabB: Int) {
        // A table has no picture to overlay, or to overlay one on.
        guard tabs.indices.contains(tabA), tabs.indices.contains(tabB), tabA != tabB,
              tabs[tabA].table == nil, tabs[tabB].table == nil else { return }
        stopBlink()

        blinkTabA = tabA
        blinkTabB = tabB

        // Stay on tabA — don't switch tabs
        activeTabIndex = tabA

        let tabAModel = tabs[tabA]
        let tabBModel = tabs[tabB]

        // Capture image B's current rendered output as the overlay
        blinkOverlayImage = tabBModel.renderedImage
        blinkSource = tabBModel.wcs.flatMap { wcs in
            tabBModel.selectedHDU.map { (wcs, $0.header.naxis1, $0.header.naxis2) }
        }

        // Frame both images on the shared (overlap) field before aligning, so
        // a wide-vs-narrow pair is compared at the same scale. Must run before
        // the transform is first read, which reads tab A's (now reframed) zoom.
        reframeForBlink(tabAModel: tabAModel, tabBModel: tabBModel)

        blink = .running
        Self.logger.info("startBlink: tabA=\(tabA) tabB=\(tabB) overlayImage=\(tabBModel.renderedImage != nil) aligned=\(self.blinkTransform != nil)")
        blinkOpacity = 0
        blinkFadeDirection = 1

        // 50ms tick timer for smooth fade (matches Windows DispatcherTimer interval)
        blinkTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, !Task.isCancelled else { break }
                self.tickBlink()
            }
        }
    }

    /// Compute alignment transform for the blink overlay using WCS from both tabs.
    ///
    /// Uses tab A's crosshair as reference sky position if available; falls back to
    /// tab A's WCS center (CRVAL1/CRVAL2). Returns nil when either tab lacks WCS.
    private func computeBlinkTransform(
        tabAModel: FITSViewerModel,
        source: (wcs: FITSWCSTransform, width: Int, height: Int)
    ) -> BlinkTransform? {
        guard let wcsA = tabAModel.wcs, let gridA = tabAModel.displayGrid, let imageSizeA = tabAModel.imageSize else {
            return nil
        }

        // Reference sky position: use crosshair if placed, else WCS center
        let reference: (ra: Double, dec: Double)
        let referencePoint: CGPoint
        if let crosshair = tabAModel.crosshairPixel, let sky = tabAModel.sky(atDisplay: crosshair) {
            reference = sky
            referencePoint = crosshair
        } else {
            reference = (wcsA.crval1, wcsA.crval2)
            guard let pixel = wcsA.worldToPixel(ra: reference.ra, dec: reference.dec) else { return nil }
            referencePoint = gridA.display(ofPixel: pixel.x, pixel.y)
        }

        // Where A's view has that position now, from the canvas centre.
        let canvas = tabAModel.lastCanvasSize
        let onScreen = tabAModel.imageToScreen(referencePoint, imgSize: imageSizeA, canvasSize: canvas)

        return BlinkAligner.computeAlignedTransform(
            wcsA: wcsA,
            wcsB: source.wcs,
            rotationA: tabAModel.viewport.rotation,
            flipXA: tabAModel.viewport.flipX,
            zoomA: tabAModel.viewport.zoom,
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
    /// The pre-blink viewport is captured for restoration in `stopBlink()`.
    /// No-op unless both tabs have valid WCS — without it the unaligned overlay
    /// path tracks image A's viewport directly, so a reframe would gain nothing.
    private func reframeForBlink(tabAModel: FITSViewerModel, tabBModel: FITSViewerModel) {
        guard let wcsA = tabAModel.wcs, let wcsB = tabBModel.wcs,
              let hduA = tabAModel.selectedHDU, let hduB = tabBModel.selectedHDU else { return }
        let scaleA = wcsA.pixelScaleArcsec
        let scaleB = wcsB.pixelScaleArcsec
        guard scaleA > 0, scaleB > 0 else { return }

        let fieldA = Double(hduA.header.naxis1) * scaleA
        let fieldB = Double(hduB.header.naxis1) * scaleB
        let minField = min(fieldA, fieldB)
        guard minField > 0, fieldA.isFinite, fieldB.isFinite else { return }

        // Capture the user's framing before we override it.
        blinkRestoreTab = tabAModel
        blinkRestoreViewport = tabAModel.viewport

        // Magnify A's fit-to-window view so it shows just the shared field.
        let imgSizeA = CGSize(width: hduA.header.naxis1, height: hduA.header.naxis2)
        if let fitA = ViewportTransform.fitZoom(imageSize: imgSizeA, canvasSize: tabAModel.lastCanvasSize) {
            let reframed = fitA * FITSViewerConstants.fitMargin * (fieldA / minField)
            tabAModel.viewport.zoom = max(FITSViewerConstants.zoomMin, min(FITSViewerConstants.zoomMax, reframed))
        }

        // Centre A on the blink reference — crosshair if placed, else the WCS
        // centre — matching how `computeBlinkTransform` derives the reference.
        if let crosshair = tabAModel.crosshairPixel {
            tabAModel.centerOnPixel(crosshair, canvasSize: tabAModel.lastCanvasSize)
        } else if let refPixel = wcsA.worldToPixel(ra: wcsA.crval1, dec: wcsA.crval2) {
            let point = FITSViewerModel.displayPoint(ofFITS: refPixel, naxis2: hduA.header.naxis2)
            tabAModel.centerOnPixel(point, canvasSize: tabAModel.lastCanvasSize)
        }
    }

    /// Advance the blink fade by one 50ms tick.
    ///
    /// Matches Windows `OnBlinkTick`: increments/decrements opacity by a fixed
    /// fraction per tick, so each fade, A to B or back, takes `blinkInterval`
    /// seconds.
    ///
    /// The `isBlinking` guard is the authoritative stop barrier: `stopBlink()`
    /// cancels the task *and* clears `isBlinking`, and because both this method
    /// and `stopBlink()` are `@MainActor`-isolated (no `await` between the
    /// task's cancellation check and this call) a tick can never mutate
    /// `blinkOpacity` against a stopped/torn-down session. `internal` (not
    /// `private`) only so the lifecycle can be unit-tested.
    func tickBlink() {
        guard isBlinking, !isBlinkPaused else { return }

        // One 50 ms tick of a fade that takes `blinkInterval` seconds, as Windows
        // steps it (50 / IntervalMs).
        let step = 0.05 / max(blinkInterval, 0.1)
        blinkOpacity += Double(blinkFadeDirection) * step

        if blinkOpacity >= 1.0 {
            blinkOpacity = 1.0
            blinkFadeDirection = -1
        } else if blinkOpacity <= 0.0 {
            blinkOpacity = 0.0
            blinkFadeDirection = 1
        }
    }

    // No custom deinit: the blink task captures `[weak self]` and exits on the
    // next 50 ms tick when self is deallocated, so the actor-isolated task handle
    // does not need to be touched from a nonisolated deinit.

    func stopBlink() {
        // Undo the shared-field reframe, restoring tab A's pre-blink framing.
        if let tab = blinkRestoreTab, let saved = blinkRestoreViewport {
            tab.viewport = saved
        }
        blinkRestoreTab = nil
        blinkRestoreViewport = nil

        blinkTask?.cancel()
        blinkTask = nil
        blink = .off
        blinkOpacity = 0
        blinkFadeDirection = 1
        blinkOverlayImage = nil
        blinkSource = nil
    }

    func toggleBlinkPause() {
        switch blink {
        case .running: blink = .paused
        case .paused: blink = .running
        case .off: break
        }
    }

    /// Show image A: freeze opacity at 0 (overlay fully transparent).
    func showBlinkA() {
        if isBlinking { blink = .paused }
        blinkOpacity = 0
        blinkFadeDirection = 1
    }

    /// Show image B: freeze opacity at 1 (overlay fully opaque).
    func showBlinkB() {
        if isBlinking { blink = .paused }
        blinkOpacity = 1
        blinkFadeDirection = -1
    }
}

extension FITSTabHostModel: ViewerTabHosting {}

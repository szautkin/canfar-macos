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

/// The FITS Viewer's tabs, and what links them: the crosshair and the zoom.
/// Comparing two by blinking is `FITSBlink`'s.
///
/// Uses a **pull-on-activation store pattern** (matching Windows):
/// - Active tab writes to shared store (RA/Dec, angular zoom) via callbacks
/// - On tab switch, the newly active tab reads from the store and applies locally
/// - Shared state is never pushed to hidden tabs
/// - Applying shared state skips callbacks to prevent feedback loops
@Observable
@MainActor
final class FITSTabHostModel {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "FITSTabHost")

    var documents = OpenDocuments<FITSViewerModel>() {
        didSet {
            // A blink ends with either of its images.
            if let pair = blink.pair, !documents.contains(pair.a.id) || !documents.contains(pair.b.id) { blink.stop() }
            // The tab that comes to the front pulls what is shared.
            if documents.front !== oldValue.front { applySharedStateToActiveTab() }
        }
    }
    let blink = FITSBlink()
    let linkedState = FITSLinkedState()
    /// The files opened lately, as the empty viewer lists them: the app's
    /// own, or a test's (plan 95 U4), as Cube's and Spec's models hold theirs.
    @ObservationIgnored var recentFiles = RecentFiles.fits

    /// Prevents feedback loops when applying shared state to a tab.
    private var isApplyingSharedState = false

    var activeTab: FITSViewerModel? { documents.front }

    /// A tab that writes its crosshair and zoom to the store as they change.
    func makeDocument() -> FITSViewerModel {
        let model = FITSViewerModel()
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
        return model
    }

    /// Blinks tab `tabB` over `tabA`, which comes to the front and stays
    /// there: a blink is an overlay, not a switch of tabs.
    func startBlink(tabA: Int, tabB: Int) {
        guard tabs.indices.contains(tabA), tabs.indices.contains(tabB) else { return }
        let (a, b) = (tabs[tabA], tabs[tabB])
        guard FITSBlink.canCompare(a, b) else { return }
        blink.stop()
        show(a)
        blink.start(a, against: b)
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
}

extension FITSTabHostModel: ViewerTabHosting {}

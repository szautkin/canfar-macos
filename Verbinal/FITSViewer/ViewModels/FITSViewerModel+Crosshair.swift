// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import CoreGraphics
import os.log
#if os(macOS)
import AppKit
#endif
import VerbinalKit

/// The crosshair: placing it, and what it says of the pixel under it.
extension FITSViewerModel {
    // MARK: - Crosshair

    /// Clear the crosshair and all associated coordinate/value state.
    func clearCrosshair() {
        crosshairPixel = nil
        crosshairRA = ""
        crosshairDec = ""
        crosshairValue = ""
        crosshairRADeg = nil
        crosshairDecDeg = nil
        isLinkedCrosshair = false
        crosshairOutOfBounds = false
        outOfBoundsRA = ""
        outOfBoundsDec = ""
    }

    /// Place crosshair at image pixel (0-based, display-space Y already flipped).
    func placeCrosshair(at point: CGPoint) {
        guard let hdu = selectedHDU else {
            Self.logger.warning("placeCrosshair: no selected HDU")
            return
        }
        guard point.x >= 0, point.y >= 0,
              point.x < Double(hdu.header.naxis1),
              point.y < Double(hdu.header.naxis2) else {
            Self.logger.warning("placeCrosshair: out of bounds (\(point.x), \(point.y)) for \(hdu.header.naxis1)×\(hdu.header.naxis2)")
            return
        }
        Self.logger.debug("placeCrosshair at (\(point.x), \(point.y))")
        crosshairPixel = point
        isLinkedCrosshair = false
        // Clear out-of-bounds state when user places a new crosshair
        crosshairOutOfBounds = false
        readCrosshair(at: point)

        if let ra = crosshairRADeg, let dec = crosshairDecDeg {
            Self.logger.info("Crosshair WCS: RA=\(self.crosshairRA) Dec=\(self.crosshairDec) val=\(self.crosshairValue)")
            onCrosshairPlaced?(ra, dec)
        } else {
            Self.logger.info("placeCrosshair: no WCS — using pixel-only sync")
            // Fire pixel-only sync callback for images without WCS
            onPixelCrosshairPlaced?(point)
        }
    }

    /// What the pixel under the crosshair says: its value, and its place on
    /// the sky, else on the image.
    private func readCrosshair(at point: CGPoint) {
        crosshairValue = pixelValueText(atDisplay: point) ?? ""
        if let (ra, dec) = sky(atDisplay: point) {
            showCrosshairSky(ra: ra, dec: dec)
        } else {
            showCrosshairPixel(point)
        }
    }

    private func showCrosshairSky(ra: Double, dec: Double) {
        crosshairRA = Sexagesimal.readoutHMS(degrees: ra)
        crosshairDec = Sexagesimal.readoutDMS(degrees: dec)
        crosshairRADeg = ra
        crosshairDecDeg = dec
    }

    private func showCrosshairPixel(_ point: CGPoint) {
        crosshairRA = String(format: "px %.0f", point.x)
        crosshairDec = String(format: "py %.0f", point.y)
        crosshairRADeg = nil
        crosshairDecDeg = nil
    }

    /// Apply a linked crosshair from the shared store (marks crosshair as linked).
    /// FITSTabHostModel should call this instead of setting crosshairPixel directly.
    func applyLinkedCrosshair(pixel: CGPoint, ra: Double, dec: Double) {
        crosshairPixel = pixel
        crosshairValue = pixelValueText(atDisplay: pixel) ?? ""
        showCrosshairSky(ra: ra, dec: dec)
        isLinkedCrosshair = true
        crosshairOutOfBounds = false
    }

    /// A linked crosshair known only by its pixel.
    func applyLinkedCrosshair(pixel: CGPoint) {
        crosshairPixel = pixel
        crosshairValue = pixelValueText(atDisplay: pixel) ?? ""
        showCrosshairPixel(pixel)
        isLinkedCrosshair = true
        crosshairOutOfBounds = false
    }

    /// Update cursor readout (no permanent crosshair).
    func updateCursorInfo(at point: CGPoint) {
        if let text = pixelValueText(atDisplay: point) {
            cursorPixelValue = text
        }
        if let (ra, dec) = sky(atDisplay: point) {
            cursorRA = Sexagesimal.readoutHMS(degrees: ra)
            cursorDec = Sexagesimal.readoutDMS(degrees: dec)
        }
    }

    /// The pointer is over no pixel: nothing is read.
    func clearCursorInfo() {
        cursorRA = ""
        cursorDec = ""
        cursorPixelValue = ""
    }

    /// Reconcile the crosshair with a newly-selected HDU's bounds: clear it
    /// entirely if it now falls outside, or — when it's still valid (or
    /// absent) — clear any stale out-of-bounds RA/Dec readout left over from a
    /// prior linked operation so the sidebar never shows old out-of-bounds
    /// coordinates on a valid view. Extracted from `selectHDU` for testability.
    func reconcileCrosshair(naxis1: Int, naxis2: Int) {
        guard let crosshair = crosshairPixel else {
            clearStaleOutOfBounds()
            return
        }
        let w = Double(naxis1), h = Double(naxis2)
        if crosshair.x < 0 || crosshair.x >= w || crosshair.y < 0 || crosshair.y >= h {
            Self.logger.info("selectHDU: clearing crosshair out of new HDU bounds (\(crosshair.x), \(crosshair.y)) vs \(naxis1)×\(naxis2)")
            clearCrosshair()
        } else {
            clearStaleOutOfBounds()
            // The new extension's value and position, not the last one's.
            if selectedHDU != nil { readCrosshair(at: crosshair) }
        }
    }

    func clearStaleOutOfBounds() {
        guard crosshairOutOfBounds else { return }
        crosshairOutOfBounds = false
        outOfBoundsRA = ""
        outOfBoundsDec = ""
    }

    /// Dispatch a "search at crosshair" action if WCS coordinates are available.
    func searchAtCrosshair() {
        guard let ra = crosshairRADeg, let dec = crosshairDecDeg else { return }
        onSearchAtPosition?(ra, dec)
    }

    #if os(macOS)
    /// Copy the current crosshair RA/Dec to the system clipboard.
    func copyCoordsToClipboard() {
        PlatformClipboard.copy("\(crosshairRA), \(crosshairDec)")
    }
    #endif
}

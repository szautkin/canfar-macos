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

extension FITSWCSTransform {
    /// How far the view turns, clockwise in radians, for north to be up when
    /// it shows the image mirrored (`flipX`) or not. The angle north is off by
    /// is measured as the sky is seen, east to the left: a view that shows it
    /// the other way round turns the other way.
    func northUpRotation(flipX: Bool) -> Double {
        (flipX == hasParityFlip ? northAngle : -northAngle) * .pi / 180
    }
}

/// The image's pixels on the display grid, and what is read from them.
extension FITSViewerModel {
    // MARK: - Geometry Utilities

    /// The 0-based FITS pixel coordinates (continuous) drawn at a display
    /// point. Pixel centres are whole numbers, half a pixel in from their
    /// corners (`FITSDisplayGrid`).
    static func fitsPixel(atDisplay point: CGPoint, naxis2: Int) -> (x: Double, y: Double) {
        FITSDisplayGrid(width: 0, height: naxis2).pixel(ofDisplay: point)
    }

    /// Where a 0-based FITS pixel coordinate is drawn.
    static func displayPoint(ofFITS pixel: (x: Double, y: Double), naxis2: Int) -> CGPoint {
        FITSDisplayGrid(width: 0, height: naxis2).display(ofPixel: pixel.x, pixel.y)
    }

    /// The sky drawn at a display point; nil without a WCS.
    func sky(atDisplay point: CGPoint) -> (ra: Double, dec: Double)? {
        guard let wcs, let hdu = selectedHDU else { return nil }
        let pixel = Self.fitsPixel(atDisplay: point, naxis2: hdu.header.naxis2)
        return wcs.pixelToWorld(x: pixel.x, y: pixel.y)
    }

    /// 0-based FITS array indices of the pixel drawn under a display-space
    /// point. `pixels` is stored in file order (row 0 first) and the
    /// renderer draws buffer row `naxis2 - 1 - displayRow`, so the row
    /// flips. This is the convention `probe_fits_pixel` takes.
    static func arrayPixel(atDisplay point: CGPoint, naxis2: Int) -> (x: Int, y: Int) {
        FITSDisplayGrid(width: 0, height: naxis2).index(ofDisplay: point)
    }

    /// Readout text for one sample: 4 significant digits, "NaN" for blanks.
    static func formatPixelValue(_ value: Float) -> String {
        value.isFinite ? String(format: "%.4g", value) : "NaN"
    }

    /// Raw sample at 0-based FITS array indices; nil outside the image.
    func sample(x: Int, y: Int) -> Float? {
        guard let hdu = selectedHDU,
              x >= 0, y >= 0, x < hdu.header.naxis1, y < hdu.header.naxis2 else { return nil }
        let index = y * hdu.header.naxis1 + x
        return pixels.indices.contains(index) ? pixels[index] : nil
    }

    /// Readout text for the pixel drawn under a display-space point.
    func pixelValueText(atDisplay point: CGPoint) -> String? {
        guard let hdu = selectedHDU else { return nil }
        let pixel = Self.arrayPixel(atDisplay: point, naxis2: hdu.header.naxis2)
        return sample(x: pixel.x, y: pixel.y).map(Self.formatPixelValue)
    }
}

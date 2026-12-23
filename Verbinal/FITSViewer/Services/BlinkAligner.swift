// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Transform parameters for overlaying image B on top of image A during blink comparison.
///
/// The overlay image is drawn at its own pixel size on image A's canvas, with a
/// CompositeTransform (mirror → rotate → scale → translate, centered on its midpoint).
/// Matching Windows BlinkAligner.BlinkTransform.
struct BlinkTransform: Sendable {
    /// Rotation in radians (North-up, matching image A's sky orientation).
    let rotation: Double
    /// Horizontal scale factor for image B (negative when parity differs from A).
    let scaleX: Double
    /// Vertical scale factor for image B.
    let scaleY: Double
    /// Image B's own pixel size: the box the scales are of.
    let imageSize: CGSize
    /// Pan offset X in canvas coordinates, centering the reference sky position.
    let translateX: Double
    /// Pan offset Y in canvas coordinates, centering the reference sky position.
    let translateY: Double
}

/// Pure math for aligning two FITS images for blink comparison.
///
/// Computes `BlinkTransform` so that overlay image B appears at the same sky
/// position and angular scale as image A's current viewport. Matches Windows
/// `BlinkAligner.ComputeAlignedTransform()`.
enum BlinkAligner {

    // MARK: - Main Entry Point

    /// Compute the transform to overlay image B aligned to image A's current view.
    ///
    /// - Parameters:
    ///   - wcsA: WCS of image A (the primary/reference image).
    ///   - wcsB: WCS of image B (the overlay image).
    ///   - rotationA: Image A's current viewport rotation in radians.
    ///   - flipXA: Whether image A's view is mirrored.
    ///   - zoomA: Image A's current viewport zoom (px/px, not angular).
    ///   - referenceRA: Reference sky position RA in degrees (use crosshair or WCS center).
    ///   - referenceDec: Reference sky position Dec in degrees.
    ///   - imageWidthB: Pixel width of image B.
    ///   - imageHeightB: Pixel height of image B.
    ///   - anchor: Where A's view has the reference position, from the canvas centre.
    /// - Returns: Transform for the overlay, or nil if WCS is degenerate.
    static func computeAlignedTransform(
        wcsA: FITSWCSTransform,
        wcsB: FITSWCSTransform,
        rotationA: Double,
        flipXA: Bool = false,
        zoomA: Double,
        referenceRA: Double,
        referenceDec: Double,
        imageWidthB: Int,
        imageHeightB: Int,
        anchor: CGPoint = .zero
    ) -> BlinkTransform? {
        guard wcsA.isValid, wcsB.isValid, imageWidthB > 0, imageHeightB > 0 else { return nil }

        // 1. Scale: a pixel of B covers on screen what its sky covers in A.
        let zoomB = computeMatchedZoom(
            zoomA: zoomA,
            angularFieldA: wcsA.pixelScaleArcsec,
            angularFieldB: wcsB.pixelScaleArcsec
        )

        // 2. Parity: B is mirrored when it would otherwise be of the other hand
        //    from A as A is shown, its view's own flip included.
        let aShownFlipped = wcsA.hasParityFlip != flipXA
        let mirrorB = wcsB.hasParityFlip != aShownFlipped
        let scaleXB = mirrorB ? -zoomB : zoomB

        // 3. Rotation: the same north on screen. Which way the difference of the
        //    north angles turns depends on the hand both are now shown in.
        let turn = (wcsA.northAngle - wcsB.northAngle) * .pi / 180.0
        let rotationB = rotationA + (aShownFlipped ? turn : -turn)

        // 4. Translate: put the reference position in B where A has it.
        var translate = CGPoint.zero
        if let pixelB = wcsB.worldToPixel(ra: referenceRA, dec: referenceDec) {
            let display = FITSDisplayGrid(width: imageWidthB, height: imageHeightB).display(ofPixel: pixelB.x, pixelB.y)
            let (x, y) = computeCenterTranslate(
                localX: display.x,
                localY: display.y,
                scaleX: scaleXB,
                scaleY: zoomB,
                rotation: rotationB,
                imgW: Double(imageWidthB),
                imgH: Double(imageHeightB)
            )
            translate = CGPoint(x: x + anchor.x, y: y + anchor.y)
        }
        // Else the reference is not in image B: centred, best-effort.

        return BlinkTransform(
            rotation: rotationB,
            scaleX: scaleXB,
            scaleY: zoomB,
            imageSize: CGSize(width: imageWidthB, height: imageHeightB),
            translateX: translate.x,
            translateY: translate.y
        )
    }

    // MARK: - Viewport Math (matches Windows ViewportMath)

    /// Compute the zoom for image B that matches the angular scale of image A on
    /// screen: `zoomA · (angularFieldB / angularFieldA)`, the two fields being of
    /// the same number of pixels (one, here).
    static func computeMatchedZoom(
        zoomA: Double,
        angularFieldA: Double,
        angularFieldB: Double
    ) -> Double {
        guard angularFieldA > 0, angularFieldB > 0 else { return zoomA }
        return zoomA * (angularFieldB / angularFieldA)
    }

    /// The translate that puts a given local point of the overlay at the canvas
    /// centre, the overlay being centred there at none.
    ///
    /// Transform order (CompositeTransform with center origin):
    ///   center → scale → rotate → translate → uncenter
    ///
    /// Matches Windows `ViewportMath.ComputeCenterTranslate()`.
    static func computeCenterTranslate(
        localX: Double, localY: Double,
        scaleX: Double, scaleY: Double,
        rotation: Double,
        imgW: Double, imgH: Double
    ) -> (translateX: Double, translateY: Double) {
        let cosR = cos(rotation)
        let sinR = sin(rotation)

        // Scale relative to image center, then rotate
        let dx = (localX - imgW / 2) * scaleX
        let dy = (localY - imgH / 2) * scaleY
        return (-(dx * cosR - dy * sinR), -(dx * sinR + dy * cosR))
    }
}

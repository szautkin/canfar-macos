// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CoreGraphics
import Foundation

/// Select Area (Windows parity): a box dragged on the image — armed from
/// the toolbar, or with ⌘ held — becomes the region of a figure, and
/// Export Figure opens on it. The gesture and the figure are one action.
extension FITSViewerModel {

    /// The figure region a box dragged from `start` to `end` on the canvas
    /// covers: the image pixels under it, whole, as a FITS pixel box
    /// (`FITSFigureRegion.box`). Nil when it covers no pixel of the image.
    func areaRegion(from start: CGPoint, to end: CGPoint, canvasSize: CGSize) -> FITSFigureRegion? {
        guard let grid = displayGrid, let transform = displayTransform(canvasSize: canvasSize) else { return nil }
        // Each corner, as the view may be turned or flipped.
        let corners = [start, CGPoint(x: end.x, y: start.y), CGPoint(x: start.x, y: end.y), end].map(transform.screenToImage)
        let box = CGRect.bounding(corners)
            .intersection(CGRect(x: 0, y: 0, width: grid.width, height: grid.height))
        guard !box.isNull, box.width > 0, box.height > 0 else { return nil }
        let left = box.minX.rounded(.down), right = box.maxX.rounded(.up)
        let top = box.minY.rounded(.down), bottom = box.maxY.rounded(.up)
        // The display grid's rows go down; FITS rows go up.
        return .box(x: left, y: Double(grid.height) - bottom, width: right - left, height: bottom - top)
    }

    /// A box dragged out and let go: Export Figure opens on what it covers,
    /// and the canvas goes back to panning. Answers why not when it covers
    /// nothing of the image — Select Area stays, to try again.
    func finishArea(from start: CGPoint, to end: CGPoint, canvasSize: CGSize, canvas: MarkEditor?) -> String? {
        areaBand = nil
        guard let region = areaRegion(from: start, to: end, canvasSize: canvasSize) else {
            return String(localized: "That area is off the image")
        }
        // Too small a box would open Export Figure only to be refused there.
        if let grid = displayGrid, case .box(_, _, let width, let height) = region {
            let least = min(Double(FITSFigureFraming.minimumSide), Double(grid.width), Double(grid.height))
            if width < least || height < least {
                return String(localized: "That area is too small: drag over at least \(Int(least)) × \(Int(least)) pixels")
            }
        }
        if canvas?.tool == .selectArea { canvas?.tool = .pan }
        figureRegion = region
        return nil
    }
}

extension MarkEditor {
    /// Select Area is the canvas's tool: the next drag draws a box.
    var selectingArea: Bool { tool == .selectArea }

    /// Why no area of `tab` can be selected; nil when one can.
    static func areaProblem(over tab: FITSViewerModel) -> String? {
        tab.renderedImage == nil ? "The active tab shows no image to select an area of" : nil
    }

    /// Select Area on or off over `tab` — its button's twin for an
    /// assistant (`set_fits_view` `selectArea`). Answers why not when the
    /// tab shows no image to select from.
    func setSelectingArea(_ on: Bool, over tab: FITSViewerModel) -> String? {
        if on, let problem = Self.areaProblem(over: tab) { return problem }
        if on { tool = .selectArea } else if tool == .selectArea { tool = .pan }
        if !on { tab.areaBand = nil }
        return nil
    }
}

extension FITSFigureRegion {
    /// A box's size in pixels, as the Export Figure sheet names it.
    var boxSize: (width: Int, height: Int)? {
        guard case .box(_, _, let width, let height) = self else { return nil }
        return (Int(width), Int(height))
    }
}

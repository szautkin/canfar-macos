// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import ImageIO
import SwiftUI
import XCTest
@testable import Verbinal

/// What a figure's file holds: its size on the page, and the colour bar's ends.
@MainActor
final class FigureFileTests: XCTestCase {

    private func properties(_ data: Data) throws -> [CFString: Any] {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    /// A 2× PNG has twice the pixels and says 144 dots an inch: placed at the plate's size.
    func testAPNGKeepsThePlatesSize() throws {
        let png = try FigureFile.data(Color.red.frame(width: 50, height: 20), as: .png, scale: 2)

        let properties = try properties(png)
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 100)
        XCTAssertEqual(properties[kCGImagePropertyPixelHeight] as? Int, 40)
        XCTAssertEqual(try XCTUnwrap(properties[kCGImagePropertyDPIWidth] as? Double), 144, accuracy: 0.5)

        let renderer = ImageRenderer(content: Color.red.frame(width: 50, height: 20))
        renderer.scale = 2
        let tiff = try XCTUnwrap(renderer.nsImage?.tiffRepresentation)
        let before = try self.properties(try XCTUnwrap(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])))
        for key in [kCGImagePropertyDPIWidth, kCGImagePropertyDepth, kCGImagePropertyProfileName,
                    kCGImagePropertyHasAlpha, kCGImagePropertyColorModel] {
            XCTAssertEqual(String(describing: properties[key]), String(describing: before[key]), "\(key)")
        }
    }

    func testAPDFIsOnePageOfThePlatesSize() throws {
        let pdf = try FigureFile.data(Color.red.frame(width: 50, height: 20), as: .pdf, scale: 2)

        let document = try XCTUnwrap(CGDataProvider(data: pdf as CFData).flatMap(CGPDFDocument.init))
        XCTAssertEqual(document.numberOfPages, 1)
        XCTAssertEqual(document.page(at: 1)?.getBoxRect(.mediaBox).size, CGSize(width: 50, height: 20))
    }

    func testTheColourBarReachesTheTopOfTheTable() throws {
        let last = try XCTUnwrap(colormapPreviewStops(.grayscale).last)
        XCTAssertEqual(try XCTUnwrap(NSColor(last).usingColorSpace(.sRGB)).redComponent, 1, accuracy: 0.001)
    }
}

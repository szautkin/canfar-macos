// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// The viewer's geometry is the image's, whatever size its picture is drawn at.
@MainActor
final class FITSDisplayTests: XCTestCase {

    func testTheViewportIsSizedByTheImageNotItsPicture() async throws {
        let model = FITSViewerModel()
        FITSTestFixtures.loadRamp(into: model, width: 30, height: 20)
        model.renderParams.minCut = 0
        model.renderParams.maxCut = 600
        model.renderImage()
        try await eventually("the picture is drawn") { !model.isRendering }
        let rendered = try XCTUnwrap(model.renderedImage)
        XCTAssertEqual([rendered.width, rendered.height], [30, 20], "under the limits, the picture is the image")
        XCTAssertEqual(model.imageSize, CGSize(width: 30, height: 20))
        XCTAssertEqual(model.displayTransform(canvasSize: CGSize(width: 300, height: 200))?.imageSize, CGSize(width: 30, height: 20))

        // New pixels, a new picture: the old one is not drawn for them.
        FITSTestFixtures.loadRamp(into: model, width: 30, height: 20)
        model.pixels = model.pixels.map { $0 * 2 }
        model.renderImage()
        try await eventually("the new picture is drawn") { !model.isRendering }
        let second = try XCTUnwrap(model.renderedImage)
        XCTAssertNotEqual(try XCTUnwrap(second.dataProvider?.data) as Data, try XCTUnwrap(rendered.dataProvider?.data) as Data,
                          "the pixels drawn are the new ones")

        // A picture of another size moves nothing: the geometry is the image's.
        let small = try XCTUnwrap(rendered.cropping(to: CGRect(x: 0, y: 0, width: 3, height: 2)))
        model.renderedImage = small
        XCTAssertEqual(model.displayTransform(canvasSize: CGSize(width: 300, height: 200))?.imageSize, CGSize(width: 30, height: 20))
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit
import XCTest
@testable import Verbinal

@MainActor
final class FITSFlatImageTests: XCTestCase {

    /// An image of one value has cuts with no width, and nothing can be drawn between them: it showed no
    /// picture at all.
    func testAFlatImageIsDrawn() async throws {
        let model = FITSViewerModel()
        FITSTestFixtures.loadRamp(into: model, width: 8, height: 8)
        model.pixels = Array(repeating: 42, count: 64)
        await model.applyAutoCut()
        XCTAssertEqual(model.renderParams.minCut, 42)
        XCTAssertGreaterThan(model.renderParams.maxCut, 42)
        try await eventually("the flat image is drawn") { model.renderedImage != nil }
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Ticket 038: the debounced render's `Task.sleep` is the deliberate
/// cancellation point. A superseding call must cancel the earlier debounce so
/// it never fires a stale render, and a single call must produce exactly one
/// render after the debounce interval elapses.
@MainActor
final class FITSRenderDebounceTests: XCTestCase {

    func testSingleDebouncedCallRendersExactlyOnce() async {
        let model = FITSViewerModel()
        model.renderDebounceMs = 5  // short interval for the test
        var renderCount = 0
        model.renderImageOverride = { renderCount += 1 }

        model.renderImageDebounced()
        await model.awaitDebounceForTesting()

        XCTAssertEqual(renderCount, 1, "one debounced call fires exactly one render")
    }

    /// The superseded debounce is the shorter one, so it would fire first if it
    /// were not cancelled: by the time the newest has fired, it would have.
    func testSupersedingCallCancelsEarlierDebounce() async {
        let model = FITSViewerModel()
        var renderCount = 0
        model.renderImageOverride = { renderCount += 1 }

        model.renderDebounceMs = 5
        model.renderImageDebounced()
        model.renderDebounceMs = 50
        model.renderImageDebounced()
        await model.awaitDebounceForTesting()

        XCTAssertEqual(renderCount, 1,
                       "the superseded debounce must not produce a render after cancellation")
    }

    func testSupersedingCallProducesOnlyOneRender() async {
        let model = FITSViewerModel()
        var renderCount = 0
        model.renderImageOverride = { renderCount += 1 }

        // A slider drag: each tick supersedes the one before.
        for delay in [5, 5, 5, 50] {
            model.renderDebounceMs = delay
            model.renderImageDebounced()
        }
        await model.awaitDebounceForTesting()

        XCTAssertEqual(renderCount, 1,
                       "a superseding debounce yields exactly one render, not two")
    }

    // MARK: - Busy while it draws (the person's ask, 2026-10-13)

    private func drawn(_ model: FITSViewerModel) async throws {
        try await eventually("the image is drawn") { !model.isRendering }
    }

    func testARenderIsBusyFromTheClickUntilTheNewestIsDrawn() async throws {
        let model = FITSViewerModel()
        FITSTestFixtures.loadRamp(into: model)
        model.renderParams.colormap = .heat
        model.renderImage()
        XCTAssertTrue(model.isRendering, "busy at once")
        model.renderParams.colormap = .viridis
        model.renderImage()  // supersedes the first
        try await drawn(model)

        let alone = FITSViewerModel()
        FITSTestFixtures.loadRamp(into: alone)
        alone.renderParams = model.renderParams
        alone.renderImage()
        try await drawn(alone)
        let newest = try XCTUnwrap(model.renderedImage?.dataProvider?.data) as Data
        XCTAssertEqual(newest, try XCTUnwrap(alone.renderedImage?.dataProvider?.data) as Data,
                       "the newest colour map is what is drawn")

        alone.renderParams.colormap = .heat
        alone.renderImage()
        try await drawn(alone)
        XCTAssertNotEqual(newest, try XCTUnwrap(alone.renderedImage?.dataProvider?.data) as Data, "not the superseded one")
    }

    func testASliderIsBusyDuringItsWaitToo() async throws {
        let model = FITSViewerModel()
        FITSTestFixtures.loadRamp(into: model)
        model.renderDebounceMs = 30
        model.renderImageDebounced()
        XCTAssertTrue(model.isRendering, "busy while the debounce waits, not only once it draws")
        await model.awaitDebounceForTesting()
        try await drawn(model)
        XCTAssertNotNil(model.renderedImage)
    }

    func testNothingToDrawIsNotBusy() {
        let model = FITSViewerModel()
        model.renderImageDebounced()
        XCTAssertFalse(model.isRendering)
        model.renderImage()
        XCTAssertFalse(model.isRendering)
    }
}

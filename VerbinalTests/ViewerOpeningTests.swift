// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Opening a file in a viewer (plan 56 part A). The person's report
/// (2026-11-05): from Research, the FITS Viewer opened a tab and showed its
/// recent files — the screen's task that opened the file had cancelled
/// itself, the picture was dropped, and the tab still said open.
@MainActor
final class ViewerOpeningTests: XCTestCase {
    /// Registered as each file is written, so one that fails to write leaves none of the others.
    private func removedAfter(_ url: URL) -> URL {
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    /// Open means drawn (plan 38): an open whose caller goes away still
    /// draws, or says it could not — never open with nothing to show.
    func testAFITSOpenWhoseCallerIsCancelledStillDraws() async throws {
        let url = removedAfter(try FITSTestFixtures.writeImage())
        let model = FITSViewerModel()
        let caller = Task { await model.open(url: url) }
        // Let it start: cancelled before it has, the open sees nothing of a caller going away.
        await Task.yield()
        XCTAssertTrue(model.document.state.isOpening, "\(model.document.state)")
        caller.cancel()
        await caller.value
        XCTAssertTrue(model.document.state.isOpen, "\(model.document.state)")
        XCTAssertNotNil(model.renderedImage, "open means drawn")
    }

    func testACubeOpenWhoseCallerIsCancelledStillDraws() async throws {
        let url = removedAfter(try FITSTestFixtures.writeCube())
        let model = CubeViewerModel()
        let caller = Task { await model.open(url: url) }
        // Let it start: cancelled before it has, the open sees nothing of a caller going away.
        await Task.yield()
        XCTAssertTrue(model.document.state.isOpening, "\(model.document.state)")
        caller.cancel()
        await caller.value
        XCTAssertTrue(model.document.state.isOpen, "\(model.document.state)")
        XCTAssertNotNil(model.sliceImage, "open means drawn")
    }

    // MARK: - The router (plan 56 step 3)

    func testEachFileGoesToTheViewerItIsFor() async throws {
        let state = AppState()
        let image = removedAfter(try FITSTestFixtures.writeImage()), cube = removedAfter(try FITSTestFixtures.writeCube())
        let x1d = removedAfter(try FITSTestFixtures.writeSpectrumTable())
        let csv = removedAfter(FileManager.default.temporaryDirectory.appendingPathComponent("route-\(UUID().uuidString).csv"))
        try Data("wavelength [nm],flux\n500,1\n501,2\n".utf8).write(to: csv)
        let route = { (url: URL) in await state.fileViewer(for: url) }
        let routedImage = await route(image), routedCube = await route(cube)
        let routedX1d = await route(x1d), routedCSV = await route(csv)
        XCTAssertEqual(routedImage, .astronomy(.fits))
        XCTAssertNil(routedCube, "a cube: the person chooses")
        XCTAssertEqual(routedX1d, .spec, "an _x1d is a spectrum")
        XCTAssertEqual(routedCSV, .spec)
        let missing = await route(URL(fileURLWithPath: "/tmp/gone-\(UUID().uuidString).fits"))
        XCTAssertEqual(missing, .astronomy(.fits), "the FITS Viewer says why it will not open")
    }

    /// Research's Open, to each viewer: the file is open and drawn there.
    func testResearchOpensInEachViewer() async throws {
        let state = AppState()
        let image = removedAfter(try FITSTestFixtures.writeImage()), cube = removedAfter(try FITSTestFixtures.writeCube())
        let x1d = removedAfter(try FITSTestFixtures.writeSpectrumTable())

        await state.open(image).value
        XCTAssertEqual(state.currentMode, .fitsViewer)
        XCTAssertNotNil(state.fitsTabHost.activeTab?.renderedImage)

        await state.open(x1d).value
        XCTAssertEqual(state.currentMode, .specViewer)
        XCTAssertEqual(state.specViewer.selected?.url.lastPathComponent, x1d.lastPathComponent)

        await state.open(cube).value
        XCTAssertEqual(state.pendingViewerChoiceURL, cube, "Open As asks")
        try await XCTUnwrap(state.openPendingViewerChoiceAsCube()).value
        XCTAssertEqual(state.currentMode, .cubeViewer)
        XCTAssertNotNil(state.cubeTabHost.activeTab.sliceImage)

        await state.open(x1d, in: .astronomy(.fits)).value
        XCTAssertEqual(state.currentMode, .fitsViewer, "Open In: the viewer named")
        XCTAssertNotNil(state.fitsTabHost.activeTab?.table, "a table in the FITS Viewer")
    }
}

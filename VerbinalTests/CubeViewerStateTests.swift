// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CoreGraphics
import XCTest
import VerbinalKit
@testable import Verbinal

/// What a viewer tab keeps from one file, tab or moment to the next, and the
/// viewer tools that must change nothing when they refuse.
@MainActor
final class CubeViewerStateTests: XCTestCase {

    private var files: [URL] = []

    override func tearDown() {
        for url in files { try? FileManager.default.removeItem(at: url) }
        files = []
    }

    private func cubeFile(nz: Int = 5) throws -> URL {
        let url = try FITSTestFixtures.writeCube(nz: nz)
        files.append(url)
        return url
    }

    private func call<T: AITool>(_ tool: T, _ json: String) async -> ToolResult {
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget())
        return await tool.invoke(arguments: Data(json.utf8), context: context)
    }

    private func assertInvalid(_ result: ToolResult, line: UInt = #line) {
        guard case .failed(.invalidArgument) = result else { return XCTFail("\(result)", line: line) }
    }

    func testAFailedOpenLeavesNothingOfTheLastCube() async throws {
        let model = CubeViewerModel()
        await model.open(url: try cubeFile())
        await model.probe(x: 1, y: 1)
        XCTAssertNotNil(model.probeSpectrum)
        let bad = try FITSTestFixtures.writeNonFITSFile()
        files.append(bad)
        await model.open(url: bad)
        XCTAssertFalse(model.hasData)
        XCTAssertNil(model.probeSpectrum)
        XCTAssertNil(model.sliceImage)
        XCTAssertEqual(model.nz, 0)
        model.close()
        XCTAssertNil(model.fileURL)
        XCTAssertEqual(model.document.state, .empty)
    }

    func testTheNewestOpenWins() async throws {
        let model = CubeViewerModel()
        let first = try cubeFile(nz: 3), second = try cubeFile(nz: 7)
        let earlier = Task { await model.open(url: first) }
        while model.fileURL != first { await Task.yield() }
        await model.open(url: second)
        await earlier.value
        XCTAssertEqual(model.fileURL, second)
        XCTAssertEqual(model.nz, 7)
        XCTAssertTrue(model.isLoaded)
    }

    func testAHiddenTabsPlaybackWaits() async throws {
        let host = CubeTabHostModel()
        let playing = host.activeTab
        await playing.open(url: try cubeFile())
        playing.playbackFPS = 60
        host.tabs.append(CubeViewerModel())
        host.activeTabIndex = 1
        XCTAssertTrue(playing.isHidden)
        let channel = playing.channel
        playing.startPlayback()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(playing.channel, channel)
        host.activeTabIndex = 0
        for _ in 0..<200 where playing.channel == channel { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotEqual(playing.channel, channel)
        playing.stopPlayback()
    }

    /// The Export Figure sheet's marks stay with the picture it captured.
    func testAFiguresMarksKeepTheChannelTheyWereTakenOn() async throws {
        let model = CubeViewerModel()
        await model.open(url: try cubeFile())
        model.setChannel(2)
        let marks = model.figureMarks()
        model.setChannel(3)
        let size = CGSize(width: 400, height: 300)
        XCTAssertNotNil(marks(size)?.point(Mark.Anchor(space: .data, x: 1, y: 1, z: 2)))
        XCTAssertNil(marks(size)?.point(Mark.Anchor(space: .data, x: 1, y: 1, z: 3)))
    }

    func testADraggedOpacityPointStaysBetweenTheEnds() {
        let curve: [SIMD2<Float>] = [SIMD2(0.2, 0), SIMD2(0.5, 0.5), SIMD2(0.8, 1)]
        let dragged = TransferFunctionEditor.dragged(curve, 1, to: CGPoint(x: 0, y: 50), w: 100, h: 100)
        XCTAssertEqual(dragged[1], SIMD2(0.2, 0.5))
        let end = TransferFunctionEditor.dragged(curve, 2, to: CGPoint(x: 0, y: 100), w: 100, h: 100)
        XCTAssertEqual(end[2], SIMD2(0.8, 0), "an end moves in opacity only")
        XCTAssertEqual(TransferFunctionEditor.dragged(curve, 3, to: .zero, w: 100, h: 100), curve)
    }

    func testARefusedSetFITSViewChangesNothing() async throws {
        let state = AppState()
        let first = state.fitsTabHost.addTab(), second = state.fitsTabHost.addTab()
        FITSTestFixtures.loadRamp(into: first, path: "/tmp/one.fits")
        FITSTestFixtures.loadRamp(into: second, path: "/tmp/two.fits")
        let before = first.renderParams
        for json in [#"{"tabIndex":0,"stretch":"log","colormap":"nope"}"#, #"{"tabIndex":0,"stretch":"log","maxCut":1e40}"#,
                     #"{"tabIndex":0,"stretch":"log","zoom":0}"#, #"{"tabIndex":0,"stretch":"log","selectArea":true}"#] {
            assertInvalid(await call(state.makeSetFITSViewTool(), json))
        }
        XCTAssertEqual(state.fitsTabHost.activeTabIndex, 1)
        XCTAssertEqual(first.renderParams.stretch, before.stretch)
        XCTAssertEqual(first.renderParams.maxCut, before.maxCut)
    }

    func testAnHDUThatCannotBeReadIsNotReportedAsSelected() async throws {
        let state = AppState()
        let url = try FITSTestFixtures.writeImage()
        files.append(url)
        let tab = state.fitsTabHost.addTab()
        await tab.open(url: url)
        XCTAssertTrue(tab.isLoaded)
        try FileManager.default.removeItem(at: url)
        assertInvalid(await call(state.makeSelectHDUTool(), #"{"index":0}"#))
    }

    func testARefusedBlinkChangesNoInterval() async {
        let state = AppState()
        _ = state.fitsTabHost.addTab()
        let interval = state.fitsTabHost.blink.interval
        for json in [#"{"intervalSeconds":60}"#, #"{"intervalSeconds":3}"#, #"{"intervalSeconds":3,"action":"pause"}"#] {
            assertInvalid(await call(state.makeBlinkFITSTabsTool(), json))
        }
        XCTAssertEqual(state.fitsTabHost.blink.interval, interval)
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// The FITS viewer's pixels, tabs and figure requests, and the marks on
/// them: what was wrong at their edges.
@MainActor
final class FITSMarksReviewTests: XCTestCase {

    private let wcsCards = [("CTYPE1", "'RA---TAN'"), ("CTYPE2", "'DEC--TAN'"), ("CRVAL1", "150.0"), ("CRVAL2", "2.0"),
                            ("CRPIX1", "50.0"), ("CRPIX2", "50.0"), ("CDELT1", "-0.001"), ("CDELT2", "0.001")]

    private func tab(_ model: FITSViewerModel? = nil) -> FITSViewerModel {
        let model = model ?? FITSViewerModel()
        FITSTestFixtures.loadRamp(into: model, wcsCards: wcsCards)
        return model
    }

    private func call<T: AITool>(_ tool: T, _ json: String) async -> ToolResult {
        await tool.invoke(arguments: Data(json.utf8), context: AIToolContext(
            origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9)))
    }

    private func refused(_ result: ToolResult, _ words: String, line: UInt = #line) {
        guard case .failed(let reason) = result else { return XCTFail("expected a refusal, got \(result)", line: line) }
        XCTAssertTrue("\(reason)".contains(words), "\(reason)", line: line)
    }

    // MARK: - Pixels

    /// The middle of a pixel as drawn is that pixel's own position.
    func testTheMiddleOfAPixelReadsItsOwnSky() throws {
        let model = tab()
        let wcs = try XCTUnwrap(model.wcs)
        model.placeCrosshair(at: CGPoint(x: 0.5, y: 99.5))   // FITS pixel (0, 0), bottom left
        let expected = wcs.pixelToWorld(x: 0, y: 0)
        XCTAssertEqual(try XCTUnwrap(model.crosshairRADeg), expected.ra, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(model.crosshairDecDeg), expected.dec, accuracy: 1e-9)

        // The upper half of the top row is on the image.
        let top = wcs.pixelToWorld(x: 10, y: 99.4)
        XCTAssertEqual(model.goToCoordinate(ra: top.ra, dec: top.dec), .centred)
    }

    func testAPositionWithNoUsablePixelDoesNotStopTheApp() {
        let model = FITSViewerModel()
        FITSTestFixtures.loadRamp(into: model, wcsCards: wcsCards.filter { !$0.0.hasPrefix("CDELT") }
                                  + [("CDELT1", "-1e-18"), ("CDELT2", "1e-18")])
        let outcome = model.goToCoordinate(ra: 200, dec: 2)
        XCTAssertNotEqual(outcome, .centred)
        XCTAssertNotNil(outcome.refusal)
    }

    func testAZeroCanvasHasNoFit() {
        XCTAssertNil(ViewportTransform.fitZoom(imageSize: CGSize(width: 10, height: 10), canvasSize: .zero, rotation: 0))
    }

    // MARK: - Tabs

    func testClosingATabBeforeTheShownOneKeepsItShown() {
        let host = FITSTabHostModel()
        _ = host.addTab()
        let second = host.addTab()
        _ = host.addTab()
        host.activeTabIndex = 1
        host.closeTab(at: 0)
        XCTAssertTrue(host.activeTab === second)
    }

    func testClosingAnotherTabKeepsTheBlinkingPair() {
        let host = FITSTabHostModel()
        _ = host.addTab()
        let a = host.addTab(), b = host.addTab()
        host.startBlink(tabA: 1, tabB: 2)
        host.closeTab(at: 0)
        XCTAssertTrue(host.isBlinking)
        XCTAssertTrue(host.tabs[host.blinkTabA] === a)
        XCTAssertTrue(host.tabs[host.blinkTabB] === b)
        host.stopBlink()
    }

    func testANegativeTabDoesNotBlink() {
        let host = FITSTabHostModel()
        _ = host.addTab()
        _ = host.addTab()
        host.startBlink(tabA: -1, tabB: 1)
        XCTAssertFalse(host.isBlinking)
    }

    func testAClickWithNoSkyForgetsTheSkyClickedBefore() {
        let host = FITSTabHostModel()
        let sky = tab(host.addTab())
        host.setLinkCrosshair(true)
        sky.placeCrosshair(at: CGPoint(x: 10.5, y: 10.5))
        let flat = host.addTab()
        FITSTestFixtures.loadRamp(into: flat)
        host.activeTabIndex = 1
        flat.placeCrosshair(at: CGPoint(x: 70.5, y: 70.5))
        host.activeTabIndex = 0
        XCTAssertEqual(sky.crosshairPixel, CGPoint(x: 70.5, y: 70.5))
    }

    // MARK: - Figures and tools

    func testAFigureBoxNoImageCouldHaveIsRefused() {
        for json in [#"{"region":"box","x":1e300,"y":0,"width":10,"height":10}"#,
                     #"{"region":"box","x":0,"y":0,"width":1e300,"height":10}"#] {
            XCTAssertThrowsError(try ExportFITSFigureTool.request(
                from: JSONDecoder().decode(ExportFITSFigureTool.Args.self, from: Data(json.utf8))))
        }
    }

    func testGoToRefusesWhatIsNotAPosition() async {
        let tool = FITSGotoCoordinateTool(goTo: { _, _ in .centred })
        refused(await call(tool, #"{"raDeg":400,"decDeg":0}"#), "raDeg")
        refused(await call(tool, #"{"raDeg":0,"decDeg":100}"#), "decDeg")
    }

    // MARK: - Marks

    func testAChannelTooLargeOrNegativeIsRefused() async {
        let state = AppState(marks: MarkStore(persistence: nil))
        for channel in ["9223372036854775807", "-5"] {
            refused(await call(state.makeAnnotateCubeTool(),
                               #"{"target":"/tmp/none.fits","x":1,"y":1,"radius":2,"channel":\#(channel)}"#), "position")
        }
    }

    func testAnUnknownExportFormatIsRefused() async {
        let state = AppState(marks: MarkStore(persistence: nil))
        refused(await call(state.makeExportAnnotationsTool(), #"{"target":"/tmp/none.fits","format":"csv"}"#), "ds9 or json")
    }

    /// Ids are per file and extension: "m1" is on many of them.
    func testDeletingOneFilesMarkLeavesAnothersBeingNamed() throws {
        let suite = "FITSMarksReviewTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let editor = MarkEditor(store: MarkStore(persistence: nil), defaults: defaults)
        let one = MarkStore.Target(file: URL(fileURLWithPath: "/tmp/one.fits"), hdu: 0)
        let two = MarkStore.Target(file: URL(fileURLWithPath: "/tmp/two.fits"), hdu: 0)
        let mark = Mark(id: "m1", kind: .circle, anchor: .init(space: .imagePixel, x: 1, y: 1), extent: .square(2),
                        author: .user, createdAt: Date())
        try editor.store.add(mark, to: one)
        try editor.store.add(mark, to: two)
        editor.beginNaming("m1", on: one)
        editor.delete("m1", on: two)
        editor.clear(two)
        XCTAssertEqual(editor.naming?.target, one)
    }

    func testASpectrumsMarkStaysOutOfTheImageRegions() {
        let line = Mark(id: "l", kind: .line, anchor: .init(space: .spectral, x: 6.5e-7, y: 0), text: "H\nalpha",
                        author: .user, createdAt: Date())
        let region = MarkExport.ds9([line])
        XCTAssertFalse(region.contains("image"), region)
        XCTAssertTrue(region.contains("text={H alpha}"), region)
    }

    func testAColourIsSixASCIIDigits() {
        XCTAssertEqual(Mark.Style.normalisedColour("#FF00aa"), "#ff00aa")
        XCTAssertNil(Mark.Style.normalisedColour("###ff00aa"))
        XCTAssertNil(Mark.Style.normalisedColour("ＡＡＡＡＡＡ"))
    }
}

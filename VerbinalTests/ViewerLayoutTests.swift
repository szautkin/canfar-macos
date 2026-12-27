// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import SwiftUI
import VerbinalKit
@testable import Verbinal

/// The viewers fit their window (seen 2026-10-13): with no file open, the
/// FITS viewer's empty state wanted 1,320 points of height and pushed the
/// toolbar, the tabs and the activity bar off an 826-point window — and it
/// showed the image controls beside nothing. Laid out in a real window,
/// with the recent files the test host has.
@MainActor
final class ViewerLayoutTests: XCTestCase {

    /// `view` in a window of `size`, laid out; `body` reads it before it closes.
    private func laidOut<V: View>(_ view: V, in size: CGSize, _ body: (NSView) throws -> Void) rethrows {
        try LaidOut.window(view, size, body)
    }

    private func splitViews(in view: NSView) -> [NSSplitView] { LaidOut.splitViews(in: view) }

    /// A split view's panes are no taller than the room it has — the
    /// overflow hid there: SwiftUI saw a 51-point view, AppKit a 1,320-point
    /// split view in a 775-point space.
    private func assertSplitsFit(in host: NSView, _ size: CGSize, _ what: String = "", file: StaticString = #filePath, line: UInt = #line) {
        for split in splitViews(in: host) {
            XCTAssertLessThanOrEqual(split.frame.height, (split.superview?.bounds.height ?? 0) + 0.5,
                                     "\(what) panes taller than their room in a \(Int(size.height))-point window", file: file, line: line)
        }
    }

    private let windows = [CGSize(width: 1457, height: 826), CGSize(width: 900, height: 420)]

    func testWithNoFileOpenTheFITSViewerFitsAndShowsNoControls() {
        let state = AppState()
        _ = state.fitsTabHost.addTab()
        for size in windows {
            laidOut(FITSViewerRootView().environment(state), in: size) { host in
                XCTAssertLessThanOrEqual(host.fittingSize.height, size.height, "taller than a \(Int(size.height))-point window")
                XCTAssertTrue(splitViews(in: host).isEmpty, "no image controls beside nothing")
            }
        }
    }

    /// The FITS Viewer in a window of its own, read as an assistant reads it.
    private func elementsOfTheFITSViewer(_ state: AppState) async throws -> [UIElement] {
        let window = ShownWindow.open(FITSViewerRootView().environment(state).frame(width: 900, height: 700).uiWindowPlace(.main),
                                      size: CGSize(width: 900, height: 700))
        defer { ShownWindow.close(window) }
        let source = AXElementSource(screenName: { _, _, _ in "fits" })
        await source.ready()
        return try await ShownWindow.settled(window, by: source).1
    }

    /// With no tab, the FITS Viewer said only "Open a FITS file to view
    /// astronomical images.": no recent file, though an empty tab offers them
    /// (QA 80, 80-Z-9). It is the empty tab's own state now.
    func testWithNoTabTheFITSViewerOffersItsRecentFiles() async throws {
        try await AXReadable.require()
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let file = folder.appendingPathComponent("qa80-recent-\(UUID().uuidString.prefix(8)).fits")
        try Data("SIMPLE  =                    T".utf8).write(to: file)
        RecentFiles.fits.add(file)
        defer {
            RecentFiles.fits.items.filter { $0.path == file.path }.forEach(RecentFiles.fits.remove)
            try? FileManager.default.removeItem(at: file)
        }
        XCTAssertTrue(RecentFiles.fits.items.contains { $0.path == file.path }, "remembered")
        let state = AppState()
        XCTAssertTrue(state.fitsTabHost.tabs.isEmpty, "no tab")

        let elements = try await elementsOfTheFITSViewer(state)
        let said = elements.map { "\($0.kind) \($0.name ?? "—")" }
        XCTAssertTrue(elements.contains { $0.kind == .button && $0.name == file.lastPathComponent }, "the recent file: \(said)")
        XCTAssertTrue(elements.contains { $0.kind == .button && $0.name == "Open FITS File…" }, "\(said)")
    }

    /// QA 83, 83-H-7: the last tab had no ×, so it could not be closed.
    func testTheLastFITSTabHasItsClose() async throws {
        try await AXReadable.require()
        let state = AppState()
        _ = state.fitsTabHost.addTab()
        let elements = try await elementsOfTheFITSViewer(state)
        XCTAssertEqual(state.fitsTabHost.tabCount, 1)
        XCTAssertTrue(elements.contains { $0.kind == .button && $0.name == "Close tab" },
                      "\(elements.map { "\($0.kind) \($0.name ?? "—")" })")
    }

    func testWithAFileOpenTheControlsAreBesideItAndFit() {
        let state = AppState()
        openImage(in: state.fitsTabHost.addTab())
        for size in windows {
            laidOut(FITSViewerRootView().environment(state), in: size) { host in
                let split = splitViews(in: host)
                XCTAssertEqual(split.count, 1, "the controls beside the image")
                assertSplitsFit(in: host, size)
            }
        }
    }

    // MARK: - Side panels keep to their width (2026-10-15)

    private func controlsOutside(_ host: NSView) -> [String] { LaidOut.controlsOutside(host) }

    private func controlsOutsideTheirPanes(_ host: NSView) -> [String] { LaidOut.controlsOutsideTheirPanes(host) }

    /// A spectrum of 2000 points, its wavelengths from `first` nm every `step`, open and plotted.
    private func openSpectrum(in state: AppState, from first: Double, every step: Double) async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("layout-\(UUID().uuidString).csv")
        var text = "wavelength [nm],flux (Jy),err\n"
        for i in 0..<2000 { text += "\(first + Double(i) * step),\(1 + sin(Double(i) / 30)),0.05\n" }
        try Data(text.utf8).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        await state.specViewer.open(url)
        try await eventually("the spectrum to be plotted") { state.specViewer.plot != nil }
    }

    /// Spec Viewer with a spectrum open: its list, its plot and what was read
    /// all fit, in a short window too (plan 55 tier 1.2).
    func testSpecViewerWithASpectrumFits() async throws {
        let state = AppState()
        try await openSpectrum(in: state, from: 400, every: 0.1)
        state.currentMode = .specViewer
        for size in windows {
            laidOut(TermsForTests.agreed(removedAfter: self).environment(state), in: size) { host in
                XCTAssertEqual(controlsOutsideTheirPanes(host), [], "\(Int(size.width))×\(Int(size.height))")
                assertSplitsFit(in: host, size)
            }
        }
    }

    /// Plan 59 3.1, 3.5 (U6, U13): the Analyses pane was one scroll of some
    /// 2000 pt in 700; the toolbar's three rows were not grouped. At 900, 1162
    /// and 1400 pt wide — 878 pt tall, the review's window — and short, the
    /// pane and the two-row toolbar keep to their room. (Run in sight, read
    /// by accessibility: `SpecTargetSizeTests`.)
    func testTheAnalysesPaneAndTheToolbarKeepToTheirRoomAtEveryWidth() async throws {
        let state = AppState()
        try await openSpectrum(in: state, from: 600, every: 0.05)
        state.currentMode = .specViewer
        state.remoteAnalysis.detailPane = .analyses
        state.specViewer.display.band = 640...660
        state.analyses.inspector.chosen = SpectrumAnalyses.fitLineProfile.id
        for size in [CGSize(width: 900, height: 878), CGSize(width: 1162, height: 878), CGSize(width: 1400, height: 878),
                     CGSize(width: 900, height: 600)] {
            laidOut(TermsForTests.agreed(removedAfter: self).environment(state), in: size) { host in
                XCTAssertEqual(controlsOutsideTheirPanes(host), [], "\(Int(size.width))×\(Int(size.height))")
                assertSplitsFit(in: host, size)
            }
        }
    }

    /// Runs the run loop until `host`'s views have stood where they are for 0.3 s — a screen
    /// arriving moves them — and no longer than 5 s.
    private func settle(_ host: NSView) {
        var last: [CGRect] = [], still = 0
        let end = Date().addingTimeInterval(5)
        while still < 3, Date() < end {
            LaidOut.spin(0.1)
            host.layoutSubtreeIfNeeded()
            let now = LaidOut.views(NSView.self, in: host).map { $0.convert($0.bounds, to: host) }
            still = now == last ? still + 1 : 0
            last = now
        }
    }

    /// Signed in, a cube with a mark on its tab and an image drawn on the FITS Viewer's.
    private func withBothViewersInUse() async throws -> AppState {
        let state = AppState()
        state.auth.apply(username: "qa-person", userInfo: nil)
        state.storageSync.signedOut()
        try await cubeWithAMark(in: state)
        openImage(in: state.fitsTabHost.addTab())
        return state
    }

    private func openImage(in tab: FITSViewerModel) {
        FITSTestFixtures.loadRamp(into: tab, path: "/tmp/layout.fits")
        tab.renderedImage = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.makeImage()
    }

    /// A real cube on its tab, with a mark on it, as a person has one.
    private func cubeWithAMark(in state: AppState) async throws {
        let url = try FITSTestFixtures.writeCube()
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        await state.cubeViewer.open(url: url)
        let target = try XCTUnwrap(state.cubeViewer.markTarget)
        try state.marks.add(Mark(id: "m1", kind: .circle, anchor: .init(space: .data, x: 1, y: 0.5, z: 2),
                                 extent: .square(1), author: .user, createdAt: Date()), to: target)
    }

    /// The Cube Viewer's panel, at the narrowest, ideal and widest its split
    /// allows, with a cube and a mark, in both modes, keeps to its width. The
    /// person's screenshot (2026-10-15): "nsions", "inear", "kground" — cut at
    /// both edges by a five-segment Stretch picker and a Marks row wider than
    /// it. The layout tests asked heights, never widths.
    func testTheCubePanelKeepsToItsWidth() async throws {
        let state = AppState()
        try await cubeWithAMark(in: state)
        for mode in [CubeViewMode.slice, .volume] {
            state.cubeViewer.viewMode = mode
            for width in [240.0, 270.0, 340.0] {
                let panel = CubeRenderControlsView(model: state.cubeViewer, marks: state.cubeMarkEditor, markCommands: nil)
                laidOut(panel.frame(width: width), in: CGSize(width: width, height: 1200)) { host in
                    XCTAssertEqual(controlsOutside(host), [], "\(mode) at \(Int(width)) points: wider than the panel")
                }
            }
        }
    }

    /// The FITS Viewer's panel, from its narrowest to its widest, keeps to its width.
    func testTheFITSPanelKeepsToItsWidth() {
        let state = AppState()
        let tab = state.fitsTabHost.addTab()
        FITSTestFixtures.loadRamp(into: tab, path: "/tmp/panel.fits")
        for width in [220.0, 270.0, 320.0] {
            let panel = FITSRenderControlsView(model: tab, marks: state.marks, canvas: state.fitsMarkEditor)
            laidOut(panel.frame(width: width), in: CGSize(width: width, height: 1400)) { host in
                XCTAssertEqual(controlsOutside(host), [], "at \(Int(width)) points: wider than the panel")
            }
        }
    }

    /// Open, Header, Bookmarks and Marks keep their words at every width the panel can have, in both
    /// languages: "Bookmarks" was "Book…" at 293 points (QA 100, 100-3). Read as an assistant reads
    /// them: SwiftUI draws them, so no AppKit control says it is squeezed.
    func testTheFITSPanelsButtonsKeepTheirWords() async throws {
        try await AXReadable.require()
        for (language, bookmarks) in [("en", "Bookmarks"), ("fr", "Signets")] {
            func buttons(in room: CGFloat) async throws -> [String: CGRect] {
                let view = FITSPanelButtons(showHeader: .constant(false), showBookmarks: .constant(false),
                                            showMarks: .constant(false), open: {})
                let window = ShownWindow.open(view.environment(\.locale, Locale(identifier: language))
                    .frame(width: room).uiWindowPlace(.main), size: CGSize(width: room, height: 200))
                defer { ShownWindow.close(window) }
                let source = AXElementSource(screenName: { _, _, _ in "fits" })
                await source.ready()
                let (_, elements) = try await ShownWindow.settled(window, by: source, "the four buttons") {
                    $0.filter { $0.kind == .button && $0.name != nil }.count == 4
                }
                return Dictionary(uniqueKeysWithValues: elements.filter { $0.kind == .button }.map { ($0.name ?? "", $0.frame) })
            }
            let whole = try await buttons(in: 700)
            XCTAssertNotNil(whole[bookmarks], "\(whole.keys)")
            for room in [220.0, 260, 293, 320] {
                let now = try await buttons(in: room)
                for (name, frame) in now {
                    XCTAssertGreaterThanOrEqual(frame.width, (whole[name]?.width ?? .infinity) - 1, "\(name), in \(Int(room)) points")
                }
                let all = now.values.reduce(CGRect.null) { $0.union($1) }
                XCTAssertLessThanOrEqual(all.width, room - 15, "\(language): inside the panel's \(Int(room)) points")
            }
        }
    }

    /// The bar under the image says every value whole, on as many lines as the window's width asks, and
    /// neither the pointer nor a crosshair changes its height: in a 720-point window a crosshair's place
    /// ran down it one character a line, and the bar was 320 points tall (the person, 2026-12-27).
    func testTheBarUnderTheImageKeepsItsHeight() {
        let tab = FITSViewerModel()
        FITSTestFixtures.loadRamp(into: tab, wcsCards: [
            ("CTYPE1", "RA---TAN"), ("CTYPE2", "DEC--TAN"), ("CRVAL1", "332.8"), ("CRVAL2", "-3.7"),
            ("CRPIX1", "50"), ("CRPIX2", "50"), ("CDELT1", "-0.0001"), ("CDELT2", "0.0001"),
        ], path: "/tmp/bar.fits")
        XCTAssertNotNil(tab.wcs)
        func height(_ width: CGFloat, _ language: String) -> CGFloat {
            let bar = FITSCoordinateBar(model: tab).environment(\.locale, Locale(identifier: language))
            return NSHostingView(rootView: bar.frame(width: width)).fittingSize.height
        }
        let place = ("22h11m27.05s", "-03°43'51.1\"", "-1.235e-05")
        for language in ["en", "fr"] {
            // 400: the image's least width, in the narrowest window beside the widest panel.
            for width in stride(from: 400.0, through: 1000, by: 50) {
                (tab.cursorRA, tab.cursorDec, tab.cursorPixelValue) = ("", "", "")
                (tab.crosshairRA, tab.crosshairDec, tab.crosshairValue) = ("", "", "")
                let idle = height(width, language)
                XCTAssertLessThanOrEqual(idle, 70, "three lines at most, at \(Int(width)) in \(language)")
                (tab.cursorRA, tab.cursorDec, tab.cursorPixelValue) = place
                XCTAssertEqual(height(width, language), idle, accuracy: 0.5, "the pointer over the image, at \(Int(width)) in \(language)")
                (tab.crosshairRA, tab.crosshairDec, tab.crosshairValue) = place
                XCTAssertEqual(height(width, language), idle, accuracy: 0.5, "a crosshair placed, at \(Int(width)) in \(language)")
            }
        }
    }

    /// Both viewers, in a window of the person's size and a smaller one: the
    /// side panel keeps every control inside its pane, on first showing and
    /// after a trip to another screen and back — the person's steps
    /// (2026-10-16): to Storage and back, and the Cube Viewer's panel spilled.
    func testTheViewersPanelsStayInTheirPanesAfterAScreenAndBack() async throws {
        let state = try await withBothViewersInUse()
        for viewer in [AppMode.cubeViewer, .fitsViewer] {
            for size in [CGSize(width: 1178, height: 685), CGSize(width: 900, height: 600)] {
                state.currentMode = viewer
                laidOut(TermsForTests.agreed(removedAfter: self).environment(state), in: size) { host in
                    XCTAssertFalse(splitViews(in: host).isEmpty, "\(viewer): its panel is there")
                    XCTAssertEqual(controlsOutsideTheirPanes(host), [], "\(viewer) at \(Int(size.width)): on first showing")
                    state.navigateTo(.storage)
                    settle(host)
                    state.navigateTo(viewer)
                    settle(host)
                    XCTAssertEqual(controlsOutsideTheirPanes(host), [], "\(viewer) at \(Int(size.width)): after Storage and back")
                }
            }
        }
    }

    /// Every screen, with a cube and a FITS file open and signed in: what its
    /// panes hold stays inside them, on first showing and after another
    /// screen and back — the trip that spilled the Cube Viewer's panel
    /// (2026-10-16) while its first showing fitted.
    func testEveryScreensPanesHoldTheirControlsAfterAnotherScreenAndBack() async throws {
        let state = try await withBothViewersInUse()
        for mode in AppMode.allCases {
            state.currentMode = mode
            let elsewhere: AppMode = mode == .landing ? .storage : .landing
            laidOut(TermsForTests.agreed(removedAfter: self).environment(state), in: CGSize(width: 1178, height: 685)) { host in
                XCTAssertEqual(controlsOutsideTheirPanes(host), [], "\(mode): on first showing")
                state.navigateTo(elsewhere)
                settle(host)
                state.navigateTo(mode)
                settle(host)
                XCTAssertEqual(controlsOutsideTheirPanes(host), [], "\(mode): after \(elsewhere) and back")
            }
        }
    }

    func testWithNoCubeOpenTheCubeViewerFits() {
        let state = AppState()
        for size in windows {
            laidOut(CubeViewerRootView().environment(state), in: size) { host in
                XCTAssertLessThanOrEqual(host.fittingSize.height, size.height, "taller than a \(Int(size.height))-point window")
                assertSplitsFit(in: host, size)
            }
        }
    }

    // MARK: - Every screen (plan 38's tests)

    /// Every screen, signed in where it needs it, fits a short window: no
    /// split view's panes taller than their room, nothing pushed out.
    func testEveryScreenFitsAShortWindow() {
        for mode in AppMode.allCases {
            let state = AppState()
            if mode.requiresAuthentication { state.auth.apply(username: "qa-person", userInfo: nil) }
            state.currentMode = mode
            for size in [CGSize(width: 900, height: 420)] {
                // What the screen takes when offered the window: more is pushed out of it.
                // (fittingSize is the ideal size: a scroll view's whole content.)
                let taken = NSHostingController(rootView: TermsForTests.agreed(removedAfter: self).environment(state)).sizeThatFits(in: size)
                XCTAssertLessThanOrEqual(taken.height, size.height + 0.5, "\(mode): taller than a \(Int(size.height))-point window")
                laidOut(TermsForTests.agreed(removedAfter: self).environment(state), in: size) { host in
                    assertSplitsFit(in: host, size, "\(mode):")
                }
            }
        }
    }

    /// Every screen keeps to Verbinal's own toolbar: none brings the window a
    /// native one. Workflows' NavigationSplitView did, and this macOS lays a
    /// native toolbar over the screen — the workflow's title blurred under
    /// it, the sidebar's heading cut (the person, 2026-10-15). Sizes and
    /// names never showed it; the window's toolbar does.
    func testNoScreenBringsTheWindowAToolbarOfItsOwn() {
        for mode in AppMode.allCases {
            let state = AppState()
            if mode.requiresAuthentication { state.auth.apply(username: "qa-person", userInfo: nil) }
            state.currentMode = mode
            laidOut(TermsForTests.agreed(removedAfter: self).environment(state), in: CGSize(width: 1200, height: 700)) { host in
                let items = host.window?.toolbar?.items.map(\.itemIdentifier.rawValue) ?? []
                XCTAssertNil(host.window?.toolbar, "\(mode) gives the window a native toolbar: \(items)")
            }
        }
    }

    func testAFITSTabWhoseOpenFailedFitsAndShowsNoControls() {
        let state = AppState()
        let tab = state.fitsTabHost.addTab()
        tab.document.send(.begin)
        tab.document.send(.failed(Problem(.other, "not a FITS file")))
        for size in windows {
            laidOut(FITSViewerRootView().environment(state), in: size) { host in
                XCTAssertTrue(splitViews(in: host).isEmpty, "no controls beside a failed open")
                XCTAssertLessThanOrEqual(NSHostingController(rootView: FITSViewerRootView().environment(state)).sizeThatFits(in: size).height,
                                         size.height + 0.5)
            }
        }
    }
}


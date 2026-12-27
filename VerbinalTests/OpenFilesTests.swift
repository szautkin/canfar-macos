// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// Plan 99: one way to keep open files, name them, and close them.
@MainActor
final class OpenFilesTests: XCTestCase {

    // MARK: - What the tabs are called

    private func names(_ paths: String?...) -> [String] {
        TabNames.names(of: paths.map { $0.map { URL(fileURLWithPath: $0) } })
    }

    func testATabIsCalledByItsFile() {
        XCTAssertEqual(names("/data/m31.fits", nil, "/data/m33.fits"), ["m31.fits", "Untitled", "m33.fits"])
    }

    func testTwoFilesOfOneNameSayTheirFolder() {
        XCTAssertEqual(names("/data/night1/image.fits", "/data/m31.fits", "/data/night2/image.fits"),
                       ["image.fits — night1", "m31.fits", "image.fits — night2"])
        XCTAssertEqual(names("/data/night1/raw/image.fits", "/data/night2/raw/image.fits"),
                       ["image.fits — night1", "image.fits — night2"], "the folder that differs, not the one they share")
        XCTAssertEqual(names("/a/x/image.fits", "/a/y/image.fits", "/b/x/image.fits"),
                       ["image.fits — /a/x", "image.fits — y", "image.fits — b"])
        XCTAssertEqual(names("/data/image.fits", "/data/image.fits"), ["image.fits", "image.fits"],
                       "one file, failed once and opened again")
    }

    /// Opened from Storage, a file is a copy in a temporary folder of its own: the
    /// tab says where the person's file is, never the copy's folder (QA 100, T13).
    func testAFileFromStorageSaysItsFolderThere() {
        func copy(_ path: String) -> String {
            let copy = "/tmp/verbinal-download-\(UUID().uuidString)/\((path as NSString).lastPathComponent)"
            FileOrigins.shared.noteFromStorage(URL(fileURLWithPath: copy), path: path)
            return copy
        }
        XCTAssertEqual(names(copy("night1/image.fits"), copy("night2/image.fits")),
                       ["image.fits — night1", "image.fits — night2"])
        let storage = String(localized: "Storage")
        XCTAssertEqual(names(copy("image.fits"), copy("night1/image.fits")),
                       ["image.fits — \(storage)", "image.fits — night1"], "one at the top of Storage")
        XCTAssertEqual(names(copy("night1/image.fits"), "/data/night1/image.fits"),
                       ["image.fits — \(storage)", "image.fits — data"], "one in Storage, one on the Mac")
        XCTAssertEqual(names(copy("night1/image.fits")), ["image.fits"])
        // What the tab says when the pointer rests on it.
        XCTAssertEqual(FileOrigins.shared.place(of: URL(fileURLWithPath: copy("/night1/image.fits"))), "\(storage)/night1/image.fits")
        XCTAssertEqual(FileOrigins.shared.place(of: URL(fileURLWithPath: "/data/night1/image.fits")), "/data/night1/image.fits")
    }

    // MARK: - Opening and closing

    func testClosingATabGoesBackToTheOneUsedLast() async throws {
        let host = FITSTabHostModel()
        let tabs = (0..<4).map { _ in host.addTab() }
        host.show(tabs[0])
        host.show(tabs[2])
        host.closeTab(tabs[1])
        XCTAssertTrue(host.activeTab === tabs[2], "one closed elsewhere changes nothing")
        host.closeActiveTab()
        XCTAssertTrue(host.activeTab === tabs[0], "not the neighbour")
        host.closeActiveTab()
        XCTAssertTrue(host.activeTab === tabs[3])
    }

    func testNewTabGoesToTheEmptyOneThereIs() {
        let host = FITSTabHostModel()
        host.newTab()
        let empty = host.activeTab
        FITSTestFixtures.loadRamp(into: host.addTab())
        host.newTab()
        XCTAssertTrue(host.activeTab === empty)
        XCTAssertEqual(host.tabCount, 2)
    }

    // The person, 2026-12-24: New Tab, then a file, and "Untitled" stood beside it for as long as it loaded.

    private func aFileOpensInTheEmptyTab<Host: ViewerTabHosting>(_ host: Host, _ urls: [URL]) async {
        await host.openFile(url: urls[0])
        host.newTab()
        let empty = host.tabs[host.activeTabIndex]
        XCTAssertTrue(empty.isBlank)
        let opened = await host.openFile(url: urls[1])
        XCTAssertTrue(opened === empty, "in it, so no other tab was ever there")
        XCTAssertEqual(host.tabPaths, [urls[0].path, urls[1].path])

        // An empty tab behind another file takes it too, and comes to the front.
        host.newTab()
        let behind = host.tabs[host.activeTabIndex]
        host.activeTabIndex = 0
        await host.openFiles([urls[2], urls[3]])
        XCTAssertTrue(host.tabs[2] === behind)
        XCTAssertEqual(host.tabPaths, urls.map(\.path), "the first in the empty tab, the next in its own")
        XCTAssertEqual(host.activeTabIndex, 3)
    }

    func testAFileOpensInTheEmptyTab() async throws {
        let images = try (0..<4).map { _ in try FITSTestFixtures.writeImage() }
        let cubes = try (0..<4).map { _ in try FITSTestFixtures.writeCube() }
        defer { for url in images + cubes { try? FileManager.default.removeItem(at: url) } }
        await aFileOpensInTheEmptyTab(FITSTabHostModel(), images)
        await aFileOpensInTheEmptyTab(CubeTabHostModel(), cubes)
    }

    /// Two at the same moment: the second does not take the tab of the first.
    func testTwoFilesOpenedAtOnceHaveATabEach() async throws {
        let host = FITSTabHostModel()
        host.newTab()
        let urls = try (0..<2).map { _ in try FITSTestFixtures.writeImage() }
        defer { for url in urls { try? FileManager.default.removeItem(at: url) } }
        let opens = urls.map { url in Task { await host.openFile(url: url) } }
        for open in opens { _ = await open.value }
        XCTAssertEqual(host.tabPaths.sorted(), urls.map(\.path).sorted())
        XCTAssertTrue(host.tabs.allSatisfy(\.isLoaded))
    }

    /// The person's file that will not open says so in the tab that was empty; an assistant's leaves it empty again.
    private func aFailedFileLeavesNoTabBesideIt<Host: ViewerTabHosting>(_ host: Host, good: URL, bad: URL) async {
        await host.openFile(url: good)
        host.newTab()
        let empty = host.tabs[host.activeTabIndex]

        let told = await host.openFileDiscardingFailure(url: bad)
        XCTAssertNotNil(told)
        XCTAssertEqual(host.tabs.count, 2)
        XCTAssertTrue(empty.isBlank, "empty, as the person left it")
        XCTAssertNil(empty.document.state.problem)
        XCTAssertTrue(host.tabs[host.activeTabIndex] === empty)

        host.activeTabIndex = 0
        _ = await host.openFileDiscardingFailure(url: bad)
        XCTAssertEqual(host.activeTabIndex, 0, "back to the file they were on")
        XCTAssertTrue(empty.isBlank)

        await host.openFile(url: bad)
        XCTAssertEqual(host.tabPaths, [good.path, bad.path])
        XCTAssertNotNil(empty.document.state.problem, "the person's own: why, with Retry")

        host.newTab()
        let next = host.tabs[host.activeTabIndex]
        XCTAssertFalse(next === empty, "a tab that failed is not an empty one")
    }

    func testAFailedFileLeavesNoTabBesideIt() async throws {
        let image = try FITSTestFixtures.writeImage(), cube = try FITSTestFixtures.writeCube(), bad = try FITSTestFixtures.writeNonFITSFile()
        defer { for url in [image, cube, bad] { try? FileManager.default.removeItem(at: url) } }
        await aFailedFileLeavesNoTabBesideIt(FITSTabHostModel(), good: image, bad: bad)
        await aFailedFileLeavesNoTabBesideIt(CubeTabHostModel(), good: cube, bad: bad)
    }

    /// Emptied, a FITS tab holds nothing of its file.
    func testAnEmptiedImageTabHoldsNothing() async throws {
        let url = try FITSTestFixtures.writeImage()
        defer { try? FileManager.default.removeItem(at: url) }
        let tab = FITSTabHostModel().addTab()
        await tab.open(url: url)
        tab.close()
        XCTAssertTrue(tab.isBlank)
        XCTAssertTrue(tab.pixels.isEmpty)
        XCTAssertNil(tab.renderedImage)
        XCTAssertNil(tab.file)
        XCTAssertEqual(tab.document.state, .empty)
        await tab.open(url: url)
        XCTAssertTrue(tab.isLoaded, "and opens again")
    }

    /// Several dropped, or chosen at once: each has its tab, one open already
    /// comes to the front, and one that will not open stops nothing.
    func testSeveralFilesOpenEachInATab() async throws {
        let host = CubeTabHostModel()
        let first = try FITSTestFixtures.writeCube(), bad = try FITSTestFixtures.writeNonFITSFile(), last = try FITSTestFixtures.writeCube()
        defer { for url in [first, bad, last] { try? FileManager.default.removeItem(at: url) } }
        await host.openFiles([first, bad, last])
        XCTAssertEqual(host.tabPaths, [first, bad, last].map(\.path))
        XCTAssertEqual(host.activeTab.fileURL, last)
        XCTAssertNotNil(host.tabs[1].document.state.problem, "its error stays in sight")
        await host.openFiles([first])
        XCTAssertEqual(host.tabs.count, 3)
        XCTAssertEqual(host.activeTab.fileURL, first)
    }

    /// Only the tab in front draws, whichever closes.
    func testOnlyTheCubeInFrontIsShown() async throws {
        let host = CubeTabHostModel()
        let urls = try (0..<3).map { _ in try FITSTestFixtures.writeCube() }
        defer { for url in urls { try? FileManager.default.removeItem(at: url) } }
        await host.openFiles(urls)
        XCTAssertEqual(host.tabs.map(\.isHidden), [true, true, false])
        let closed = host.tabs[2]
        closed.autoOrbit = true
        host.closeActiveTab()
        XCTAssertFalse(closed.autoOrbit, "a closed cube turns no more")
        XCTAssertEqual(host.tabs.map(\.isHidden), [true, false])
    }

    func testClosingASpectrumGoesBackToTheOneShownLast() async throws {
        let folder = try temporaryFolder("plan99")
        let model = SpecViewerModel(recentFiles: RecentFiles(key: "spec", defaults: try temporaryDefaults("plan99")), identity: { $0.path })
        var ids: [UUID] = []
        for name in ["a", "b", "c"] {
            let source = await model.open(try SpecFixtures.writeThreePoints("\(name).csv", in: folder))
            ids.append(try XCTUnwrap(source).id)
        }
        model.selectedID = ids[0]
        model.selectedID = ids[1]
        model.close(ids[1])
        XCTAssertEqual(model.selectedID, ids[0], "not the last of the list")
        model.showNeighbour(-1)
        XCTAssertEqual(model.selectedID, ids[2], "round the list")
        model.closeFront()
        model.closeFront()
        XCTAssertTrue(model.isEmpty)
        XCTAssertNil(model.closeTitle, "with none open ⌘W is the window's")
    }

    /// What each tab shows, an assistant reads.
    func testAnAssistantReadsEachTabsState() async throws {
        let state = AppState()
        let good = try FITSTestFixtures.writeImage(), bad = try FITSTestFixtures.writeNonFITSFile()
        defer { for url in [good, bad] { try? FileManager.default.removeItem(at: url) } }
        await state.fitsTabHost.openFiles([good, bad])
        state.fitsTabHost.newTab()
        let tool = state.makeListOpenTabsTool()
        let told = await tool.snapshot()
        XCTAssertEqual(told.fitsTabs.map(\.state), ["open", "failed", "empty"])
        XCTAssertEqual(told.fitsTabs.map(\.isActive), [false, false, true])
        XCTAssertEqual(told.fitsTabs[1].problem, state.fitsTabHost.tabs[1].document.state.problem?.message)
        XCTAssertNotNil(told.fitsTabs[1].problem)
        XCTAssertNil(told.fitsTabs[0].problem)
        XCTAssertEqual(told.cubeTabs.map(\.state), ["empty"])
    }

    // MARK: - ⌘W

    static func keys(_ item: NSMenuItem) -> String {
        let marks: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return marks.filter { item.keyEquivalentModifierMask.contains($0.0) }.map(\.1).joined()
            + item.keyEquivalent.replacingOccurrences(of: "\t", with: "⇥")
    }

    private func window(_ place: PointableID.Window?) -> NSWindow {
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 80, height: 60), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        if let place { UIWindowPlaces.shared.set(place, for: window) }
        return window
    }

    func testCommandWClosesTheTabOnlyInTheMainWindow() {
        let host = FITSTabHostModel()
        host.addTab(); host.addTab()
        var windowsClosed = 0
        for other in [window(.settings), window(nil), nil] {
            CloseItems.close(host, in: other) { windowsClosed += 1 }
        }
        XCTAssertEqual([windowsClosed, host.tabCount], [3, 2], "Settings, a dialog, no window: never a tab behind them")
        let main = window(.main)
        CloseItems.close(host, in: main) { windowsClosed += 1 }
        CloseItems.close(host, in: main) { windowsClosed += 1 }
        XCTAssertEqual([windowsClosed, host.tabCount], [3, 0])
        CloseItems.close(host, in: main) { windowsClosed += 1 }
        XCTAssertEqual(windowsClosed, 4, "no tab left: the window")
        CloseItems.close(CubeTabHostModel(), in: main) { windowsClosed += 1 }
        XCTAssertEqual(windowsClosed, 5, "the Cube Viewer's empty tab is nothing to close")
    }

    func testTheMenuNamesWhatCommandWCloses() async throws {
        func items(_ files: (any OpenFilesList)?) -> [String] {
            let menu = NSHostingMenu(rootView: CloseItems(files: files))
            menu.update()
            return menu.items.map { "\($0.title) \(Self.keys($0))" }
        }
        let host = FITSTabHostModel()
        XCTAssertEqual(items(nil), ["Close ⌘w", "Close All ⌥⌘w"])
        XCTAssertEqual(items(host), ["Close ⌘w", "Close All ⌥⌘w"])
        host.addTab()
        XCTAssertEqual(items(host), ["Close Tab ⌘w", "Close Window ⇧⌘w", "Close All ⌥⌘w"])
    }

    /// Each viewer's files, and no project's.
    func testTheMenuActsOnTheScreenShowing() {
        let state = AppState()
        for mode in AppMode.allCases {
            state.currentMode = mode
            switch mode {
            case .fitsViewer: XCTAssertTrue(state.openFiles === state.fitsTabHost)
            case .cubeViewer: XCTAssertTrue(state.openFiles === state.cubeTabHost)
            case .specViewer: XCTAssertTrue(state.openFiles === state.specViewer)
            default: XCTAssertNil(state.openFiles, "\(mode)")
            }
        }
    }
}

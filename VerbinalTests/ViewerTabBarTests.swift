// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// The tab bar in a window of its own (plan 99): the tab in front is always in sight.
@MainActor
final class ViewerTabBarTests: XCTestCase {
    private let size = CGSize(width: 900, height: 700)

    private func open(_ view: some View, _ state: AppState) async -> (NSWindow, AXElementSource) {
        let window = ShownWindow.open(view.environment(state).frame(minWidth: 400, maxWidth: .infinity, minHeight: 400, maxHeight: .infinity)
            .uiWindowPlace(.main), size: size)
        let source = AXElementSource(screenName: { _, _, _ in "viewer" })
        await source.ready()
        return (window, source)
    }

    /// `count` images open, of long names.
    private func images(_ count: Int) -> AppState {
        let state = AppState()
        for index in 0..<count {
            FITSTestFixtures.loadRamp(into: state.fitsTabHost.addTab(),
                                      path: "/tmp/jw06882-o043_t047_niriss_clearp-f356w_\(index)_i2d.fits")
        }
        return state
    }

    private func tabs(_ elements: [UIElement]) -> [UIElement] { elements.filter { $0.kind == .tab } }

    private func whole(_ element: UIElement?) -> Bool {
        guard let element, element.inSight else { return false }
        return element.visible.width >= element.frame.width - 1
    }

    func testTheTabInFrontIsAlwaysInSight() async throws {
        try await AXReadable.require()
        let state = images(12)
        let host = state.fitsTabHost
        let (window, source) = await open(FITSViewerRootView(), state)
        defer { ShownWindow.close(window) }
        func front(_ elements: [UIElement]) -> UIElement? {
            tabs(elements).first { $0.name == host.tabNames[host.activeTabIndex] }
        }
        var (_, elements) = try await ShownWindow.settled(window, by: source, "the last tab in sight") { self.whole(front($0)) }
        XCTAssertFalse(whole(tabs(elements).first), "they do not all fit")
        XCTAssertTrue(elements.contains { $0.name == "All open files" }, "so a menu lists them all")
        for index in [0, 6, 11, 3] {
            host.activeTabIndex = index
            (_, elements) = try await ShownWindow.settled(window, by: source, "tab \(index) in sight") { self.whole(front($0)) }
        }
        window.setContentSize(CGSize(width: 520, height: 700))
        _ = try await ShownWindow.settled(window, by: source, "the tab in front in a narrower window") { self.whole(front($0)) }
        host.closeActiveTab()
        _ = try await ShownWindow.settled(window, by: source, "the tab that came back in sight") { self.whole(front($0)) }
    }

    func testFewTabsNeedNoList() async throws {
        try await AXReadable.require()
        let state = images(2)
        let (window, source) = await open(FITSViewerRootView(), state)
        defer { ShownWindow.close(window) }
        let (_, elements) = try await ShownWindow.settled(window, by: source, "both tabs") { self.tabs($0).count == 2 }
        XCTAssertEqual(tabs(elements).map(\.name), state.fitsTabHost.tabNames, "\(elements.compactMap(\.name))")
        XCTAssertTrue(tabs(elements).allSatisfy(whole))
        XCTAssertLessThanOrEqual(tabs(elements).map(\.frame.width).max() ?? 0, 250, "a long name is cut")
        XCTAssertFalse(elements.contains { $0.name == "All open files" })
        XCTAssertTrue(elements.contains { $0.name == "New tab" })
    }

    /// Both viewers say it, and the manual: "Drag a FITS file onto the viewer". The FITS Viewer took none.
    func testBothViewersTakeDroppedFiles() async throws {
        let state = AppState()
        for (name, view, urls, paths) in [
            ("FITS", AnyView(FITSViewerRootView()), try (0..<2).map { _ in try FITSTestFixtures.writeImage() }, { state.fitsTabHost.tabPaths }),
            ("Cube", AnyView(CubeViewerRootView()), try (0..<2).map { _ in try FITSTestFixtures.writeCube() }, { state.cubeTabHost.tabPaths }),
        ] as [(String, AnyView, [URL], () -> [String])] {
            defer { for url in urls { try? FileManager.default.removeItem(at: url) } }
            let (window, _) = await open(view, state)
            defer { ShownWindow.close(window) }
            func taker(_ view: NSView) -> NSView? {
                if !view.registeredDraggedTypes.isEmpty { return view }
                return view.subviews.lazy.compactMap(taker).first
            }
            var target: NSView?
            try await eventually("the \(name) Viewer to take files") {
                target = window.contentView.flatMap(taker)
                return target != nil
            }
            let drag = DraggedFiles(urls, over: window)
            let view = try XCTUnwrap(target)
            XCTAssertEqual(view.draggingEntered(drag), .copy, name)
            _ = view.draggingUpdated(drag)
            XCTAssertTrue(view.prepareForDragOperation(drag) && view.performDragOperation(drag), name)
            view.concludeDragOperation(drag)
            // In whichever order SwiftUI reads them.
            try await eventually("the \(name) Viewer to open both: \(paths())") { paths().sorted() == urls.map(\.path).sorted() }
        }
    }

    /// A window that has the keys when the test says, whichever app the person is in.
    private final class KeyedWindow: NSWindow {
        var hasKeys = false
        override var isKeyWindow: Bool { hasKeys }
    }

    /// The menu goes by the window with the keys, one that says which it is only after it has them too.
    func testTheMenuKnowsWhichWindowHasTheKeys() {
        let places = UIWindowPlaces(), front = FrontWindow(places: places)
        func window() -> KeyedWindow {
            KeyedWindow(contentRect: .init(x: 0, y: 0, width: 80, height: 60), styleMask: [.titled], backing: .buffered, defer: true)
        }
        let main = window(), settings = window(), dialog = window()
        func giveKeys(to window: KeyedWindow) {
            for each in [main, settings, dialog] { each.hasKeys = each === window }
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        }
        giveKeys(to: main)
        XCTAssertFalse(front.isMain, "it has not said")
        places.set(.main, for: main)
        XCTAssertTrue(front.isMain)
        places.set(.settings, for: settings)
        XCTAssertTrue(front.isMain, "a window without the keys changes nothing")
        giveKeys(to: settings)
        XCTAssertFalse(front.isMain)
        giveKeys(to: main)
        XCTAssertTrue(front.isMain)
        giveKeys(to: dialog)
        XCTAssertFalse(front.isMain)
    }

    /// The app's own menus: each item once, with its key, and macOS's still there.
    func testTheMenus() throws {
        func items(_ menu: String) throws -> [String] {
            let found = try XCTUnwrap(NSApp.mainMenu?.items.first { $0.title == menu }?.submenu, menu)
            found.update()
            return found.items.filter { !$0.isSeparatorItem }.map { "\($0.title) \(OpenFilesTests.keys($0))" }
        }
        let file = try items("File")
        XCTAssertEqual(Array(file.dropFirst()), ["New Tab ⌘t", "Close ⌘w", "Close All ⌥⌘w", "Export All… ⇧⌘e"], "\(file)")
        let window = try items("Window")
        for item in ["Minimize ⌘m", "Show Previous File ⌃⇧⇥", "Show Next File ⌃⇥"] { XCTAssertTrue(window.contains(item), "\(item): \(window)") }
        XCTAssertFalse(window.contains { $0.contains("Tab ") }, "no tabs of macOS's: \(window)")
    }

    /// ← → Space V R work on the cube shown, with no click on it first: opened, and gone to from another.
    func testTheCubesKeysWorkAsItComesToTheFront() async throws {
        let state = AppState()
        let host = state.cubeTabHost
        let urls = try (0..<2).map { _ in try FITSTestFixtures.writeCube() }
        defer { for url in urls { try? FileManager.default.removeItem(at: url) } }
        let (window, _) = await open(CubeViewerRootView(), state)
        defer { ShownWindow.close(window) }
        func pressRight() throws {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                window.sendEvent(try XCTUnwrap(NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [.function, .numericPad], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, characters: "\u{F703}", charactersIgnoringModifiers: "\u{F703}", isARepeat: false, keyCode: 124)))
            }
        }
        for step in ["opened", "opened second", "gone back to"] {
            switch step {
            case "opened": await host.openFile(url: urls[0])
            case "opened second": await host.openFile(url: urls[1])
            default: host.show(host.tabs[0])
            }
            let cube = host.activeTab
            try await Task.sleep(for: .milliseconds(600))
            let before = cube.channel
            try pressRight()
            try await Task.sleep(for: .milliseconds(200))
            XCTAssertEqual(cube.channel, before + 1, "\(step); the keys go to \(String(describing: window.firstResponder))")
        }
    }
}

/// Files dragged over the middle of a window, as the Finder's are.
private final class DraggedFiles: NSObject, NSDraggingInfo {
    let draggingDestinationWindow: NSWindow?
    let draggingLocation: NSPoint
    let draggingPasteboard = NSPasteboard(name: .init("plan99-\(UUID().uuidString)"))
    let draggingSourceOperationMask: NSDragOperation = [.copy, .generic]
    let draggingSequenceNumber = 1
    let draggingSource: Any? = nil
    var draggedImageLocation: NSPoint { draggingLocation }
    let draggedImage: NSImage? = nil
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop: Int
    let springLoadingHighlight: NSSpringLoadingHighlight = .none

    @MainActor
    init(_ urls: [URL], over window: NSWindow) {
        draggingDestinationWindow = window
        draggingLocation = NSPoint(x: window.frame.width / 2, y: window.frame.height / 2)
        numberOfValidItemsForDrop = urls.count
        super.init()
        draggingPasteboard.clearContents()
        draggingPasteboard.writeObjects(urls.map { $0 as NSURL })
    }

    deinit { draggingPasteboard.releaseGlobally() }

    func slideDraggedImage(to screenPoint: NSPoint) {}
    func resetSpringLoading() {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {
        var stop: ObjCBool = false
        for (index, url) in (draggingPasteboard.readObjects(forClasses: [NSURL.self]) ?? []).enumerated() where !stop.boolValue {
            guard let url = url as? NSURL else { continue }
            block(NSDraggingItem(pasteboardWriter: url), index, &stop)
        }
    }
}

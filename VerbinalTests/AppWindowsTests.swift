// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// Closing the main window takes the app's other windows with it.
@MainActor
final class AppWindowsTests: XCTestCase {

    private func window(_ place: PointableID.Window, in places: UIWindowPlaces, x: CGFloat) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: x, y: 200, width: 300, height: 200), styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Text(place.rawValue))
        window.orderFrontRegardless()
        places.set(place, for: window)
        return window
    }

    /// Only the last main window's close counts: another may still be open.
    func testTheLastMainWindowsCloseIsHeard() {
        let places = UIWindowPlaces()
        var heard = 0
        let watcher = AppWindows(places: places) { _ in heard += 1 }
        let first = window(.main, in: places, x: 100)
        let second = window(.main, in: places, x: 420)
        let settings = window(.settings, in: places, x: 740)
        defer { settings.close() }
        first.close()
        XCTAssertEqual(heard, 0, "another main window is still open")
        settings.orderFrontRegardless()
        second.close()
        XCTAssertEqual(heard, 1)
        _ = watcher
    }

    /// What goes: every other window of the app — Settings, a sheet left
    /// behind as its own window — every hint, and the sheets the app presents.
    func testEveryOtherWindowGoesWhenTheMainWindowCloses() {
        let state = AppState()
        let settings = window(.settings, in: .shared, x: 740)
        let leftBehind = window(.main, in: UIWindowPlaces(), x: 420)
        defer { [settings, leftBehind].forEach { $0.close() } }
        state.launchFormPresented = true
        state.activeSheet = .about
        _ = state.uiHints.show([UIHint(id: "a", set: "", style: .ring, title: nil, text: nil, number: nil,
                                       frame: .init(x: 0, y: 0, width: 20, height: 20), kind: .button,
                                       screen: "landing", window: 1)],
                               numbered: false, dim: false, seconds: nil, replace: true)
        state.mainWindowClosed()
        XCTAssertFalse(settings.isVisible)
        XCTAssertFalse(leftBehind.isVisible, "the launch form, left as its own window")
        XCTAssertTrue(state.uiHints.isEmpty)
        XCTAssertFalse(state.launchFormPresented, "it does not come back with the next main window")
        XCTAssertNil(state.activeSheet)
    }

    /// About ▸ Features… opened its sheet over Settings (QA 83; plan 84 D7):
    /// Settings closes, and the main window comes forward to show it.
    func testLeavingSettingsBringsTheMainWindowForward() {
        let places = UIWindowPlaces()
        let windows = AppWindows(places: places) { _ in }
        let main = window(.main, in: places, x: 100)
        let settings = window(.settings, in: places, x: 420)
        defer { main.close(); settings.close() }
        XCTAssertTrue(settings.isVisible)
        // Out of sight, and no main window showing: it must be asked to open.
        main.orderOut(nil)
        var opened = 0
        windows.openMain = { opened += 1; main.orderFrontRegardless() }
        windows.leaveSettings()
        XCTAssertFalse(settings.isVisible, "Settings closes")
        XCTAssertEqual(opened, 1, "the main window is brought back")
        XCTAssertTrue(main.isVisible, "the main window shows the sheet")
    }
    /// open_settings with the main window closed was heard by nothing.
    func testSettingsAskedWithNoMainWindowBringsItBackAndOpens() {
        let places = UIWindowPlaces()
        let windows = AppWindows(places: places) { _ in }
        var opened: [String] = []
        windows.openMain = { opened.append("main") }
        windows.openSettings = { opened.append("settings") }
        windows.openSettingsIfMainClosed()
        XCTAssertEqual(opened, ["main", "settings"])
        let main = window(.main, in: places, x: 100)
        defer { main.close() }
        windows.openSettingsIfMainClosed()
        XCTAssertEqual(opened.count, 2, "with a main window, the window itself opens Settings")
    }
}

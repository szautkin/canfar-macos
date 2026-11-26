// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// Settings opened on another display than the main window's (QA 83,
/// 83-H-4): it reopens where it last closed. As it opens it goes to the
/// main window's screen, centred on the window, inside the screen.
final class SettingsPlacementTests: XCTestCase {
    /// A laptop, and a display to its right.
    private let laptop = NSRect(x: 0, y: 0, width: 1470, height: 919)
    private let display = NSRect(x: 1470, y: 0, width: 2560, height: 1415)

    func testSettingsOnTheOtherDisplayComesToTheMainWindow() throws {
        let main = NSRect(x: 100, y: 100, width: 1200, height: 760)
        let settings = NSRect(x: 2200, y: 400, width: 700, height: 600)
        let placed = try XCTUnwrap(SettingsPlacement.frame(for: settings, mainWindow: main, screens: [laptop, display]))
        XCTAssertEqual(SettingsPlacement.screen(of: placed, in: [laptop, display]), laptop, "the main window's screen")
        XCTAssertEqual(placed.size, settings.size, "its size kept")
        XCTAssertEqual(placed.midX, main.midX, accuracy: 0.5, "centred on the main window")
        XCTAssertEqual(placed.midY, main.midY, accuracy: 0.5)
    }

    func testSettingsOnTheMainWindowsScreenStaysWhereItIs() {
        let main = NSRect(x: 1600, y: 200, width: 1200, height: 760)
        let settings = NSRect(x: 2600, y: 300, width: 700, height: 600)
        XCTAssertNil(SettingsPlacement.frame(for: settings, mainWindow: main, screens: [laptop, display]))
    }

    func testItStaysInsideTheScreen() throws {
        let main = NSRect(x: 0, y: 0, width: 500, height: 400)     // in the laptop's corner
        let settings = NSRect(x: 2000, y: 100, width: 700, height: 600)
        let placed = try XCTUnwrap(SettingsPlacement.frame(for: settings, mainWindow: main, screens: [laptop, display]))
        XCTAssertTrue(laptop.contains(placed), "\(placed) inside \(laptop)")
    }

    /// The flash: moved only once it showed, Settings first appeared at its
    /// kept frame on the other display. That frame is forgotten — at launch,
    /// and as Settings closes — so it opens where the window in front is.
    func testItsKeptFrameIsForgotten() {
        let key = "NSWindow Frame \(SettingsPlacement.autosaveName)"
        let kept = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(kept, forKey: key) }
        UserDefaults.standard.set("2000 300 900 508 1512 0 2560 1415 ", forKey: key)
        SettingsPlacement.forgetSavedFrame()
        XCTAssertNil(UserDefaults.standard.object(forKey: key))
    }

    func testNoMainWindowLeavesItAlone() {
        XCTAssertNil(SettingsPlacement.frame(for: NSRect(x: 2000, y: 100, width: 700, height: 600), mainWindow: nil,
                                             screens: [laptop, display]))
    }
}

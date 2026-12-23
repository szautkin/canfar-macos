// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// The tools that open files and pages outside the app: what they refuse.
@MainActor
final class FileOpenToolsTests: XCTestCase {
    /// Outside what was granted, the answer is that — not whether a file is there.
    func testAPathOutsideTheSandboxSaysNothingOfWhatIsThere() async {
        let state = AppState()
        do {
            _ = try await state.makeOpenLocalFileTool().open("/nowhere-\(UUID().uuidString)/a.fits", nil)
            XCTFail("opened")
        } catch ToolFailureReason.notReadable(let why) {
            XCTAssertTrue(why.contains("outside the app sandbox"), why)
        } catch {
            XCTFail("\(error)")
        }
    }

    func testOnlyAWebAddressReachesTheBrowser() {
        XCTAssertNotNil(AppState.browserURL("https://ws-uv.canfar.net/session/notebook/abc"))
        for address in ["file:///etc/passwd", "ssh://host/x", "vscode://open", "https:", "", "notebook"] {
            XCTAssertNil(AppState.browserURL(address), address)
        }
    }

    func testAFlexibleSessionTakesNoSize() {
        XCTAssertNotNil(SessionLaunchModel.contradiction(.init(type: "flexible", cores: 2)))
        XCTAssertNil(SessionLaunchModel.contradiction(.init(type: "fixed", cores: 2)))
        XCTAssertNil(SessionLaunchModel.contradiction(.init(type: "flexible")))
    }

    /// describe_app's brief names every screen navigate_to takes.
    func testTheBriefNamesEveryScreen() {
        for mode in AppMode.allCases {
            XCTAssertTrue(DescribeAppTool.brief.contains(mode.rawValue), mode.rawValue)
        }
    }
}

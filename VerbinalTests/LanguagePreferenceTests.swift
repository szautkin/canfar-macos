// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// Settings ▸ General ▸ Language: "Restart required" says only what a
/// relaunch would change. It said it after every launch in French — the
/// preference's didSet fired in `init` (QA 82, session H).
@MainActor
final class LanguagePreferenceTests: XCTestCase {
    private let keys = ["VerbinalPreferredLocale", "AppleLanguages"]
    private var kept: [String: Any] = [:]

    override func setUp() {
        super.setUp()
        for key in keys { kept[key] = UserDefaults.standard.object(forKey: key) }
    }

    override func tearDown() {
        for key in keys {
            if let value = kept[key] { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        super.tearDown()
    }

    func testALaunchInTheChosenLanguageNeedsNoRestart() {
        UserDefaults.standard.set("fr", forKey: "VerbinalPreferredLocale")
        let state = AppState()
        XCTAssertEqual(state.preferredLocaleIdentifier, "fr")
        XCTAssertFalse(state.languageChangePendingRelaunch, "launched in French: nothing to restart for")

        state.preferredLocaleIdentifier = "en"
        XCTAssertTrue(state.languageChangePendingRelaunch, "another language: a relaunch applies it")
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: "AppleLanguages"), ["en"], "written for the next launch")

        state.preferredLocaleIdentifier = "fr"
        XCTAssertFalse(state.languageChangePendingRelaunch, "chosen back: the launch's own language")
    }

    func testALaunchWithNoChoiceFollowsTheSystem() {
        UserDefaults.standard.removeObject(forKey: "VerbinalPreferredLocale")
        let state = AppState()
        XCTAssertEqual(state.preferredLocaleIdentifier, "system")
        XCTAssertFalse(state.languageChangePendingRelaunch)
        state.preferredLocaleIdentifier = "fr"
        XCTAssertTrue(state.languageChangePendingRelaunch)
    }
}

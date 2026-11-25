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

    /// QA 82 G6: words that read English on a French Mac — from each place it
    /// listed — have their French in the app as built.
    func testTheWordsG6FoundInEnglishHaveTheirFrench() throws {
        let path = try XCTUnwrap(Bundle.main.path(forResource: "fr", ofType: "lproj"), "the app has French")
        let french = try XCTUnwrap(Bundle(path: path))
        let keys = [
            "These selections are automatically applied whenever you open the Portal tab. They are stored per-user under Application Support.",
            "Popular", "Manifest cached", "Results (%lld)", "collapsed", "answered", "the batch job %@",
            "MCP server enabled", "No listener errors.", "Update Config", "Login (CADC AC)", "Archive & Data", "Resolved",
            "Foundational", "Find images by the packages they contain.", "Bridges connected: %lld, assistants: %lld",
        ]
        for key in keys {
            let said = french.localizedString(forKey: key, value: "\u{27C2}", table: "Localizable")
            XCTAssertNotEqual(said, "\u{27C2}", "no French for “\(key)”")
            XCTAssertNotEqual(said, key, "“\(key)” is English in French")
        }
        XCTAssertEqual(french.localizedString(forKey: "Filter", value: nil, table: "Localizable"), "Filtre", "a filter, not to filter")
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

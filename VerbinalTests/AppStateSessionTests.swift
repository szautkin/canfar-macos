// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// What a sign-in, a sign-out and a launch do to the app's state.
@MainActor
final class AppStateSessionTests: XCTestCase {
    func testSignInAskedFromAFreeScreenGoesWhereAsked() {
        let state = AppState()
        state.navigateTo(.search)
        state.navigateOrPromptLogin(.portal)
        state.updateAuthState(username: "alice", userInfo: nil)
        XCTAssertEqual(state.currentMode, .portal)
        XCTAssertNil(state.pendingModeAfterLogin)
    }

    func testTheSessionsEndClosesWhatWasOpenOverThePortal() {
        let state = AppState()
        state.updateAuthState(username: "alice", userInfo: nil)
        state.showImageDiscoverySheet = true
        state.preselectedDiscoveryImageID = "images.canfar.net/p/a:1"
        state.launchFormPresented = true
        state.launchFormRequest = AppState.LaunchFormRequest()
        state.tearDownAuthenticatedSessionResources()
        XCTAssertFalse(state.showImageDiscoverySheet)
        XCTAssertNil(state.preselectedDiscoveryImageID)
        XCTAssertFalse(state.launchFormPresented)
        XCTAssertNil(state.launchFormRequest)
        XCTAssertNil(state.prewarmTask)
    }

    func testAnUploadAskedSignedOutWritesNothing() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("signed-out-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        DownloadsFolder.chosen.withLock { $0 = folder }
        defer {
            DownloadsFolder.chosen.withLock { $0 = nil }
            try? FileManager.default.removeItem(at: folder)
        }
        do {
            try await AppState().runExport(["research"], includeFileCopies: false, uploadToVOSpace: true)
            XCTFail("no one is signed in")
        } catch {}
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    }

    func testAChangeNeverOpensALockedScreen() async {
        let state = AppState()
        await state.agentsService.navigator?(.portal)
        XCTAssertEqual(state.currentMode, .landing)
        await state.agentsService.navigator?(.search)
        XCTAssertEqual(state.currentMode, .search)
    }

    func testALaunchReadsTheLanguageWithoutWritingIt() throws {
        let suite = "language-\(UUID().uuidString)"
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.set("fr", forKey: "VerbinalPreferredLocale")
        let state = AppState(preferences: preferences)
        XCTAssertEqual(state.preferredLocaleIdentifier, "fr")
        XCTAssertNil(preferences.persistentDomain(forName: suite)?["AppleLanguages"], "the launch wrote it back")
        state.preferredLocaleIdentifier = "en"
        XCTAssertEqual(preferences.persistentDomain(forName: suite)?["AppleLanguages"] as? [String], ["en"])
    }

    func testASecretOfSpacesCannotBeSaved() {
        XCTAssertFalse(RegistryCredentialsSection.canSaveSecret("   \n", username: "me"))
        XCTAssertFalse(RegistryCredentialsSection.canSaveSecret("s3cret", username: "  "))
        XCTAssertTrue(RegistryCredentialsSection.canSaveSecret("s3cret", username: "me"))
    }

    func testTheWizardWaitsForAServerThatListens() {
        XCTAssertFalse(MCPSetupWizard.canAdvance(from: .enable, enabled: true, running: false))
        XCTAssertFalse(MCPSetupWizard.canAdvance(from: .enable, enabled: false, running: false))
        XCTAssertTrue(MCPSetupWizard.canAdvance(from: .enable, enabled: true, running: true))
        XCTAssertTrue(MCPSetupWizard.canAdvance(from: .configure, enabled: false, running: false))
    }
}

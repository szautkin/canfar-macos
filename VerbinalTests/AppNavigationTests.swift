// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

@MainActor
final class AppNavigationTests: XCTestCase {

    override func setUp() {
        super.setUp()
        KeychainStorage.clearToken()
    }

    override func tearDown() {
        KeychainStorage.clearToken()
        super.tearDown()
    }

    func testInitialModeIsLanding() {
        let state = AppState()
        XCTAssertEqual(state.currentMode, .landing)
    }

    func testNavigateToSwitchesMode() {
        let state = AppState()
        state.navigateTo(.search)
        XCTAssertEqual(state.currentMode, .search)
    }

    func testNavigateBackReturnsToLanding() {
        let state = AppState()
        state.navigateTo(.search)
        state.navigateBack()
        XCTAssertEqual(state.currentMode, .landing)
    }

    func testNavigateBackAtRootNoOp() {
        let state = AppState()
        state.navigateBack() // should not crash
        XCTAssertEqual(state.currentMode, .landing)
    }

    func testNavigateBackAlwaysGoesHome() {
        let state = AppState()
        state.navigateTo(.search)
        state.navigateTo(.research)
        state.navigateTo(.fitsViewer)
        XCTAssertEqual(state.currentMode, .fitsViewer)

        // navigateBack() always goes home, however deep the user went.
        state.navigateBack()
        XCTAssertEqual(state.currentMode, .landing)
    }

    /// The tab for `url` on `host`, once its open has run (plan 56: the
    /// app opens files itself; no screen takes a hand-off).
    private func tab<Host: ViewerTabHosting>(for url: URL, on host: Host) async -> Host.Document? {
        var found: Host.Document?
        do {
            try await eventually("the tab for \(url.lastPathComponent) to open") {
                let tab = host.tabs.first { $0.fileURL?.standardizedFileURL == url.standardizedFileURL }
                if let tab, !tab.document.state.isOpening { found = tab }
                return found != nil
            }
        } catch {
            XCTFail("\(error)")
        }
        return found
    }

    func testOpenInTheFITSViewerOpensItOnTheAppsHost() async throws {
        let state = AppState()
        let url = try FITSTestFixtures.writeImage()
        defer { try? FileManager.default.removeItem(at: url) }
        state.open(url, in: .astronomy(.fits))
        let opened = await tab(for: url, on: state.fitsTabHost)
        XCTAssertEqual(state.currentMode, .fitsViewer)
        XCTAssertNotNil(opened?.renderedImage, "open and drawn")
        XCTAssertNil(state.pendingFITSURL, "no hand-off left for a screen to take")
    }

    func testOpenPendingViewerChoiceAsFITSClearsSheetAndNavigates() async {
        let state = AppState()
        let url = URL(fileURLWithPath: "/tmp/cube-\(UUID().uuidString).fits")
        state.pendingViewerChoiceURL = url
        await state.openPendingViewerChoiceAsFITS()?.value
        XCTAssertNil(state.pendingViewerChoiceURL)
        XCTAssertEqual(state.currentMode, .fitsViewer)
        let kept = await tab(for: url, on: state.fitsTabHost)
        XCTAssertNotNil(kept, "the viewer has its tab")
    }

    func testOpenPendingViewerChoiceAsCubeClearsSheetAndNavigates() async {
        let state = AppState()
        let url = URL(fileURLWithPath: "/tmp/cube-\(UUID().uuidString).fits")
        state.pendingViewerChoiceURL = url
        await state.openPendingViewerChoiceAsCube()?.value
        XCTAssertNil(state.pendingViewerChoiceURL)
        XCTAssertEqual(state.currentMode, .cubeViewer)
        let kept = await tab(for: url, on: state.cubeTabHost)
        XCTAssertNotNil(kept)
    }

    func testOpenAstronomyFITSWithExplicitViewerSkipsSheet() async {
        let state = AppState()
        let url = URL(fileURLWithPath: "/tmp/cube-\(UUID().uuidString).fits")
        do {
            _ = try await state.openAstronomyFITSAwaitingChoice(url: url, viewer: .cube)
            XCTFail("missing file must not report opened")
        } catch {
            XCTAssertNil(state.pendingViewerChoiceURL)
            XCTAssertEqual(state.currentMode, .cubeViewer)
        }
    }

    /// A person's click opens the file in the viewer, which keeps a tab that
    /// fails to load — with its error and Retry. Only the agent path rolls a
    /// failed open back, so a bad file must still reach the viewer here.
    func testUIOpenKeepsATabForAFileThatWillNotLoad() async {
        let state = AppState()
        let url = URL(fileURLWithPath: "/tmp/not-a-fits-\(UUID().uuidString).fits")
        await state.openAstronomyFITS(url: url).value
        XCTAssertEqual(state.currentMode, .fitsViewer)
        let kept = await tab(for: url, on: state.fitsTabHost)
        XCTAssertNotNil(kept?.loadFailure, "its error, for Retry")
        XCTAssertNil(state.pendingViewerChoiceURL)
    }

    func testUIOpenWithExplicitCubeViewerOpensInCubeViewer() async {
        let state = AppState()
        let url = URL(fileURLWithPath: "/tmp/cube-\(UUID().uuidString).fits")
        await state.openAstronomyFITS(url: url, viewer: .cube).value
        XCTAssertEqual(state.currentMode, .cubeViewer)
        let kept = await tab(for: url, on: state.cubeTabHost)
        XCTAssertNotNil(kept)
    }

    func testViewerChoiceAgentNoteNamesChooseViewer() {
        let note = AppState.viewerChoiceAgentNote(filename: "cube.fits")
        XCTAssertTrue(note.contains("choose_viewer"))
        XCTAssertTrue(note.contains("cube.fits"))
    }

    func testAllAppModesExist() {
        // Every screen there is: one added or gone is said here, and in the auth rule below.
        XCTAssertEqual(AppMode.allCases.map(\.rawValue), [
            "landing", "search", "portal", "research", "storage", "fitsViewer", "cubeViewer", "specViewer",
            "remoteAnalysis", "aiGuide", "workflows", "remoteCompute",
        ])
    }

    // MARK: - Auth-gated mode leave (Portal / Storage)

    func testLeaveAuthGatedModesFromPortalRemembersDestination() {
        let state = AppState()
        state.navigateTo(.portal)
        state.leaveAuthGatedModesIfNeeded(rememberForRelogin: true)
        XCTAssertEqual(state.currentMode, .landing)
        XCTAssertEqual(state.pendingModeAfterLogin, .portal)
    }

    func testLeaveAuthGatedModesFromStorageWithoutRemember() {
        let state = AppState()
        state.navigateTo(.storage)
        state.leaveAuthGatedModesIfNeeded(rememberForRelogin: false)
        XCTAssertEqual(state.currentMode, .landing)
        XCTAssertNil(state.pendingModeAfterLogin)
    }

    func testLeaveAuthGatedModesNoOpOnFreeModules() {
        let state = AppState()
        state.navigateTo(.search)
        state.leaveAuthGatedModesIfNeeded(rememberForRelogin: true)
        XCTAssertEqual(state.currentMode, .search)
        XCTAssertNil(state.pendingModeAfterLogin)
    }

    func testLogoutLeavesPortalWithoutPendingRelogin() async {
        let state = AppState()
        state.navigateTo(.portal)
        state.pendingModeAfterLogin = .portal
        await state.logout()
        XCTAssertEqual(state.currentMode, .landing)
        XCTAssertNil(state.pendingModeAfterLogin)
    }

    func testSessionExpiredLeavesPortalAndRemembersDestination() async throws {
        // No Keychain token → silentReauth returns .sessionExpired.
        let state = AppState()
        state.updateAuthState(username: "alice", userInfo: nil)
        state.navigateTo(.portal)
        XCTAssertTrue(state.isAuthenticated)

        state.handleTokenExpired()
        try await eventually("the sign-in sheet to be asked for") { !state.isAuthenticated && state.showLoginSheet }

        XCTAssertFalse(state.isAuthenticated)
        XCTAssertEqual(state.currentMode, .landing)
        XCTAssertEqual(state.pendingModeAfterLogin, .portal)
        XCTAssertTrue(state.showLoginSheet)
    }

    // MARK: - Pending restore after login

    func testAfterAuthenticatedRestoresPendingFromLanding() {
        let state = AppState()
        state.pendingModeAfterLogin = .portal
        XCTAssertEqual(state.currentMode, .landing)
        state.updateAuthState(username: "alice", userInfo: nil)
        XCTAssertEqual(state.currentMode, .portal)
        XCTAssertNil(state.pendingModeAfterLogin)
    }

    func testAfterAuthenticatedDoesNotHijackFreeModule() {
        let state = AppState()
        state.pendingModeAfterLogin = .portal
        state.navigateTo(.search)
        // navigateTo(.search) clears pending; re-set to simulate expiry leave
        // that set pending, then the user moved to Search before login completed.
        state.pendingModeAfterLogin = .portal
        state.updateAuthState(username: "alice", userInfo: nil)
        XCTAssertEqual(state.currentMode, .search)
        XCTAssertNil(state.pendingModeAfterLogin)
    }

    func testNavigateToFreeModuleClearsPending() {
        let state = AppState()
        state.pendingModeAfterLogin = .storage
        state.navigateTo(.research)
        XCTAssertNil(state.pendingModeAfterLogin)
        XCTAssertEqual(state.currentMode, .research)
    }

    func testNavigateToGatedModePreservesPending() {
        let state = AppState()
        // Signed-out tile path sets pending then, after login, navigates —
        // navigating to the gated mode itself must not clear the intent mid-flight.
        state.pendingModeAfterLogin = .storage
        state.navigateTo(.storage)
        XCTAssertEqual(state.pendingModeAfterLogin, .storage)
    }

    // MARK: - Auth-gated mode policy

    /// What runs on the person's account needs a sign-in; all else is open.
    func testRequiresAuthenticationOnlyWhatUsesTheAccount() {
        let locked: Set<AppMode> = [.portal, .storage, .remoteCompute, .remoteAnalysis]
        for mode in AppMode.allCases {
            XCTAssertEqual(mode.requiresAuthentication, locked.contains(mode), "\(mode)")
        }
    }

    func testNavigateOrPromptLoginWhenSignedOutSetsPendingAndSheet() {
        let state = AppState()
        XCTAssertFalse(state.isAuthenticated)
        state.navigateOrPromptLogin(.portal)
        XCTAssertEqual(state.currentMode, .landing)
        XCTAssertEqual(state.pendingModeAfterLogin, .portal)
        XCTAssertTrue(state.showLoginSheet)
    }

    func testNavigateOrPromptLoginWhenSignedInNavigates() {
        let state = AppState()
        state.updateAuthState(username: "alice", userInfo: nil)
        state.navigateOrPromptLogin(.storage)
        XCTAssertEqual(state.currentMode, .storage)
        XCTAssertNil(state.pendingModeAfterLogin)
    }

    /// Plan 21 D6: the limit of three interactive sessions is not a batch
    /// job's; its banner shows only where a session is launched.
    func testOnlyInteractiveLaunchesAreBoundBySessionLimit() {
        XCTAssertTrue(AppState.LaunchFormTab.standard.isBoundBySessionLimit)
        XCTAssertTrue(AppState.LaunchFormTab.advanced.isBoundBySessionLimit)
        XCTAssertFalse(AppState.LaunchFormTab.headless.isBoundBySessionLimit)
    }

    /// QA 83, 83-H-5: Go ▸ Image Discovery… from Home showed nothing —
    /// the sheet hangs on Portal — and came up on the next visit there.
    func testImageDiscoveryFromHomeOpensOnPortal() {
        let state = AppState()
        state.updateAuthState(username: "alice", userInfo: nil)
        XCTAssertEqual(state.currentMode, .landing)
        state.openImageDiscovery()
        XCTAssertEqual(state.currentMode, .portal, "where the sheet is")
        XCTAssertTrue(state.showImageDiscoverySheet)
    }

    func testImageDiscoverySignedOutOpensOnceSignedIn() {
        let state = AppState()
        state.openImageDiscovery()
        XCTAssertEqual(state.currentMode, .landing)
        XCTAssertTrue(state.showLoginSheet, "Portal is locked: sign in first")
        XCTAssertFalse(state.showImageDiscoverySheet, "no sheet waiting where none shows")
        state.updateAuthState(username: "alice", userInfo: nil)
        XCTAssertEqual(state.currentMode, .portal)
        XCTAssertTrue(state.showImageDiscoverySheet, "what was asked for, once signed in")
        XCTAssertFalse(state.discoveryAfterLogin)
    }

    func testImageDiscoveryAskedSignedOutIsForgottenOnAnotherScreen() {
        let state = AppState()
        state.openImageDiscovery()
        state.navigateTo(.search)
        XCTAssertFalse(state.discoveryAfterLogin, "the person went elsewhere")
        state.updateAuthState(username: "alice", userInfo: nil)
        XCTAssertEqual(state.currentMode, .search)
        XCTAssertFalse(state.showImageDiscoverySheet)
    }
}

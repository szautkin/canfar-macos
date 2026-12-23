// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Ticket 021: a session launch that returns no ID must be reported as a
/// failure — not a "Session launched! ID: unknown" success with a junk
/// RecentLaunch queued.
@MainActor
final class SessionLaunchModelTests: XCTestCase {

    private struct StubLauncher: SessionLaunching {
        let result: String?
        func launchSession(_ params: SessionLaunchParams) async throws -> String? { result }
    }

    private func makeModel(returning id: String?) -> SessionLaunchModel {
        let model = SessionLaunchModel(
            sessionService: StubLauncher(result: id),
            imageService: ImageService(network: NetworkClient(session: MockURLProtocol.mockSession())),
            recentLaunchStore: RecentLaunchStore(fileName: temporaryStoreName("model-launches")),
            settingsService: PortalSettingsService(fileName: temporaryStoreName("model-settings"))
        )
        model.selectedImage = ImageParser.parse(
            RawImage(id: "images.canfar.net/skaha/notebook:1.0", types: ["notebook"])
        )
        model.sessionName = "test-session"
        return model
    }

    func testLaunchFailsWhenNoSessionID() async {
        let model = makeModel(returning: nil)
        await model.launch(from: .standard)
        XCTAssertFalse(model.launchSuccess, "a no-ID launch must not report success")
        XCTAssertNotNil(model.launchPhase.problem)
        XCTAssertNil(model.pendingRecentLaunch, "no RecentLaunch should be queued for a no-ID launch")
    }

    func testLaunchSucceedsWithSessionID() async {
        let model = makeModel(returning: "sess-abc123")
        await model.launch(from: .standard)
        XCTAssertTrue(model.launchSuccess)
        XCTAssertTrue(model.launchStatus.contains("sess-abc123"), "status should carry the real id")
        XCTAssertEqual(model.pendingRecentLaunch?.name, "test-session")
    }

    // MARK: - Ticket 060: locale-aware session-limit message

    func testSessionLimitMessageEmptyBelowLimit() {
        let model = makeModel(returning: nil)
        model.totalSessionCounter = { 0 }
        model.updateSessionLimit()
        XCTAssertFalse(model.isAtSessionLimit)
        XCTAssertTrue(model.sessionLimitMessage.isEmpty,
                      "message must be empty when below the concurrent-session limit")
    }

    func testSessionLimitMessageCarriesBothCountsAtLimit() {
        let model = makeModel(returning: nil)
        let limit = model.maxConcurrentSessions
        model.totalSessionCounter = { limit + 1 }
        model.updateSessionLimit()
        XCTAssertTrue(model.sessionLimitMessage.contains("\(limit + 1)"), model.sessionLimitMessage)
        XCTAssertTrue(model.isAtSessionLimit)
        XCTAssertFalse(model.sessionLimitMessage.isEmpty)
        XCTAssertTrue(model.sessionLimitMessage.contains("\(limit)"),
                      "message should contain both the current and max counts")
    }

    /// The counts must be passed as locale-aware format arguments, so the
    /// builder produces a string with the numbers placed into the catalog
    /// template rather than raw `Int` interpolation. For a thousands-scale
    /// count this means locale number formatting is applied.
    func testSessionLimitMessageUsesFormattedNumberArguments() {
        let current = 1234
        let max = 2
        let message = SessionLaunchModel.sessionLimitMessage(total: current, max: max)
        let expected = String(
            format: String(localized: "Session limit reached (%1$@/%2$@)"),
            current.formatted(.number),
            max.formatted(.number)
        )
        XCTAssertEqual(message, expected)
        // Locale formatting groups thousands, so the produced string must not
        // contain the bare, unseparated digit run.
        XCTAssertTrue(message.contains(current.formatted(.number)),
                      "current count should be rendered with locale number formatting")
        XCTAssertTrue(message.contains(max.formatted(.number)), message)
        if current.formatted(.number) != "\(current)" {
            XCTAssertFalse(message.contains("\(current)"), message)
        }
    }

    // MARK: - applyImageSelection honors the user's selected type

    /// A multi-type catalogue image (e.g. notebook + headless) used from the
    /// Canfar Images widget under the Notebook filter must land on the notebook
    /// session type — not the image's first declared type — so the launch form
    /// opens the tab the user selected.
    func testApplyImageSelectionHonorsPreferredTypeForMultiTypeImage() {
        let model = makeModel(returning: nil)
        let img = ImageParser.parse(
            RawImage(id: "images.canfar.net/skaha/astroml:1.0", types: ["headless", "notebook"])
        )
        model.selectedType = "desktop"
        model.applyImageSelection(img, preferredType: "notebook")
        XCTAssertEqual(model.selectedType, "notebook",
                       "must honor the user's selected type for a multi-type image")
    }

    /// With no type context (Default/Popular filter) it falls back to the
    /// image's primary declared type.
    func testApplyImageSelectionFallsBackToPrimaryTypeWhenNoPreferred() {
        let model = makeModel(returning: nil)
        let img = ImageParser.parse(
            RawImage(id: "images.canfar.net/skaha/carta:1.0", types: ["carta", "notebook"])
        )
        model.selectedType = "desktop"
        model.applyImageSelection(img)
        XCTAssertEqual(model.selectedType, "carta",
                       "falls back to the image's primary declared type when no preferred type")
    }

    /// A preferred type the image doesn't actually support is ignored in favour
    /// of the primary declared type (defensive).
    func testApplyImageSelectionIgnoresUnsupportedPreferredType() {
        let model = makeModel(returning: nil)
        let img = ImageParser.parse(
            RawImage(id: "images.canfar.net/skaha/notebook:1.0", types: ["notebook"])
        )
        model.selectedType = "desktop"
        model.applyImageSelection(img, preferredType: "carta")
        XCTAssertEqual(model.selectedType, "notebook")
    }

    /// The Advanced tab's own image goes under the chosen registry — once:
    /// a full reference, pasted or from an agent, already names one.
    func testTheAdvancedImageIsQualifiedOnce() {
        let host = "images.canfar.net"
        XCTAssertEqual(SessionLaunchModel.customImageReference("skaha/astroml:24.07", host: host), "images.canfar.net/skaha/astroml:24.07")
        XCTAssertEqual(SessionLaunchModel.customImageReference("images.canfar.net/skaha/astroml:24.07", host: host),
                       "images.canfar.net/skaha/astroml:24.07")
        XCTAssertEqual(SessionLaunchModel.customImageReference("docker.io/library/python:3", host: host), "docker.io/library/python:3")
        XCTAssertEqual(SessionLaunchModel.customImageReference("localhost:5000/me/tool:1", host: host), "localhost:5000/me/tool:1")
        XCTAssertEqual(SessionLaunchModel.customImageReference("astroml:1", host: host), "images.canfar.net/astroml:1")
        XCTAssertEqual(SessionLaunchModel.customImageReference("skaha/x:1", host: ""), "skaha/x:1")
        XCTAssertEqual(RegistryImage.normalized(" https://images.canfar.net/skaha/x:1 "), "images.canfar.net/skaha/x:1")
    }
}

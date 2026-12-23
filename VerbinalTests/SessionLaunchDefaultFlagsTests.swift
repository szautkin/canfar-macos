// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// The stars of the launch form: whether what is chosen is what the person
/// saved, for each state, after each change of the form and of the defaults.
@MainActor
final class SessionLaunchDefaultFlagsTests: XCTestCase {

    private struct StubLauncher: SessionLaunching {
        func launchSession(_ params: SessionLaunchParams) async throws -> String? { nil }
    }

    private var settingsService: PortalSettingsService!
    private let username = "tester"

    override func setUp() {
        super.setUp()
        settingsService = PortalSettingsService(fileName: temporaryStoreName("launch-default-flags"))
    }

    override func tearDown() {
        settingsService = nil
        super.tearDown()
    }

    private func makeModel(username: String? = nil) -> SessionLaunchModel {
        SessionLaunchModel(
            sessionService: StubLauncher(),
            imageService: ImageService(network: NetworkClient(session: MockURLProtocol.mockSession())),
            recentLaunchStore: RecentLaunchStore(fileName: temporaryStoreName("flags-launches")),
            settingsService: settingsService,
            username: username ?? self.username
        )
    }

    // MARK: - Resources flag across states

    func testFlexibleResourceTypeMatchesSavedDefault() {
        settingsService.setDefaultResources(resourceType: .flexible, cores: nil, ram: nil, gpus: nil, for: username)
        let model = makeModel()
        model.resourceType = .flexible
        XCTAssertTrue(model.isSelectedResourcesDefault)
    }

    func testFixedMatchingResourcesIsDefault() {
        settingsService.setDefaultResources(resourceType: .fixed, cores: 4, ram: 16, gpus: 1, for: username)
        let model = makeModel()
        model.resourceType = .fixed
        model.cores = 4
        model.ram = 16
        model.gpus = 1
        XCTAssertTrue(model.isSelectedResourcesDefault)
    }

    func testFixedNonMatchingResourcesNotDefault() {
        settingsService.setDefaultResources(resourceType: .fixed, cores: 4, ram: 16, gpus: 1, for: username)
        let model = makeModel()
        model.resourceType = .fixed
        model.cores = 8 // differs from saved 4
        model.ram = 16
        model.gpus = 1
        XCTAssertFalse(model.isSelectedResourcesDefault)
    }

    func testEmptyUsernameNeverDefault() {
        settingsService.setDefaultResources(resourceType: .flexible, cores: nil, ram: nil, gpus: nil, for: "")
        let model = makeModel(username: "")
        model.resourceType = .flexible
        XCTAssertFalse(model.isSelectedResourcesDefault)
        XCTAssertFalse(model.isSelectedSessionTypeDefault)
    }

    func testNoSavedSettingsNotDefault() {
        // settingsService has nothing saved for this user.
        let model = makeModel()
        XCTAssertFalse(model.isSelectedResourcesDefault)
        XCTAssertFalse(model.isSelectedSessionTypeDefault)
    }

    // MARK: - After the form changes

    func testChangingTheSessionTypeMovesTheStar() {
        settingsService.setDefaultSessionType("desktop", for: username)
        let model = makeModel()
        model.selectedType = "desktop"
        XCTAssertTrue(model.isSelectedSessionTypeDefault, "matches saved default session type")

        model.selectedType = "notebook"
        XCTAssertFalse(model.isSelectedSessionTypeDefault, "another choice: selectedType changes")
    }

    func testChangingAResourceMovesTheStar() {
        settingsService.setDefaultResources(resourceType: .fixed, cores: 4, ram: 16, gpus: 1, for: username)
        let model = makeModel()
        model.resourceType = .fixed
        model.cores = 4
        model.ram = 16
        model.gpus = 1
        XCTAssertTrue(model.isSelectedResourcesDefault)

        model.cores = 8 // diverge from saved default
        XCTAssertFalse(model.isSelectedResourcesDefault, "another choice: cores changes")

        let changes: [(String, (SessionLaunchModel) -> Void)] = [
            ("ram", { $0.ram = 32 }), ("gpus", { $0.gpus = 0 }), ("resourceType", { $0.resourceType = .flexible }),
        ]
        for (name, change) in changes {
            (model.resourceType, model.cores, model.ram, model.gpus) = (.fixed, 4, 16, 1)
            XCTAssertTrue(model.isSelectedResourcesDefault, "\(name): back to the saved default")
            change(model)
            XCTAssertFalse(model.isSelectedResourcesDefault, "another choice: \(name) changes")
        }
    }

    // MARK: - After the defaults change

    func testToggleDefaultResourcesMovesTheStar() {
        let model = makeModel()
        model.resourceType = .fixed
        model.cores = 6
        model.ram = 12
        model.gpus = 0
        XCTAssertFalse(model.isSelectedResourcesDefault, "nothing saved yet")

        model.toggleDefaultResources() // saves current selection as default
        XCTAssertTrue(model.isSelectedResourcesDefault, "true after saving default")

        model.toggleDefaultResources() // clears the saved default
        XCTAssertFalse(model.isSelectedResourcesDefault, "false after clearing default")
    }

    func testToggleDefaultSessionTypeMovesTheStar() {
        let model = makeModel()
        model.selectedType = "carta"
        XCTAssertFalse(model.isSelectedSessionTypeDefault, "nothing saved yet")

        model.toggleDefaultSessionType() // saves "carta" as default
        XCTAssertTrue(model.isSelectedSessionTypeDefault, "true after saving default")

        model.toggleDefaultSessionType() // clears it
        XCTAssertFalse(model.isSelectedSessionTypeDefault, "false after clearing default")
    }

    /// Settings, an assistant and the sync change them under an open form.
    func testADefaultChangedElsewhereMovesTheStarOfAnOpenForm() {
        let model = makeModel()
        model.resourceType = .fixed
        model.cores = 4
        model.ram = 16
        XCTAssertFalse(model.isSelectedResourcesDefault)
        settingsService.setDefaultResources(resourceType: .fixed, cores: 4, ram: 16, gpus: nil, for: username)
        settingsService.setDefaultSessionType(model.selectedType, for: username)
        XCTAssertTrue(model.isSelectedResourcesDefault)
        XCTAssertTrue(model.isSelectedSessionTypeDefault)
        settingsService.setDefaultSessionType(nil, for: username)
        XCTAssertFalse(model.isSelectedSessionTypeDefault)
    }

    /// Settings saved before GPUs have none: with none chosen, that is the default.
    func testASavedDefaultWithoutGPUsMatchesNone() {
        settingsService.setDefaultResources(resourceType: .fixed, cores: 4, ram: 16, gpus: nil, for: username)
        let model = makeModel()
        model.resourceType = .fixed
        model.cores = 4
        model.ram = 16
        XCTAssertTrue(model.isSelectedResourcesDefault)
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// Ticket 013: the MCP-integration "restart Claude Desktop" banner
/// (didUpdateConfig) is transient — raised after a merge, cleared by the next
/// runAll() — rather than latched true forever.
@MainActor
final class MCPDiagnosticsBannerTests: XCTestCase {

    private func makeModel() throws -> MCPDiagnosticsModel {
        let defaults = try temporaryDefaults("mcp-banner-test")
        return MCPDiagnosticsModel(
            agents: AgentsService(defaults: defaults),
            settings: MCPIntegrationSettingsService(defaults: defaults)  // no config access granted
        )
    }

    /// Switching on what is already on would repair nothing.
    func testTheSelfTestOfAServerSwitchedOnButDownOffersARestart() async throws {
        let defaults = try temporaryDefaults("mcp-selftest")
        let agents = AgentsService(defaults: defaults)
        agents.isEnabled = true   // a test host never listens
        let model = MCPDiagnosticsModel(agents: agents, settings: MCPIntegrationSettingsService(defaults: defaults))
        await model.runSelfTest()
        XCTAssertEqual(model.selfTest?.fix, .restartServer)
    }

    /// A helper that says nothing and stays up: the probe gives up.
    func testASilentHelperDoesNotHoldTheSelfTest() {
        let started = Date()
        let outcome = MCPDiagnosticsModel.performSpawnProbe(helperPath: "/bin/sleep", arguments: ["30"], patience: 0.5)
        XCTAssertEqual(outcome, .timeout)
        XCTAssertLessThan(Date().timeIntervalSince(started), 15)
    }

    func testFreshModelHasNoBanner() throws {
        XCTAssertFalse(try makeModel().didUpdateConfig)
    }

    func testAMergeRaisesTheBanner() throws {
        let defaults = try temporaryDefaults("mcp-banner-merge")
        let (settings, _) = try grantedClaudeSettings("{}")
        let model = MCPDiagnosticsModel(agents: AgentsService(defaults: defaults), settings: settings)

        model.applyFix(.updateConfig)

        XCTAssertNil(model.actionError)
        XCTAssertTrue(model.didUpdateConfig, "a merge raises the restart banner")
        model.runAll()
        XCTAssertFalse(model.didUpdateConfig, "the next refresh clears it")
    }

    func testRunAllClearsBanner() throws {
        let model = try makeModel()
        model.didUpdateConfig = true   // simulate a prior merge having raised it
        model.runAll()
        XCTAssertFalse(model.didUpdateConfig, "a diagnostics refresh clears the stale restart banner")
    }

    func testFailedMergeDoesNotRaiseBanner() throws {
        let model = try makeModel()      // no bookmark => mergeVerbinalEntry throws .noAccess
        model.applyFix(.updateConfig)
        XCTAssertFalse(model.didUpdateConfig, "a failed merge must not raise the banner")
        XCTAssertNotNil(model.actionError, "a failed merge surfaces an error")
    }
}

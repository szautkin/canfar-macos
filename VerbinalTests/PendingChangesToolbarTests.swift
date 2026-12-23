// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// The robot that opens Pending — where destructive changes always wait —
/// is in every toolbar, Landing and Portal included, agents on or not
/// (plan 17 U1, QA N11).
@MainActor
final class PendingChangesToolbarTests: XCTestCase {

    private func targets(in mode: AppMode, agentsOn: Bool) async throws -> Set<String> {
        let defaults = try temporaryDefaults("pending-toolbar")
        defaults.set(agentsOn, forKey: "com.codebg.Verbinal.agents.allowExternalAgents")
        let state = AppState(agents: AgentsService(defaults: defaults))
        XCTAssertEqual(state.agentsService.isEnabled, agentsOn)
        state.currentMode = mode
        return try await HostedContentView.pointTargets(state, waitingFor: "agent.pending", in: self)
    }

    func testTheRobotIsOnEveryScreenWithAgentsOff() async throws {
        for mode in AppMode.allCases {
            let shown = try await targets(in: mode, agentsOn: false)
            XCTAssertTrue(shown.contains("agent.pending"), "\(mode): \(shown.sorted())")
        }
    }

    func testTheRobotIsOnLandingAndPortalWithAgentsOn() async throws {
        for mode in [AppMode.landing, .portal, .search] {
            let shown = try await targets(in: mode, agentsOn: true)
            XCTAssertTrue(shown.contains("agent.pending"), "\(mode): \(shown.sorted())")
        }
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import MCPCore
import VerbinalKit
@testable import Verbinal

/// What the app registers as it starts is what an assistant gets. The
/// session log's tools were made before the log existed, so the app served
/// none of them — while every test that called `makeAgentTools()` after
/// startup saw all five (the person's QA, 2026-09-30).
final class StartupRegistrationTests: XCTestCase {

    private static let sessionLogTools: Set<String> = [
        "get_session_log", "explain_log_entry", "list_session_logs", "export_session_log", "delete_session_logs",
    ]

    /// Plan 36 1.1: a test host never serves MCP, whatever its own
    /// preferences say: its server rewrote the real app's sidecar.
    @MainActor
    func testATestHostNeverServes() {
        XCTAssertTrue(AgentsService.isTestHost)
        let state = AppState()
        XCTAssertFalse(state.agentsService.isRunning, "started at launch")
        XCTAssertNil(state.agentsService.socketPath, "no sidecar written")
    }

    /// The tools registered at startup, not a fresh `makeAgentTools()`.
    @MainActor
    func testStartupRegistersEveryToolTheAppMakes() {
        let state = AppState()
        let registered = Set(state.agentsService.tools.map(\.name))
        XCTAssertTrue(registered.isSuperset(of: Self.sessionLogTools),
                      "missing at startup: \(Self.sessionLogTools.subtracting(registered))")
        XCTAssertEqual(registered, Set(state.makeAgentTools().map(\.name)), "startup and a later make agree")
    }

    /// Plan 96 tier 0: the bridge knows the list its assistant has by the
    /// fingerprint of what it read off the wire, the app by what it sent. The
    /// real tools' must agree, numbers and all, on both handshakes — else every
    /// restart would tell the assistant its list changed.
    @MainActor
    func testTheRealToolListReadOffTheWireHasTheAppsFingerprint() async throws {
        let state = AppState()
        let agents = state.agentsService
        let router = AIToolRouter(tools: agents.tools, auditSink: CapturingAuditSink())
        let tools = await PublishedManifest.tools(router: router, aiGuide: agents.aiGuideResolver,
                                                  rule: { tool, _ in await agents.toolRule(tool) })
        XCTAssertGreaterThan(tools.count, 200, "the app's tools")
        for modern in [false, true] {
            var result = try JSONEncoder().encode(ListToolsResult(tools: tools))
            if modern { result = MCPProtocol.modernized(result, server: ServerInfo(name: "Verbinal", version: "1"), isList: true) }
            let frame = try JSONEncoder().encode(JSONRPCResponse.success(id: .int(1), result: result))
            let relayed = try XCTUnwrap(try JSONDecoder().decode(JSONRPCResponse.self, from: frame).result)
            let read = try JSONDecoder().decode(ListToolsResult.self, from: relayed).tools
            XCTAssertEqual(ToolsFingerprint.of(read), ToolsFingerprint.of(tools), modern ? "2026-07-28" : "the older handshake")
        }
    }

    /// The appliers registered at startup, before anything asks again.
    @MainActor
    func testStartupRegistersTheSessionLogsAppliers() async throws {
        let state = AppState()
        var kinds: [String] = []
        try await eventually("the session logs' appliers are registered") {
            kinds = await state.agentsService.applierRegistry.registeredKinds()
            return kinds.contains("delete_session_logs")
        }
        XCTAssertTrue(kinds.contains("export_session_log"))
        XCTAssertTrue(kinds.contains("delete_session_logs"))
    }
}

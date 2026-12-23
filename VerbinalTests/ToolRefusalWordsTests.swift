// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// What an assistant hears when a call cannot go ahead (plan 74 track A):
/// the argument a tool needs, in words, and the way to a viewer with
/// nothing open.
@MainActor
final class ToolRefusalWordsTests: XCTestCase {
    private func dispatch(_ router: AIToolRouter, _ name: String, _ json: String) async -> ToolResult {
        await router.dispatch(name: name, rawArguments: Data(json.utf8),
                              context: AIToolContext(origin: .user, proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9)))
    }

    /// A-B1: navigate_to, save_query, run_code and six more with `{}` answered in the
    /// decoder's words — "DecodingError.keyNotFound … CodingKeys(stringValue: "mode", …)". Every
    /// tool whose schema requires an argument names it, before anything runs.
    func testEveryToolThatRequiresAnArgumentNamesItWhenGivenNone() async {
        let tools = AppState().makeAgentTools()
        let router = AIToolRouter(tools: tools, auditSink: CapturingAuditSink())
        var checked: [String] = []
        for tool in tools {
            let required = ToolInputSchema.requiredNames(tool.definition.inputSchema)
            guard let first = required.first else { continue }
            let result = await dispatch(router, tool.name, "{}")
            guard case .failed(.invalidArgument(let message)) = result else {
                XCTFail("\(tool.name) with {}: \(result)")
                continue
            }
            XCTAssertTrue(message.hasPrefix("\(tool.name): `\(first)`"), message)
            XCTAssertTrue(message.hasSuffix("is required") || message.hasSuffix("are required"), message)
            XCTAssertFalse(message.contains("DecodingError") || message.contains("CodingKeys"), message)
            checked.append(tool.name)
        }
        for named in ["navigate_to", "save_query", "get_fits_header", "run_code", "resolve_target", "delete_vospace_node",
                      "launch_session", "explain_log_entry", "download_observation", "close_active_tab"] {
            XCTAssertTrue(checked.contains(named), "\(named) requires what it needs")
        }
    }

    /// 75-FIX-1: get_session_log took limit 0, −1 and 1e9 and answered 1, 1 and 500 unsaid.
    func testALimitOutsideItsRangeIsRefused() async {
        let router = AIToolRouter(tools: AppState().makeAgentTools(), auditSink: CapturingAuditSink())
        for (given, said) in [("0", "0"), ("-1", "-1"), ("1000000000", "1000000000")] {
            let result = await dispatch(router, "get_session_log", #"{"limit":\#(given)}"#)
            guard case .failed(.invalidArgument(let message)) = result else { XCTFail("\(given): \(result)"); continue }
            XCTAssertEqual(message, "get_session_log: `limit` is from 1 to 500, not \(said)")
        }
    }

    /// What a schema does not say a tool's decoder still reads — a value of the wrong kind —
    /// said in words, not the decoder's.
    func testAValueOfTheWrongKindIsSaidInWords() async {
        let router = AIToolRouter(tools: AppState().makeAgentTools(), auditSink: CapturingAuditSink())
        let result = await dispatch(router, "navigate_to", #"{"mode":5}"#)
        guard case .failed(.invalidArgument(let message)) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(message, "`mode` must be a string")
    }

    /// A-B4: each viewer's read with nothing open said "empty", and not how to open one.
    func testAViewerWithNothingOpenNamesTheToolThatOpensOne() async throws {
        let state = AppState()
        func next(_ name: String) async throws -> String? {
            let answer = await RoutedCall.call(state, name, "{}")
            XCTAssertTrue(answer.ok, answer.text)
            let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(answer.text.utf8)) as? [String: Any])
            XCTAssertEqual(body["state"] as? String, "empty", name)
            return body["next"] as? String
        }
        let fits = try await next("get_fits_view"), cube = try await next("get_cube_view")
        let spec = try await next("get_spec_view"), analysis = try await next("get_analysis_view")
        XCTAssertEqual(fits, GetFITSViewTool.Output.nothingOpen)
        XCTAssertEqual(cube, GetCubeViewTool.Output.nothingOpen)
        XCTAssertEqual(spec, state.specScreen.nothingOpen)
        XCTAssertEqual(analysis, state.analysisScreen.nothingOpen)
        XCTAssertTrue(GetFITSViewTool.Output.nothingOpen.contains("open_fits_file"))
        XCTAssertTrue(GetCubeViewTool.Output.nothingOpen.contains("open_cube"))
        XCTAssertTrue(state.specScreen.nothingOpen.contains("open_spectrum"))
        XCTAssertTrue(state.analysisScreen.nothingOpen.contains("add_to_project"))

        let spectrum = await RoutedCall.call(state, "get_spectrum", "{}")
        XCTAssertFalse(spectrum.ok)
        XCTAssertTrue(spectrum.text.contains("open_spectrum opens one"), spectrum.text)
    }

    /// S-5: a view change's why was kept on nothing the log shows. It is the call's, and said
    /// on the log's line for the call; a read has none to say.
    func testTheLogSaysAViewChangesWhy() async {
        let router = AIToolRouter(tools: AppState().makeAgentTools(), auditSink: CapturingAuditSink())
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
        let traced = await router.dispatchTraced(name: "set_search_form",
                                                 rawArguments: Data(#"{"target":"M101","why":"the person asked for M101"}"#.utf8),
                                                 context: context)
        XCTAssertEqual(traced.why, "the person asked for M101")
        let entry = SessionLogLine.call(tool: "set_search_form", call: UUID(), session: UUID(), traced: traced)
        XCTAssertEqual(entry.why, "the person asked for M101")
        XCTAssertTrue(entry.line.contains(", because: the person asked for M101."), entry.line)

        let read = await router.dispatchTraced(name: "get_current_view", rawArguments: Data(#"{"why":"x"}"#.utf8), context: context)
        XCTAssertNil(read.why)
    }

    /// S-4: a call carrying on past its answer was shown from then — 74 s on the bar when the
    /// archive had been given 120 — and is shown from when it was made.
    func testACallCarriedOnIsShownFromWhenItWasMade() async throws {
        let called = Date(timeIntervalSinceNow: -45)
        // The app's own bar: only a line this call adds is looked at.
        let before = Set(TaskRegistry.shared.tasks.map(\.id))
        let end = await AgentsService.carryOn("search_observations", "t", called)
        let shown = TaskRegistry.shared.tasks.last { !before.contains($0.id) && $0.label.contains("search_observations") }
        await end("the archive did not answer")
        let task = try XCTUnwrap(shown)
        XCTAssertEqual(task.started.timeIntervalSince1970, called.timeIntervalSince1970, accuracy: 0.001)
    }
}

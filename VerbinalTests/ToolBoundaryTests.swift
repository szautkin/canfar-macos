// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// What the tools refuse at their boundary, and what they answer of what failed.
@MainActor
final class ToolBoundaryTests: XCTestCase {
    private let origin = OperationOrigin.external(clientID: "t")

    private func context(store: InMemoryProposalStore = InMemoryProposalStore(),
                         session: UUID? = nil) -> AIToolContext {
        AIToolContext(origin: origin, proposals: store, budget: ProposalBudget(limit: 9), session: session)
    }

    private func bulk(_ failures: [String: String], ids: [String]) async throws -> AutoAppliedAck.Extra {
        let applier = DeleteSessionsBulkApplier(deleteAll: { _ in failures }, activity: AgentActivityStore())
        let proposal = PendingProposal(toolName: "delete_sessions_bulk", kind: "delete_sessions_bulk", summary: "",
                                       payload: try JSONEncoder().encode(DeleteSessionsBulkTool.Payload(ids: ids)),
                                       origin: origin)
        return try JSONDecoder().decode(AutoAppliedAck.Extra.self, from: try await applier.applyReturningResult(proposal))
    }

    func testABulkDeleteSaysWhatWentAndWhatDidNot() async throws {
        let answer = try await bulk(["b": "gone wrong"], ids: ["a", "b"])
        XCTAssertEqual(answer.succeeded, ["a"])
        XCTAssertEqual(answer.failed, [.init(id: "b", error: "gone wrong")])
        do {
            _ = try await bulk(["a": "no", "b": "no"], ids: ["a", "b"])
            XCTFail("nothing was deleted, so it did not apply")
        } catch let error as ProposalApplyError {
            XCTAssertTrue(error.message.hasPrefix("none of 2 sessions was deleted"), error.message)
        }
    }

    func testAnotherSessionsProposalIsNotWithdrawn() async throws {
        let store = InMemoryProposalStore()
        let theirs = await store.enqueue(PendingProposal(toolName: "t", kind: "k", summary: "", payload: Data("{}".utf8),
                                                         origin: origin, session: UUID()))
        let result = await WithdrawProposalTool().invoke(
            arguments: Data(#"{"id":"\#(theirs.id.uuidString)"}"#.utf8), context: context(store: store, session: UUID()))
        guard case .failed(.invalidArgument) = result else { return XCTFail("\(result)") }
        let state = await store.state(theirs.id)
        XCTAssertEqual(state, .pending)
    }

    func testNoArgumentsAreAnEmptyObject() async {
        let listed = await ListEventsTool().invoke(arguments: Data("null".utf8), context: context())
        if case .failed(.invalidArgument(let why)) = listed { XCTFail(why) }
        let state = await GetProposalStateTool().invoke(arguments: Data("null".utf8), context: context())
        guard case .failed(.invalidArgument(let why)) = state else { return XCTFail("\(state)") }
        XCTAssertEqual(why, "pass id or proposalId")
    }

    func testASessionIDIsTrimmedAndNotEmpty() throws {
        XCTAssertEqual(try sessionID(" abc \n"), "abc")
        XCTAssertThrowsError(try sessionID("\n "))
    }

    func testALogsTailStartsAtAWholeCharacter() async throws {
        let tool = GetSessionLogsTool(fetch: { _ in String(repeating: "é", count: 1000) })
        let output = try await tool.handle(.init(id: "s", tailBytes: 1025), context: context())
        XCTAssertEqual(output.logs, String(repeating: "é", count: 512))
    }

    func testARefusedSignInIsToldByItsStatus() {
        guard case .authRequired = SessionFailure.reason(NetworkError.httpError(401, "")) else {
            return XCTFail("401")
        }
        guard case .backendError = SessionFailure.reason(NetworkError.httpError(500, "no such author")) else {
            return XCTFail("a word in the body is not a refusal")
        }
    }

    func testAnUnexpectedStatusIsNotHealthy() {
        for status in [0, 101, 600] {
            XCTAssertFalse(GetServiceHealthTool.classify(name: "n", host: "h", statusCode: status, latencyMs: 1).ok,
                           "\(status)")
        }
    }

    func testEachProbesHostIsItsURLs() {
        var endpoints = APIEndpoints()
        endpoints.serviceRoots[ServiceCapability.sessions.resourceID] = "https://elsewhere.example/skaha"
        for endpoint in GetServiceHealthTool.deploymentEndpoints(for: endpoints) {
            XCTAssertEqual(endpoint.host, URL(string: endpoint.url)?.host, endpoint.name)
        }
    }

    func testAnAbbreviationDoesNotEndASummary() {
        XCTAssertEqual(ToolMap.summary(of: "Open a file (e.g. a cube) in its viewer. More."),
                       "Open a file (e.g. a cube) in its viewer.")
    }

    func testAnUnknownLaunchResourceAndAnUnknownImageTypeAreRefused() async {
        let form = ShowLaunchFormTool(show: { _ in LaunchFormShown(shown: true, tab: nil, image: nil, imageSource: nil) })
        let shared = await form.invoke(arguments: Data(#"{"resources":"shared"}"#.utf8), context: context())
        guard case .failed(.invalidArgument) = shared else { return XCTFail("\(shared)") }
        let images = ListSessionImagesTool(fetch: { [(id: "r/p/a:1", types: ["notebook"])] })
        let typo = await images.invoke(arguments: Data(#"{"type":"notbook"}"#.utf8), context: context())
        guard case .failed(.invalidArgument) = typo else { return XCTFail("\(typo)") }
        let capital = try? await images.handle(.init(type: "Notebook"), context: context())
        XCTAssertEqual(capital?.images.count, 1)
    }

    func testAnEmptyToolNameIsRefused() async {
        let result = await ManTool(published: { [] }).invoke(arguments: Data(#"{"tool":" "}"#.utf8), context: context())
        guard case .failed(.invalidArgument) = result else { return XCTFail("\(result)") }
    }

    func testAnApplierPassesOnARefusalAsOne() async throws {
        struct Nothing: Decodable, Sendable {}
        let applier = ResultApplier<Nothing>(kind: "export_x", result: { _ in
            throw ToolFailureReason.invalidArgument("not that")
        }, activity: AgentActivityStore())
        do {
            _ = try await applier.applyReturningResult(
                PendingProposal(toolName: "export_x", kind: "export_x", summary: "", payload: Data("{}".utf8), origin: origin))
            XCTFail("refused")
        } catch let error as ProposalApplyError {
            XCTAssertEqual(error, .refused(argument: "export_x", why: "not that"))
        }
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// The gates come before a kept answer, every call is audited, and what is
/// written of one stays one line.
final class AgentDispatchTests: XCTestCase {

    private struct Slow<Safety: ToolSafety>: AITool {
        static var verbClass: VerbClass { .read }
        static var agentSafe: Bool { Safety.agentSafe }
        let definition = AIToolDefinition.withStaticSchema(
            name: "slow", description: "Takes a while",
            schema: #"{"type":"object","properties":{"row_id":{"type":"string"}},"additionalProperties":false}"#)
        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
            try? await Task.sleep(for: .milliseconds(300))
            return .data(Data("{}".utf8))
        }
    }

    private func context(_ origin: OperationOrigin = .external(clientID: "t"), session: UUID? = nil) -> AIToolContext {
        AIToolContext(origin: origin, proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8), session: session)
    }

    private func tags(_ sink: CapturingAuditSink) -> [String] {
        sink.snapshot().map(\.outcome.tag)
    }

    private func ask(_ router: AIToolRouter, _ arguments: String, _ context: AIToolContext) async -> ToolResult {
        await router.dispatch(name: "slow", rawArguments: Data(arguments.utf8), context: context)
    }

    /// Waits until the late answer is in: the work's own audit entry is its last.
    private func finished(_ sink: CapturingAuditSink) async throws {
        for _ in 0..<500 where !tags(sink).contains("data") { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(50))
    }

    func testAToolNotForAssistantsGivesThemNoKeptAnswer() async throws {
        let sink = CapturingAuditSink()
        let router = AIToolRouter(tools: [Slow<NotForAssistants>()], auditSink: sink, answerWait: 0.05)
        _ = await ask(router, "{}", context(.user))
        try await finished(sink)
        let result = await ask(router, "{}", context())
        guard case .failed(.unknownTarget) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(tags(sink).last, "failed(notAgentSafe)")
    }

    /// The repeat is the same call however its argument is spelled, and it is audited.
    func testAKeptAnswerIsFoundByEitherSpellingAndAudited() async throws {
        let sink = CapturingAuditSink()
        let router = AIToolRouter(tools: [Slow<ForAssistants>()], auditSink: sink, answerWait: 0.05)
        _ = await ask(router, #"{"row_id":"a"}"#, context())
        try await finished(sink)
        XCTAssertEqual(tags(sink), ["failed(answerDeadline)", "data"])
        let again = await ask(router, #"{"rowId":"a"}"#, context())
        guard case .data = again else { return XCTFail("\(again)") }
        XCTAssertEqual(tags(sink), ["failed(answerDeadline)", "data", "data"])
    }

    func testOneSessionsLateAnswerIsNotAnothers() async throws {
        let sink = CapturingAuditSink()
        let router = AIToolRouter(tools: [Slow<ForAssistants>()], auditSink: sink, answerWait: 0.05)
        _ = await ask(router, "{}", context(session: UUID()))
        try await finished(sink)
        let other = await ask(router, "{}", context(session: UUID()))
        guard case .failed = other else { return XCTFail("asked anew, not answered from the other's: \(other)") }
    }

    /// The ceiling is audited when it comes after the answer wait, as it always does in the app.
    func testTheCeilingIsAuditedAfterTheAnswerWait() async throws {
        let sink = CapturingAuditSink()
        let router = AIToolRouter(tools: [Slow<ForAssistants>()], auditSink: sink,
                                  dispatchCeilingOverride: 0.15, answerWait: 0.05)
        _ = await ask(router, "{}", context())
        for _ in 0..<500 where !tags(sink).contains("failed(dispatchDeadline)") {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(tags(sink).contains("failed(dispatchDeadline)"), "\(tags(sink))")
    }

    func testAClientsToolNameAddsNoLineAndNoField() async throws {
        let sink = CapturingAuditSink()
        let router = AIToolRouter(tools: [], auditSink: sink)
        _ = await router.dispatch(name: "x\norigin=user " + String(repeating: "y", count: 500),
                                  rawArguments: Data(), context: context())
        let entry = try XCTUnwrap(sink.snapshot().first)
        XCTAssertEqual(entry.toolName.count, 128)
        XCTAssertFalse(entry.line().contains("\n"))
        XCTAssertFalse(entry.line().contains("origin=user"))
    }

    func testABoundedSinkKeepsTheLatest() {
        let sink = CapturingAuditSink(capacity: 2)
        for name in ["a", "b", "c"] {
            sink.record(AuditEntry(requestID: UUID(), origin: .user, toolName: name, verbClass: .read,
                                   outcome: .data, durationMS: 0, payloadHash: "empty"))
        }
        XCTAssertEqual(sink.snapshot().map(\.toolName), ["b", "c"])
    }

    func testTheHashAndFingerprintAreLowerCaseHex() {
        XCTAssertEqual(AuditEntry.payloadHash(of: Data("abc".utf8)),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(AuditOrigin.from(.external(clientID: "abc")), .external(clientFingerprint: "ba7816"))
    }

    // MARK: - What the activity feed keeps

    func testAnEntryMadeDuringAnApplySaysWhoApplied() {
        let proposal = PendingProposal(toolName: "t", kind: "k", summary: "s", payload: Data(), origin: .external(clientID: "c"))
        let during = Cause.$current.withValue(.applying(proposal, by: .autoApply)) {
            AgentActivityEntry.applied(proposal: proposal, kind: "k")
        }
        XCTAssertEqual(during.appliedBy, .autoApply)
        XCTAssertTrue(during.autoApplied)
        let outside = AgentActivityEntry.applied(proposal: proposal, kind: "k")
        XCTAssertNil(outside.appliedBy)
        XCTAssertFalse(outside.autoApplied)
    }

    func testALiveOpNamesNoProposal() {
        XCTAssertEqual(AgentAttribution.forLiveTool(label: "quick_search", summary: "s").proposalID,
                       AgentAttribution.noProposal)
    }

    // MARK: - An alias says it once

    private struct Close: AITool {
        static let verbClass: VerbClass = .viewState
        static let agentSafe = true
        let definition = AIToolDefinition.withStaticSchema(name: "close_tab", description: "Closes.",
                                                           schema: #"{"type":"object","properties":{}}"#)
        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult { .data(Data()) }
    }

    func testAnAliasIsSaidOnce() {
        XCTAssertEqual(AliasedToolBox(name: "a", description: "Alias of `close_tab`.", inner: Close()).definition.description,
                       "Alias of `close_tab`.")
        XCTAssertTrue(AliasedToolBox(name: "b", description: "Shuts it.", inner: Close()).definition.description
            .hasSuffix("(Alias of `close_tab` for cross-platform wire parity.)"))
    }
}

private protocol ToolSafety {
    static var agentSafe: Bool { get }
}
private enum ForAssistants: ToolSafety { static let agentSafe = true }
private enum NotForAssistants: ToolSafety { static let agentSafe = false }

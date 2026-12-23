// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import os
@testable import VerbinalKit
import MCPCore

/// Liveness guarantees for the MCP server after the 2026-07-21 Mac QA
/// wedge (F5): a slow tool must not head-of-line-block other requests on
/// the same connection, the router's hard deadline must fire even when
/// the work ignores cancellation, and retry loops must respect a
/// wall-clock budget.
final class ServerLivenessTests: XCTestCase {

    // MARK: - Stub tools

    /// Read tool that answers when the test lets it go.
    private struct SlowTool: AITool {
        static let verbClass: VerbClass = .read
        static let agentSafe: Bool = true
        let latch: Latch
        let definition = AIToolDefinition.withStaticSchema(
            name: "slow", description: "waits",
            schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)

        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
            await latch.wait()
            return .data(Data(#"{"slow":true}"#.utf8))
        }
    }

    private struct FastTool: AITool {
        static let verbClass: VerbClass = .read
        static let agentSafe: Bool = true
        let definition = AIToolDefinition.withStaticSchema(
            name: "fast", description: "returns instantly",
            schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)

        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
            .data(Data(#"{"fast":true}"#.utf8))
        }
    }

    /// Read tool that IGNORES cancellation: it ends only when the test lets it go — models a
    /// wedged mmap fault / CPU loop that defeats task-group watchdogs.
    private struct StubbornTool: AITool {
        static let verbClass: VerbClass = .read
        static let agentSafe: Bool = true
        let latch: Latch
        let finished: OSAllocatedUnfairLock<Bool>
        let definition = AIToolDefinition.withStaticSchema(
            name: "stubborn", description: "ignores cancellation",
            schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)

        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
            await latch.wait()
            finished.withLock { $0 = true }
            return .data(Data(#"{"finished":true}"#.utf8))
        }
    }

    /// Lets stubborn work go by itself after a while, so a caller that waits for it fails rather than hangs.
    private func releasing(_ latch: Latch) -> Task<Void, Never> {
        Task {
            try? await Task.sleep(for: .seconds(10))
            await latch.release()
        }
    }

    // MARK: - withHardDeadline

    func testHardDeadlineReturnsDespiteCancellationIgnoringWork() async {
        let latch = Latch()
        let safety = releasing(latch)
        let finished = OSAllocatedUnfairLock(initialState: false)
        let result = await withHardDeadline(
            seconds: 0.2,
            onDeadline: { "deadline" },
            work: {
                await latch.wait()
                finished.withLock { $0 = true }
                return "work"
            })
        XCTAssertEqual(result, "deadline")
        XCTAssertFalse(finished.withLock { $0 }, "caller must resume at the deadline, not when the straggler finishes")
        safety.cancel()
        await latch.release()
    }

    /// An agent opening a huge file needs an answer in time while the load
    /// itself finishes: the deadline must not cancel that work.
    func testHardDeadlineCanLeaveTheWorkRunning() async throws {
        let latch = Latch()
        let safety = releasing(latch)
        let uncancelled = OSAllocatedUnfairLock<Bool?>(initialState: nil)
        let result = await withHardDeadline(
            seconds: 0.05,
            cancelsWork: false,
            onDeadline: { "still loading" },
            work: {
                await latch.wait()
                let cancelled = Task.isCancelled
                uncancelled.withLock { $0 = !cancelled }
                return "loaded"
            })
        XCTAssertEqual(result, "still loading")
        safety.cancel()
        await latch.release()
        try await eventually("the work runs to its end") { uncancelled.withLock { $0 != nil } }
        XCTAssertEqual(uncancelled.withLock { $0 }, true, "the work ran to the end, uncancelled")
    }

    func testHardDeadlineReturnsWorkResultWhenFast() async {
        let result = await withHardDeadline(
            seconds: 5,
            onDeadline: { "deadline" },
            work: { "work" })
        XCTAssertEqual(result, "work")
    }

    // MARK: - Router dispatch deadline

    func testRouterDispatchDeadlineFiresForStubbornTool() async throws {
        let sink = CapturingAuditSink()
        let latch = Latch()
        let safety = releasing(latch)
        let finished = OSAllocatedUnfairLock(initialState: false)
        let router = AIToolRouter(
            tools: [StubbornTool(latch: latch, finished: finished)],
            auditSink: sink,
            dispatchCeilingOverride: 0.2)
        let context = AIToolContext(
            origin: .external(clientID: "test"),
            proposals: InMemoryProposalStore(),
            budget: ProposalBudget(limit: 8))

        let result = await router.dispatch(
            name: "stubborn", rawArguments: Data("{}".utf8), context: context)

        XCTAssertFalse(finished.withLock { $0 }, "dispatch must return at the ceiling, the tool still running")
        safety.cancel()
        await latch.release()
        guard case .failed(let reason) = result, case .backendError(let message) = reason else {
            return XCTFail("expected backendError, got \(result)")
        }
        XCTAssertTrue(message.contains("dispatch deadline"), "got: \(message)")
        // The deadline emits its own audit entry immediately.
        let tags = sink.snapshot().map(\.outcome)
        XCTAssertTrue(tags.contains(where: {
            if case .failed(let tag) = $0 { return tag == "dispatchDeadline" }
            return false
        }), "expected a dispatchDeadline audit entry, got \(tags)")
    }

    // MARK: - Concurrent serve loop

    /// One connection, a slow call followed by a fast call: the fast
    /// response must come back FIRST. Before the concurrent serve loop
    /// the fast call queued behind the slow one.
    func testSlowToolDoesNotBlockFastToolOnSameConnection() async throws {
        let latch = Latch()
        let router = AIToolRouter(
            tools: [SlowTool(latch: latch), FastTool()],
            auditSink: CapturingAuditSink())
        let client = MCPTestClient(MCPBridgeService(
            router: router,
            identity: .init(name: "Verbinal", version: "1.0.0"),
            services: .init(proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8)),
            approval: .allowAll))
        do {
            try await client.initialize("2024-11-05")
            try await client.send(2, "tools/call", ["name": "slow"])
            try await client.send(3, "tools/call", ["name": "fast"])

            let first = try await client.next()
            XCTAssertEqual(first["id"] as? Int, 3, "the fast call must answer before the slow call")
            await latch.release()
            let second = try await client.next()
            XCTAssertEqual(second["id"] as? Int, 2)
        } catch {
            await latch.release()
            await client.close()
            throw error
        }
        await client.close()
    }

    // MARK: - Retry wall-clock budget

    func testRetryingHonorsOverallBudget() async {
        let attempts = OSAllocatedUnfairLock(initialState: 0)
        let policy = RetryPolicy(
            maxAttempts: 10,
            initialDelay: .milliseconds(50),
            overallBudget: .milliseconds(60))
        do {
            _ = try await retrying(policy) { () async throws -> Int in
                attempts.withLock { $0 += 1 }
                throw URLError(.timedOut) // transient — would retry forever on attempts alone
            }
            XCTFail("expected the transient error to surface")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .timedOut, "\(error)")
        }
        // One, when the machine is so slow that the first try alone spends the budget.
        XCTAssertTrue((1...2).contains(attempts.withLock { $0 }),
                      "wall-clock budget must stop retries long before maxAttempts: \(attempts.withLock { $0 })")
    }
}

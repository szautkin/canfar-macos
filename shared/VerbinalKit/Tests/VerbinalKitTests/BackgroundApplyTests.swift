// SPDX-License-Identifier: MPL-2.0

import XCTest
@testable import VerbinalKit

/// An auto-applied write that outlives its call carries on as a job the
/// agent can follow, instead of looking like a timeout (Windows 1.4.1).
final class BackgroundApplyTests: XCTestCase {

    private struct SaveTool: AITool {
        static let verbClass: VerbClass = .semanticWrite
        static let agentSafe: Bool = true
        let definition = AIToolDefinition.withStaticSchema(
            name: "save_thing", description: "Saves.", schema: #"{"type":"object","properties":{}}"#)
        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
            let proposal = await context.proposals.enqueue(PendingProposal(
                toolName: "save_thing", kind: "save_thing", summary: "Save a thing",
                payload: Data("{}".utf8), origin: context.origin))
            return .proposed(proposal)
        }
    }

    /// Runs the save. With `held`, its apply ends only when the test lets it go; without, at once, and
    /// the call is given time enough to wait for it.
    private func dispatch(held: Latch? = nil, fails: Bool = false, refuses: Bool = false, jobs: ApplyJobRegistry,
                          store: InMemoryProposalStore, audit: CapturingAuditSink = CapturingAuditSink()) async -> ToolResult {
        let hook = AutoApplyHook(
            shouldAutoApply: { _, _ in true },
            apply: { id in
                await held?.wait()
                if fails { throw ProposalApplyError.backendError("disk full") }
                if refuses { throw ProposalApplyError.refused(argument: "exclude", why: "None of the windows holds any of it.") }
                _ = await store.markApplied(id, by: .person)
                return Data(#"{"id":"new-1"}"#.utf8)
            })
        let router = AIToolRouter(tools: [SaveTool()], auditSink: audit, autoApplyHook: hook,
                                  applyJobs: jobs, autoApplyInlineWait: held == nil ? 30 : 0.1)
        return await router.dispatch(
            name: "save_thing", rawArguments: Data("{}".utf8),
            context: AIToolContext(origin: .external(clientID: "t"), proposals: store, budget: ProposalBudget(limit: 8)))
    }

    private func object(_ result: ToolResult) throws -> [String: Any] {
        guard case .data(let bytes) = result else {
            XCTFail("expected data, got \(result)")
            throw CancellationError()
        }
        return try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    }

    func testAQuickApplyAnswersApplied() async throws {
        let body = try object(await dispatch(jobs: ApplyJobRegistry(), store: InMemoryProposalStore()))
        XCTAssertEqual(body["applied"] as? Bool, true)
    }

    func testALongApplyAnswersStillApplyingThenReportsItsOutcome() async throws {
        let jobs = ApplyJobRegistry()
        let apply = Latch()
        let body = try object(await dispatch(held: apply, jobs: jobs, store: InMemoryProposalStore()))
        XCTAssertEqual(body["applied"] as? Bool, false)
        XCTAssertEqual(body["applying"] as? Bool, true)
        let id = try XCTUnwrap(UUID(uuidString: body["jobId"] as? String ?? ""))
        let running = await jobs.job(id)?.status
        XCTAssertEqual(running, .running)

        await apply.release()
        try await waitUntil { await jobs.job(id)?.status != .running }
        let done = await jobs.job(id)
        XCTAssertEqual(done?.status, .succeeded)
        XCTAssertEqual(done?.result.map { String(decoding: $0, as: UTF8.self) }, #"{"id":"new-1"}"#)
    }

    func testALongApplyThatFailsIsReportedNotLost() async throws {
        let jobs = ApplyJobRegistry()
        let apply = Latch()
        let body = try object(await dispatch(held: apply, fails: true, jobs: jobs, store: InMemoryProposalStore()))
        let id = try XCTUnwrap(UUID(uuidString: body["jobId"] as? String ?? ""))
        await apply.release()
        try await waitUntil { await jobs.job(id)?.status != .running }
        let job = await jobs.job(id)
        XCTAssertEqual(job?.status, .failed)
        XCTAssertTrue(job?.message?.contains("disk full") ?? false)
    }

    /// QA 2026-11-17, item 1: a refusal that comes after the inline wait is
    /// reported as one — the argument and why — not as a failed job.
    func testALongApplyThatIsRefusedIsReportedRefusedNotFailed() async throws {
        let jobs = ApplyJobRegistry()
        let apply = Latch()
        let body = try object(await dispatch(held: apply, refuses: true, jobs: jobs, store: InMemoryProposalStore()))
        let id = try XCTUnwrap(UUID(uuidString: body["jobId"] as? String ?? ""))
        await apply.release()
        try await waitUntil { await jobs.job(id)?.status != .running }
        let job = await jobs.job(id)
        XCTAssertEqual(job?.status, .refused)
        XCTAssertEqual(job?.message, "exclude: None of the windows holds any of it.")
    }

    /// An apply that fails after its call answered is settled as one that fails in time: nothing
    /// waits in Pending to fail again, and the audit says how it ended.
    func testALongApplyThatFailsOrIsRefusedIsWithdrawnAndAudited() async throws {
        for (refuses, tag) in [(false, "autoApplyFailed"), (true, "autoApplyRefused")] {
            let jobs = ApplyJobRegistry()
            let store = InMemoryProposalStore()
            let audit = CapturingAuditSink()
            let apply = Latch()
            let body = try object(await dispatch(held: apply, fails: !refuses, refuses: refuses, jobs: jobs,
                                                 store: store, audit: audit))
            let id = try XCTUnwrap(UUID(uuidString: body["jobId"] as? String ?? ""))
            await apply.release()
            try await waitUntil { await jobs.job(id)?.status != .running }
            let state = await store.state(id)
            XCTAssertEqual(state, .withdrawn)
            XCTAssertEqual(audit.snapshot().map(\.outcome), [.proposed(id), .failed(tag: tag)])
        }
    }

    func testALongApplyThatSucceedsIsAuditedApplied() async throws {
        let jobs = ApplyJobRegistry()
        let audit = CapturingAuditSink()
        let apply = Latch()
        let body = try object(await dispatch(held: apply, jobs: jobs, store: InMemoryProposalStore(), audit: audit))
        let id = try XCTUnwrap(UUID(uuidString: body["jobId"] as? String ?? ""))
        await apply.release()
        try await waitUntil { await jobs.job(id)?.status != .running }
        XCTAssertEqual(audit.snapshot().map(\.outcome), [.proposed(id), .applied(id)])
    }

    private final class Ends: @unchecked Sendable {
        private let lock = NSLock()
        private var _failures: [String?] = []
        var failures: [String?] { lock.withLock { _failures } }
        func end(_ failure: String?) { lock.withLock { _failures.append(failure) } }
    }

    private struct SlowToPlan: AITool {
        static let verbClass: VerbClass = .semanticWrite
        static let agentSafe: Bool = true
        let takes: Duration
        let definition = AIToolDefinition.withStaticSchema(
            name: "plan_slowly", description: "Saves.", schema: #"{"type":"object","properties":{}}"#)
        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
            try? await Task.sleep(for: takes)
            return .proposed(await context.proposals.enqueue(PendingProposal(
                toolName: "plan_slowly", kind: "plan_slowly", summary: "Save a thing",
                payload: Data("{}".utf8), origin: context.origin)))
        }
    }

    private func slowPlanned(planning: Duration, answerWait: TimeInterval, ends: Ends) async -> ToolResult {
        let hook = AutoApplyHook(shouldAutoApply: { _, _ in true }, apply: { _ in
            try await Task.sleep(for: .milliseconds(1500))
            throw ProposalApplyError.backendError("disk full")
        })
        let router = AIToolRouter(tools: [SlowToPlan(takes: planning)], auditSink: CapturingAuditSink(),
                                  autoApplyHook: hook, onCarryOn: { _, _, _ in { ends.end($0) } }, answerWait: answerWait)
        return await router.dispatch(
            name: "plan_slowly", rawArguments: Data("{}".utf8),
            context: AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                   budget: ProposalBudget(limit: 8)))
    }

    /// Planning uses up part of the answer wait: the inline wait is what is left of it, so the
    /// job id is still given.
    func testSlowPlanningStillAnswersWithTheJobID() async throws {
        let body = try object(await slowPlanned(planning: .milliseconds(200), answerWait: 1, ends: Ends()))
        XCTAssertEqual(body["applying"] as? Bool, true)
        XCTAssertNotNil(body["jobId"])
    }

    /// Answered before the apply began: the activity bar's task ends with the apply's outcome.
    func testACallAnsweredWhilePlanningEndsWithItsApplysOutcome() async throws {
        let ends = Ends()
        let result = await slowPlanned(planning: .milliseconds(400), answerWait: 0.1, ends: ends)
        guard case .failed(.backendError) = result else { return XCTFail("\(result)") }
        try await waitUntil { !ends.failures.isEmpty }
        XCTAssertTrue(ends.failures.first.flatMap { $0 }?.contains("disk full") ?? false, "\(ends.failures)")
    }

    private func waitUntil(_ done: () async -> Bool) async throws {
        for _ in 0..<500 {
            if await done() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("never happened")
    }

    func testAChangeCanBeClaimedForApplyingOnlyOnce() async {
        let store = InMemoryProposalStore()
        let p = await store.enqueue(PendingProposal(toolName: "t", kind: "k", summary: "s",
                                                    payload: Data("{}".utf8), origin: .user))
        let first = await store.beginApply(p.id)
        let second = await store.beginApply(p.id)
        XCTAssertTrue(first)
        XCTAssertFalse(second, "a second Apply while the first runs would do the work twice")
        let applying = await store.state(p.id)
        XCTAssertEqual(applying, .applying)
        _ = await store.markApplyFailed(p.id, reason: nil)
        let retry = await store.beginApply(p.id)
        XCTAssertTrue(retry, "a failed apply can be tried again")
        _ = await store.markApplied(p.id, by: .person)
        let applied = await store.state(p.id)
        XCTAssertEqual(applied, .applied)
    }

    func testTheRegistryKeepsABoundedHistory() async {
        let jobs = ApplyJobRegistry()
        var first: UUID?
        for i in 0..<(ApplyJobRegistry.capacity + 5) {
            let p = PendingProposal(toolName: "t", kind: "k", summary: "\(i)", payload: Data(), origin: .user)
            if first == nil { first = p.id }
            await jobs.start(p)
            await jobs.succeed(p.id, result: nil)
        }
        let oldest = await jobs.job(first!)
        XCTAssertNil(oldest)
    }

    /// Quick writes must not push a long download out of the list: its outcome would be lost.
    func testARunningJobIsNeverDropped() async {
        let jobs = ApplyJobRegistry()
        func proposal() -> PendingProposal {
            PendingProposal(toolName: "t", kind: "k", summary: "s", payload: Data(), origin: .user)
        }
        let long = proposal()
        await jobs.start(long)
        var quick: [UUID] = []
        for _ in 0..<(ApplyJobRegistry.capacity + 5) {
            let p = proposal()
            quick.append(p.id)
            await jobs.start(p)
            await jobs.succeed(p.id, result: nil)
        }
        await jobs.succeed(long.id, result: nil)
        let kept = await jobs.job(long.id)?.status
        XCTAssertEqual(kept, .succeeded)
        let dropped = await jobs.job(quick[0])
        XCTAssertNil(dropped)
    }

    func testAJobTriedAgainIsTheNewest() async {
        let jobs = ApplyJobRegistry()
        func proposal() -> PendingProposal {
            PendingProposal(toolName: "t", kind: "k", summary: "s", payload: Data(), origin: .user)
        }
        let retried = proposal()
        await jobs.start(retried)
        await jobs.fail(retried.id, message: "no")
        for _ in 0..<(ApplyJobRegistry.capacity - 1) {
            let p = proposal()
            await jobs.start(p)
            await jobs.succeed(p.id, result: nil)
        }
        await jobs.start(retried)
        await jobs.succeed(retried.id, result: Data("{}".utf8))
        await jobs.start(proposal())
        let job = await jobs.job(retried.id)
        XCTAssertEqual(job?.status, .succeeded)
        XCTAssertNil(job?.message)
    }
}

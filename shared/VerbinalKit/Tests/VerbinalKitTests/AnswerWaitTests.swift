// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// Plan 30 L: no answer takes longer than `RequestTimeout.answer` (45 s,
/// the person's decision) — an assistant's client may give up at 60 s —
/// and the work goes on past it, shown, instead of being cut off.
final class AnswerWaitTests: XCTestCase {

    private final class Ran: @unchecked Sendable {
        private let lock = NSLock()
        private var _invocations = 0
        private var _finished = false
        private var _cancelled = false
        private var _carried: [String] = []
        private var _ended: [Bool] = []
        /// What the work waits on: it ends when the test lets it go.
        let latch = Latch()
        var invocations: Int { lock.withLock { _invocations } }
        var finished: Bool { lock.withLock { _finished } }
        var cancelled: Bool { lock.withLock { _cancelled } }
        var carried: [String] { lock.withLock { _carried } }
        var ended: [Bool] { lock.withLock { _ended } }
        func hold() async {
            lock.withLock { _invocations += 1 }
            await latch.wait()
            let cancelled = Task.isCancelled
            lock.withLock {
                _cancelled = cancelled
                _finished = !cancelled
            }
        }
        func carry(_ tool: String) { lock.withLock { _carried.append(tool) } }
        func end(_ ok: Bool) { lock.withLock { _ended.append(ok) } }

        /// Lets the work go after 30 s whatever happens: a router that waited for it then fails its
        /// test rather than hanging it.
        func watchdog() -> Task<Void, Never> {
            Task { [latch] in
                try? await Task.sleep(for: .seconds(30))
                await latch.release()
            }
        }
    }

    private struct SlowTool: AITool {
        static let verbClass: VerbClass = .read
        static let agentSafe: Bool = true
        let ran: Ran
        let definition = AIToolDefinition.withStaticSchema(
            name: "slow", description: "Takes a while", schema: #"{"type":"object","properties":{}}"#)
        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
            await ran.hold()
            return .data(Data("{}".utf8))
        }
    }

    func testTheAnswerComesInTimeAndTheWorkGoesOn() async throws {
        XCTAssertEqual(RequestTimeout.answer, 45)
        let ran = Ran()
        let router = AIToolRouter(
            tools: [SlowTool(ran: ran)], auditSink: CapturingAuditSink(),
            onCarryOn: { tool, _, _ in ran.carry(tool); return { failure in ran.end(failure == nil) } },
            answerWait: 0.15)
        let watchdog = ran.watchdog()
        defer { watchdog.cancel() }
        // The work cannot end yet, so any answer now is the one given at the wait.
        let result = await router.dispatch(name: "slow", rawArguments: Data("{}".utf8), context: context())
        guard case .failed(.backendError(let message)) = result else { return XCTFail("\(result)") }
        XCTAssertTrue(message.contains("slow has not answered in 0 s"), message)
        XCTAssertTrue(message.contains("it carries on in Verbinal, on the activity bar"), message)
        XCTAssertFalse(ran.finished, "not finished yet")

        await ran.latch.release()
        try await eventually("the work carried on to its end") { !ran.ended.isEmpty }
        XCTAssertFalse(ran.cancelled, "the work was not cancelled")
        XCTAssertTrue(ran.finished, "the work was not cut off")
        XCTAssertEqual(ran.carried, ["slow"], "shown while it carried on")
        XCTAssertEqual(ran.ended, [true], "and told when it ended")
    }

    /// The work carried on is shown from when it was called, not from when its answer
    /// was given up: a task begun at 45 s read 74 s when the archive gave up at 120 (plan 74 S-4).
    func testWorkCarriedOnIsShownFromWhenItWasCalled() async throws {
        let ran = Ran()
        let called = Ends()
        let router = AIToolRouter(
            tools: [SlowTool(ran: ran)], auditSink: CapturingAuditSink(),
            onCarryOn: { _, _, since in called.end("\(Date().timeIntervalSince(since))"); return { _ in } },
            answerWait: 0.3)
        let watchdog = ran.watchdog()
        defer { watchdog.cancel() }
        _ = await router.dispatch(name: "slow", rawArguments: Data("{}".utf8), context: context())
        try await eventually("carried on") { !called.failures.isEmpty }
        await ran.latch.release()
        let waited = try XCTUnwrap(called.failures.first.flatMap { $0 }.flatMap(Double.init))
        XCTAssertGreaterThanOrEqual(waited, 0.3, "the call began before its answer was given up")
    }

    func testAQuickAnswerIsNotCarriedOn() async throws {
        let ran = Ran()
        let router = AIToolRouter(
            tools: [SlowTool(ran: ran)], auditSink: CapturingAuditSink(),
            onCarryOn: { tool, _, _ in ran.carry(tool); return { failure in ran.end(failure == nil) } },
            answerWait: 30)
        await ran.latch.release()
        let result = await router.dispatch(name: "slow", rawArguments: Data("{}".utf8), context: context())
        guard case .data = result else { return XCTFail("\(result)") }
        XCTAssertTrue(ran.carried.isEmpty)
    }

    private struct FailingSlowTool: AITool {
        let ran: Ran
        static let verbClass: VerbClass = .read
        static let agentSafe: Bool = true
        let definition = AIToolDefinition.withStaticSchema(
            name: "slowFail", description: "Takes a while, then fails", schema: #"{"type":"object","properties":{}}"#)
        func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
            await ran.hold()
            return .failed(.backendError("the CADC archive search did not answer in time"))
        }
    }

    final class Ends: @unchecked Sendable {
        private let lock = NSLock()
        private var _failures: [String?] = []
        var failures: [String?] { lock.withLock { _failures } }
        func end(_ failure: String?) { lock.withLock { _failures.append(failure) } }
    }

    /// A call that carries on and then fails says why on the activity bar —
    /// not "it ended without an answer" (handout 31).
    func testWorkThatFailsAfterItsAnswerSaysWhy() async throws {
        let ends = Ends()
        let ran = Ran()
        let router = AIToolRouter(
            tools: [FailingSlowTool(ran: ran)], auditSink: CapturingAuditSink(),
            onCarryOn: { _, _, _ in { failure in ends.end(failure) } },
            answerWait: 0.1)
        let watchdog = ran.watchdog()
        defer { watchdog.cancel() }
        _ = await router.dispatch(name: "slowFail", rawArguments: Data("{}".utf8), context: context())
        await ran.latch.release()
        try await eventually("the work's end is told") { !ends.failures.isEmpty }
        XCTAssertEqual(ends.failures, ["the CADC archive search did not answer in time"])
        XCTAssertEqual(ToolFailureReason.authRequired.message, "authRequired", "one with no words keeps its tag")
    }

    // MARK: - A late answer is kept for the repeat (plan 58 E)

    private func context() -> AIToolContext {
        AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 8))
    }

    /// Asked again after it ended, a slow read answers at once with what it
    /// found — it was thrown away before, and the repeat started over.
    func testAReadAskedAgainGetsItsLateAnswer() async throws {
        let ran = Ran()
        let router = AIToolRouter(
            tools: [SlowTool(ran: ran)], auditSink: CapturingAuditSink(),
            onCarryOn: { _, _, _ in { failure in ran.end(failure == nil) } },
            answerWait: 0.15)
        let watchdog = ran.watchdog()
        defer { watchdog.cancel() }
        let first = await router.dispatch(name: "slow", rawArguments: Data("{}".utf8), context: context())
        guard case .failed(.backendError(let message)) = first else { return XCTFail("\(first)") }
        XCTAssertTrue(message.contains("ask again with the same arguments within 10 minutes"), message)
        await ran.latch.release()
        // Its answer is kept before its end is told.
        try await eventually("the first call's end") { !ran.ended.isEmpty }
        let again = await router.dispatch(name: "slow", rawArguments: Data("{ }".utf8), context: context())
        guard case .data = again else { return XCTFail("\(again)") }
        XCTAssertEqual(ran.invocations, 1, "the kept answer, not a new request")
    }

    /// Asked again while the first is still running, it waits for that one
    /// rather than starting another.
    func testAReadAskedAgainWhileRunningWaitsForTheFirst() async throws {
        let ran = Ran()
        let router = AIToolRouter(tools: [SlowTool(ran: ran)], auditSink: CapturingAuditSink(), answerWait: 2)
        let watchdog = ran.watchdog()
        defer { watchdog.cancel() }
        _ = await router.dispatch(name: "slow", rawArguments: Data("{}".utf8), context: context())
        let context = context()
        let second = Task { await router.dispatch(name: "slow", rawArguments: Data("{}".utf8), context: context) }
        // Time for the second to find the first under way; were it later, it would get the kept answer.
        try await Task.sleep(for: .milliseconds(50))
        await ran.latch.release()
        let again = await second.value
        guard case .data = again else { return XCTFail("the first one's answer: \(again)") }
        XCTAssertEqual(ran.invocations, 1, "it was not asked anew")
    }

    func testOnlyAnswersAreKeptNotFailures() async throws {
        let late = LateAnswers()
        let key = LateAnswers.Key(tool: "t", arguments: Data(#"{"b":1,"a":2}"#.utf8))
        XCTAssertTrue(late.begin(key))
        XCTAssertFalse(late.begin(LateAnswers.Key(tool: "t", arguments: Data(#"{"a":2,"b":1}"#.utf8))), "same call, either order")
        late.end(key, result: .failed(.backendError("no")), late: true)
        XCTAssertNil(late.answer(for: key), "a failure is tried again")
        XCTAssertTrue(late.begin(key))
        late.end(key, result: .data(Data("{}".utf8)), late: false)
        XCTAssertNil(late.answer(for: key), "an answer its caller had is not kept")
    }

    func testAKeptAnswerGoesStale() {
        let clock = Locked(Date(timeIntervalSince1970: 0))
        let late = LateAnswers(now: { clock.value })
        let key = LateAnswers.Key(tool: "t", arguments: Data("{}".utf8))
        _ = late.begin(key)
        late.end(key, result: .data(Data("{}".utf8)), late: true)
        XCTAssertNotNil(late.answer(for: key))
        clock.value = clock.value.addingTimeInterval(LateAnswers.keep + 1)
        XCTAssertNil(late.answer(for: key))
    }

    /// Something changed: neither a kept answer nor that of a call already
    /// under way is given after it; a later call's is kept again.
    func testAForgottenAnswerIsNotGiven() {
        let late = LateAnswers()
        let kept = LateAnswers.Key(tool: "kept", arguments: Data("{}".utf8))
        let running = LateAnswers.Key(tool: "running", arguments: Data("{}".utf8))
        _ = late.begin(kept)
        late.end(kept, result: .data(Data("{}".utf8)), late: true)
        _ = late.begin(running)
        late.forget()
        XCTAssertNil(late.answer(for: kept))
        late.end(running, result: .data(Data("{}".utf8)), late: true)
        XCTAssertNil(late.answer(for: running))
        _ = late.begin(running)
        late.end(running, result: .data(Data("{}".utf8)), late: true)
        XCTAssertNotNil(late.answer(for: running))
    }

    func testACancelledWaitEndsAtOnce() async {
        let late = LateAnswers()
        let key = LateAnswers.Key(tool: "t", arguments: Data("{}".utf8))
        XCTAssertTrue(late.begin(key))
        let waiting = Task { await late.wait(for: key, upTo: 3_600) }
        waiting.cancel()
        guard case .stillRunning = await waiting.value else { return XCTFail("cancelled, the call still running") }
        late.end(key, result: .data(Data()), late: false)
    }

    /// The call may end between a repeat finding it under way and waiting for it.
    func testAWaitForACallThatEndedKeepingNothingSaysSo() async {
        let late = LateAnswers()
        let key = LateAnswers.Key(tool: "t", arguments: Data("{}".utf8))
        XCTAssertTrue(late.begin(key))
        late.end(key, result: .failed(.backendError("no")), late: true)
        guard case .notKept = await late.wait(for: key, upTo: 5) else { return XCTFail("it is asked anew") }
    }

    func testArgumentsLeftOutAreTheEmptyObject() {
        XCTAssertEqual(LateAnswers.Key(tool: "t", arguments: Data("null".utf8)),
                       LateAnswers.Key(tool: "t", arguments: Data("{}".utf8)))
    }
}

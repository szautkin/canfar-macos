// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Holds the authoritative table of registered tools and dispatches calls.
///
/// Construction is the *single composition point* — every tool the host
/// app wants to expose is constructed at startup and passed in. After
/// that the table is read-only; new tools can't be registered at runtime
/// (which keeps the surface auditable).
///
/// Concurrency model: actor-isolated state, but the dispatch path runs
/// most of the actual work synchronously (table lookup is cheap; the
/// tool's `invoke` is async and the actor awaits it). Audit emit and
/// budget gating happen *after* the tool returns so a failing budget
/// reservation can withdraw the proposal before we reply to the agent.
public actor AIToolRouter {

    public struct ToolMetadata: Sendable, Equatable {
        public let agentSafe: Bool
        public let verbClass: VerbClass
    }

    private let table: [String: any AITool]
    private let metadata: [String: ToolMetadata]
    private let manifest: [AIToolDefinition]
    private let externalManifest: [AIToolDefinition]
    private let auditSink: any AuditSink
    /// Optional hook installed by the host. When set, the router
    /// consults it for write proposals — `true` means the tool call
    /// returns a synchronous applied result, not a queued proposal.
    /// `nil` preserves the strict proposal-strip flow.
    private let autoApplyHook: AutoApplyHook?
    /// Test seam: overrides `dispatchCeiling(for:)` for every verb class
    /// so the hard-deadline path can be exercised in milliseconds.
    private let dispatchCeilingOverride: TimeInterval?
    /// Fired when an EXTERNAL agent call starts dispatching — before the
    /// tool runs, so a UI "agent is working" indicator shows during slow
    /// and failing calls too (Windows `onAgentDispatchStart` parity).
    /// Best-effort and synchronous; hosts hop to their own actor.
    private let onDispatchStart: (@Sendable (_ toolName: String, _ originLabel: String) -> Void)?
    /// Where an auto-apply that outlives its call is followed.
    private let applyJobs: ApplyJobRegistry
    /// How long an auto-applied write may hold its call before answering
    /// "still applying" with a job id — under the ~60 s a client waits.
    private let autoApplyInlineWait: TimeInterval
    /// Shows a call that is carrying on past its answer — on the activity
    /// bar, in the app — and is told when it ends (plan 30 L).
    /// A call carrying on past its answer: shown, then told how it ended —
    /// nil when it succeeded, else why it failed.
    private let onCarryOn: (@Sendable (_ tool: String, _ origin: String, _ called: Date) async -> (@Sendable (_ failure: String?) async -> Void))?
    /// The longest an assistant waits for an answer: `RequestTimeout.answer`.
    private let answerWait: TimeInterval
    /// A read's answer that came after its caller stopped waiting, for the
    /// repeat (plan 58 E).
    private let lateAnswers = LateAnswers()
    /// Where the router's decisions are recorded: auto-applied or held, the
    /// dispatch ceiling reached (plan 23 A).
    private let decisions: DecisionLog

    public init(
        tools: [any AITool],
        auditSink: any AuditSink = LoggingAuditSink(),
        autoApplyHook: AutoApplyHook? = nil,
        dispatchCeilingOverride: TimeInterval? = nil,
        onDispatchStart: (@Sendable (_ toolName: String, _ originLabel: String) -> Void)? = nil,
        applyJobs: ApplyJobRegistry = ApplyJobRegistry(),
        autoApplyInlineWait: TimeInterval = 40,
        onCarryOn: (@Sendable (_ tool: String, _ origin: String, _ called: Date) async -> (@Sendable (_ failure: String?) async -> Void))? = nil,
        answerWait: TimeInterval = RequestTimeout.answer,
        decisions: DecisionLog = .shared
    ) {
        var table: [String: any AITool] = [:]
        var metadata: [String: ToolMetadata] = [:]
        var manifest: [AIToolDefinition] = []
        var externalManifest: [AIToolDefinition] = []
        for tool in tools {
            let name = tool.name
            precondition(table[name] == nil, "AIToolRouter: duplicate tool name '\(name)'")
            if let problem = ToolInputSchema.problems(in: tool.definition.inputSchema).first {
                preconditionFailure("AIToolRouter[\(name)]: \(problem)")
            }
            table[name] = tool
            let tty = type(of: tool)
            let meta = ToolMetadata(agentSafe: tty.agentSafe, verbClass: tty.verbClass)
            metadata[name] = meta
            manifest.append(tool.definition)
            if meta.agentSafe {
                externalManifest.append(tool.definition)
            }
        }
        self.table = table
        self.metadata = metadata
        self.manifest = manifest
        self.externalManifest = externalManifest
        self.auditSink = auditSink
        self.autoApplyHook = autoApplyHook
        self.dispatchCeilingOverride = dispatchCeilingOverride
        self.onDispatchStart = onDispatchStart
        self.applyJobs = applyJobs
        self.autoApplyInlineWait = autoApplyInlineWait
        self.onCarryOn = onCarryOn
        self.answerWait = answerWait
        self.decisions = decisions
    }

    /// Manifest as seen by an external (MCP) client. Filters out tools
    /// flagged `agentSafe: false`.
    public func externalManifestList() -> [AIToolDefinition] {
        externalManifest
    }

    /// The verb class a registered tool was declared with.
    public func verbClass(of name: String) -> VerbClass? {
        metadata[name]?.verbClass
    }

    /// Hard per-dispatch ceiling by verb class. Deliberately ABOVE every
    /// inner watchdog (`withToolTimeout` reads top out at 120s,
    /// `withApplierTimeout` writes at 600s) so the inner, better-worded
    /// timeouts fire first; this is the backstop for work that ignores
    /// cancellation and defeats the task-group-based watchdogs.
    static func dispatchCeiling(for verbClass: VerbClass) -> TimeInterval {
        switch verbClass {
        case .read, .viewState, .proposalLifecycle, .undo:
            return 150
        case .semanticWrite, .destructive, .standingInstruction:
            return 660
        case .sessionControl:
            // The person's answer is awaited as long as the assistant waits;
            // the assistant's cancel ends it (plan 25).
            return .infinity
        }
    }

    /// Run a tool. The bridge is expected to map a JSON-RPC `tools/call`
    /// onto this method.
    ///
    /// Bounded by a HARD wall-clock deadline (`dispatchCeiling`): at the
    /// deadline the caller gets a typed `backendError` immediately, the
    /// tool task is cancelled and orphaned, and the server stays
    /// responsive. Without this, a non-cancellable wedge (stalled mmap
    /// read, CPU-bound render) held the serve loop for minutes and every
    /// queued request timed out client-side (2026-07-21 Mac QA, F5).
    public func dispatch(
        name: String,
        rawArguments: Data,
        context: AIToolContext
    ) async -> ToolResult {
        await dispatchTraced(name: name, rawArguments: rawArguments, context: context).result
    }

    /// A call, and what it took: its seconds and the requests it made to
    /// CADC and CANFAR, by way of its own trace (plan 23).
    public struct Traced: Sendable {
        public let result: ToolResult
        public let seconds: TimeInterval
        public let trace: RequestTrace
        /// The call's `why`, when its tool takes one: the log's line for the
        /// call says it — a view change's why was kept on nothing the log
        /// shows (plan 74 S-5).
        public let why: String?

        public init(result: ToolResult, seconds: TimeInterval, trace: RequestTrace, why: String? = nil) {
            self.result = result
            self.seconds = seconds
            self.trace = trace
            self.why = why
        }
    }

    /// `dispatch`, with what the call took.
    public func dispatchTraced(
        name: String,
        rawArguments: Data,
        context: AIToolContext
    ) async -> Traced {
        let started = Date()
        let trace = RequestTrace(parent: nil)
        let result = await trace.run { await dispatchUntraced(name: name, rawArguments: rawArguments, context: context) }
        let why = (metadata[name]?.verbClass.takesWhy ?? false) ? Cause.take(from: rawArguments).why : nil
        return Traced(result: result, seconds: Date().timeIntervalSince(started), trace: trace, why: why)
    }

    private func dispatchUntraced(
        name: String,
        rawArguments: Data,
        context: AIToolContext
    ) async -> ToolResult {
        // Pulse the "agent is working" indicator at dispatch START —
        // matching Windows — so the user sees activity during a slow or
        // ultimately-failing call, not only after it completes.
        if case .external = context.origin {
            onDispatchStart?(name, context.origin.label)
        }
        let verbClass = metadata[name]?.verbClass ?? .read
        let ceiling = verbClass == .sessionControl ? .infinity
            : dispatchCeilingOverride ?? Self.dispatchCeiling(for: verbClass)
        let deadlineHit = DeadlineFlag()
        // What an assistant's call sets going is the assistant's (plan 17 A1).
        let initiator: Initiator = context.origin == .user ? .person : .assistant
        // A `why` is the router's, not the tool's: taken off before the tool
        // checks its arguments, and made the call's cause, with the session
        // and the call, for whatever the call records (plan 23 K). Every
        // write publishes it; a view change may give one too, kept the same —
        // it was refused as an unknown argument, and the change with it
        // (plan 74 S-5). A read's is refused, saying why.
        let (arguments, why) = verbClass.takesWhy ? Cause.take(from: rawArguments) : (rawArguments, nil)
        let cause = Cause(why: why, session: context.session, call: context.requestID)
        // When the call began: the activity bar's task for a call carrying on
        // counts from here, not from when its answer was given up (plan 74 S-4).
        let called = Date()
        // The assistant has its answer within `answerWait` (45 s); the work
        // carries on past it — not cut off — and shows on the activity bar
        // until it ends (plan 30 L). Waiting for the person is not work.
        let wait = verbClass == .sessionControl ? .infinity : answerWait
        // A read asked again: its late answer, or the one still running (plan 58 E) —
        // whatever its why.
        let isRead = verbClass == .read
        let key = LateAnswers.Key(tool: name, arguments: arguments)
        if isRead {
            if let kept = lateAnswers.answer(for: key) { return kept }
            // The earlier one may end, with nothing to keep, before this can wait for it: then ask anew.
            while !lateAnswers.begin(key) {
                switch await lateAnswers.wait(for: key, upTo: wait) {
                case .answer(let waited): return waited
                case .notKept: continue
                case .stillRunning:
                    return .failed(.backendError(
                        "\(name) with these arguments is still working, from an earlier call; it carries on in Verbinal, on the activity bar (list_activity): ask again with the same arguments within \(Int(LateAnswers.keep / 60)) minutes for its answer"))
                }
            }
        }
        let late = DeadlineFlag()
        let carried = CarriedOn()
        let origin = context.origin.label
        let result = await Initiator.$current.withValue(initiator) { await Cause.$current.withValue(cause) { await withHardDeadline(
            seconds: wait,
            cancelsWork: false,
            callerCancels: true,
            onDeadline: {
                late.set()
                let detail = self.decisions.deadlineReached(name, after: wait)
                if let onCarryOn = self.onCarryOn {
                    Task { await carried.begin(await onCarryOn(name, origin, called)) }
                }
                let next = isRead
                    ? "ask again with the same arguments within \(Int(LateAnswers.keep / 60)) minutes for its answer"
                    : "when it ends, its outcome shows there and in get_session_log"
                return ToolResult.failed(.backendError(
                    "\(name) has not answered in \(Int(wait)) s — \(detail.isEmpty ? "it is still working" : detail); it carries on in Verbinal, on the activity bar (list_activity): \(next)"))
            },
            work: {
                let result = await withHardDeadline(
                    seconds: ceiling,
                    onDeadline: {
                        deadlineHit.set()
                        let detail = self.decisions.deadlineReached(name, after: ceiling)
                        return ToolResult.failed(.backendError(
                            "\(name) exceeded the \(Int(ceiling))s dispatch deadline — \(detail.isEmpty ? "" : detail + "; ")the app-side operation was asked to cancel and may still be finishing in the background. The server stays responsive; check state with a read tool before retrying."))
                    },
                    work: { await self.dispatchInner(name: name, rawArguments: arguments, context: context) })
                if isRead { self.lateAnswers.end(key, result: result, late: late.value) }
                if case .failed(let reason) = result { await carried.end(failure: reason.message) } else { await carried.end(failure: nil) }
                return result
            }
        ) } }
        if deadlineHit.value {
            emitAudit(name: name, args: rawArguments, context: context,
                      outcome: .failed(tag: "dispatchDeadline"),
                      verbClass: verbClass,
                      durationMS: Int(ceiling * 1000))
        }
        return result
    }

    private func dispatchInner(
        name: String,
        rawArguments: Data,
        context: AIToolContext
    ) async -> ToolResult {
        let started = Date()

        guard let tool = table[name], let meta = metadata[name] else {
            let outcome = AuditOutcome.failed(tag: "unknownTool")
            emitAudit(name: name, args: rawArguments, context: context,
                      outcome: outcome, verbClass: .read,
                      durationMS: msSince(started))
            return .failed(.unknownTarget(name))
        }

        // External-access gate. User-only tools must not be called from
        // the bridge layer (the bridge is supposed to filter via the
        // external manifest, but defence in depth is cheap).
        if case .external = context.origin, !meta.agentSafe {
            let outcome = AuditOutcome.failed(tag: "notAgentSafe")
            emitAudit(name: name, args: rawArguments, context: context,
                      outcome: outcome, verbClass: meta.verbClass,
                      durationMS: msSince(started))
            return .failed(.unknownTarget(name))
        }

        // A read given a why: its own sentence, not "unknown argument(s) ["why"]" (plan 74 S-5).
        if !meta.verbClass.takesWhy, ToolInputSchema.properties(tool.definition.inputSchema)?[Cause.argumentName] == nil,
           ToolInputSchema.argumentObject(in: rawArguments)?[Cause.argumentName] != nil {
            emitAudit(name: name, args: rawArguments, context: context,
                      outcome: .failed(tag: "invalidArgument"), verbClass: meta.verbClass,
                      durationMS: msSince(started))
            return .failed(.invalidArgument("\(name): `why` is for a change, and \(name) changes nothing — call it without one"))
        }
        // A change's text `why` was taken off; one still here is not a text.
        if meta.verbClass.takesWhy, ToolInputSchema.properties(tool.definition.inputSchema)?[Cause.argumentName] == nil,
           ToolInputSchema.argumentObject(in: rawArguments)?[Cause.argumentName] != nil {
            emitAudit(name: name, args: rawArguments, context: context,
                      outcome: .failed(tag: "invalidArgument"), verbClass: meta.verbClass,
                      durationMS: msSince(started))
            return .failed(.invalidArgument("\(name): `why` is a text, one sentence"))
        }

        let arguments: Data
        switch ToolInputSchema.check(schema: tool.definition.inputSchema, arguments: rawArguments) {
        case .accepted(let canonical):
            arguments = canonical
        case .refused(let why):
            let outcome = AuditOutcome.failed(tag: "invalidArgument")
            emitAudit(name: name, args: rawArguments, context: context,
                      outcome: outcome, verbClass: meta.verbClass,
                      durationMS: msSince(started))
            return .failed(.invalidArgument("\(name): \(why)"))
        }

        let result = await tool.invoke(arguments: arguments, context: context)
        let durationMS = msSince(started)

        // Post-dispatch budget gate: writes must reserve a slot. If the
        // budget is exhausted, withdraw the proposal so the user's strip
        // is unaffected.
        switch result {
        case .data, .image:
            // Both are read-tool successes (image = inline bytes); neither needs
            // the write-budget gate.
            emitAudit(name: name, args: rawArguments, context: context,
                      outcome: .data, verbClass: meta.verbClass, durationMS: durationMS)
            return result

        case .proposed(let proposal):
            // viewState bypasses the budget by convention — view-state
            // tools should return `.data`, not `.proposed`.
            switch meta.verbClass {
            case .read, .viewState, .proposalLifecycle, .undo, .sessionControl:
                // Doesn't apply — return as-is (these aren't supposed to
                // produce proposals, but if they do we don't gate them).
                emitAudit(name: name, args: rawArguments, context: context,
                          outcome: .proposed(proposal.id),
                          verbClass: meta.verbClass,
                          durationMS: durationMS)
                return result
            case .semanticWrite, .destructive, .standingInstruction:
                // Auto-apply path: if the host opts this proposal in,
                // run the apply synchronously and return success. The
                // budget gate is bypassed by design — auto-applied
                // writes don't pile up in the strip, so the original
                // "cap pending strip items" rationale doesn't apply.
                let decision = await autoApplyHook?.decide(meta.verbClass, proposal)
                    ?? AutoApplyDecision(appliesAtOnce: false,
                                         rule: AutoApplyPolicy.rule(for: meta.verbClass, appliedAtOnce: false))
                if let hook = autoApplyHook, decision.appliesAtOnce {
                    record(proposal, decision)
                    // The apply records its own outcome, so one that
                    // outlives the call (a 1.6 GB download) is still
                    // reported — by get_job_status — when it ends.
                    let jobs = applyJobs
                    await jobs.start(proposal)
                    let race = await withHardDeadline(
                        seconds: autoApplyInlineWait,
                        cancelsWork: false,
                        onDeadline: { AutoApplyRace.stillApplying },
                        work: {
                            do {
                                let extra = try await hook.apply(proposal.id)
                                await jobs.succeed(proposal.id, result: extra)
                                return AutoApplyRace.applied(extra)
                            } catch let refusal as ProposalApplyError {
                                // Given what it cannot take — a recipe's refusal — is no failed job (QA 2026-11-17).
                                guard case .refused = refusal else {
                                    // Its words, not the Swift value's: `backendError("…")` (QA 79 F-B5b).
                                    await jobs.fail(proposal.id, message: refusal.message)
                                    return AutoApplyRace.failed(refusal.message)
                                }
                                await jobs.refuse(proposal.id, message: refusal.message)
                                return AutoApplyRace.refused(refusal.message)
                            } catch {
                                await jobs.fail(proposal.id, message: errorWords(error))
                                return AutoApplyRace.failed(errorWords(error))
                            }
                        })
                    switch race {
                    case .applied(let extra):
                        emitAudit(name: name, args: rawArguments, context: context,
                                  outcome: .applied(proposal.id),
                                  verbClass: meta.verbClass,
                                  durationMS: msSince(started))
                        let ack = AutoAppliedAck(proposal: proposal, extraJSON: extra)
                        let body = (try? JSONEncoder().encode(ack)) ?? Data()
                        return .data(body)
                    case .failed(let message):
                        // The applier threw — withdraw the optimistic
                        // proposal so a deterministically failing write
                        // can't linger in the queue only to fail again.
                        // Mirrors the budget-cap path below.
                        _ = await context.proposals.withdraw(proposal.id)
                        emitAudit(name: name, args: rawArguments, context: context,
                                  outcome: .failed(tag: "autoApplyFailed"),
                                  verbClass: meta.verbClass,
                                  durationMS: msSince(started))
                        // Its id, for withdraw_proposal and the log (QA 2026-10-15, Q11).
                        return .failed(.backendError(
                            "auto-apply failed, and nothing waits in Pending (proposal \(proposal.id.uuidString)): \(message)"))
                    case .refused(let said):
                        // As a refusal checked before anything is sent: the argument named, and why. Withdrawn, as a
                        // failure is, so it cannot wait in Pending to be refused again.
                        _ = await context.proposals.withdraw(proposal.id)
                        emitAudit(name: name, args: rawArguments, context: context,
                                  outcome: .failed(tag: "autoApplyRefused"),
                                  verbClass: meta.verbClass,
                                  durationMS: msSince(started))
                        return .failed(.invalidArgument(
                            "\(said) Nothing waits in Pending (proposal \(proposal.id.uuidString))."))
                    case .stillApplying:
                        emitAudit(name: name, args: rawArguments, context: context,
                                  outcome: .proposed(proposal.id),
                                  verbClass: meta.verbClass,
                                  durationMS: msSince(started))
                        let ack = StillApplyingAck(proposal: proposal)
                        return .data((try? JSONEncoder().encode(ack)) ?? Data())
                    }
                }

                let accepted = await context.budget.tryAccept(origin: context.origin)
                if accepted {
                    record(proposal, decision)
                    emitAudit(name: name, args: rawArguments, context: context,
                              outcome: .proposed(proposal.id),
                              verbClass: meta.verbClass,
                              durationMS: durationMS)
                    return result
                } else {
                    _ = await context.proposals.withdraw(proposal.id)
                    emitAudit(name: name, args: rawArguments, context: context,
                              outcome: .failed(tag: "perTurnProposalCapExceeded"),
                              verbClass: meta.verbClass, durationMS: durationMS)
                    return .failed(.perTurnProposalCapExceeded(limit: context.budget.limit))
                }
            }

        case .failed(let reason):
            emitAudit(name: name, args: rawArguments, context: context,
                      outcome: .failed(tag: reason.auditTag),
                      verbClass: meta.verbClass, durationMS: durationMS)
            return result
        }
    }

    // MARK: - Internals

    /// Records whether `proposal` applied at once or waits, with the rule.
    private func record(_ proposal: PendingProposal, _ decision: AutoApplyDecision) {
        var cause = Cause.current
        cause.proposal = proposal.id
        decisions.record(decision.appliesAtOnce ? .appliedAtOnce : .heldForPerson,
                         "\"\(proposal.summary)\" \(decision.rule)",
                         subject: proposal.summary, cause: cause)
    }

    private func emitAudit(
        name: String,
        args: Data,
        context: AIToolContext,
        outcome: AuditOutcome,
        verbClass: VerbClass,
        durationMS: Int
    ) {
        let entry = AuditEntry(
            requestID: context.requestID,
            origin: AuditOrigin.from(context.origin),
            originLabel: context.origin.label,
            toolName: name,
            verbClass: verbClass,
            outcome: outcome,
            durationMS: durationMS,
            payloadHash: AuditEntry.payloadHash(of: args)
        )
        auditSink.record(entry)
    }

    private func msSince(_ start: Date) -> Int {
        Int(Date().timeIntervalSince(start) * 1000.0)
    }
}

/// Lock-guarded flag set from the deadline racer (off-actor) and read
/// back on the router after the race resolves.
private final class DeadlineFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    func set() {
        lock.lock()
        flag = true
        lock.unlock()
    }
    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return flag
    }
}

/// How an auto-apply raced its call's deadline.
private enum AutoApplyRace: Sendable {
    case applied(Data?)
    case failed(String)
    /// The argument named and why: the applier's refusal.
    case refused(String)
    case stillApplying
}

/// A call carrying on past its answer: what shows it, told when it ends —
/// whichever of the two comes first (plan 30 L).
final class CarriedOn: @unchecked Sendable {
    private let lock = NSLock()
    private var finish: (@Sendable (String?) async -> Void)?
    /// How it ended: `.some(nil)` succeeded, `.some(why)` failed.
    private var ended: String??

    func begin(_ finish: @escaping @Sendable (String?) async -> Void) async {
        let already: String?? = lock.withLock {
            self.finish = finish
            return ended
        }
        if let already { await finish(already) }
    }

    /// Ended: nil when it succeeded, else why it failed.
    func end(failure: String?) async {
        let finish: (@Sendable (String?) async -> Void)? = lock.withLock {
            ended = .some(failure)
            return self.finish
        }
        await finish?(failure)
    }
}

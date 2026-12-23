// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Tools that operate on the proposal queue itself. verbClass =
/// `.proposalLifecycle` so the router doesn't budget-gate them — the
/// queue is the thing being managed, not a target of new mutations.

// MARK: - list_pending_proposals

struct ListPendingProposalsTool: AITool {
    static let verbClass: VerbClass = .proposalLifecycle
    static let agentSafe: Bool = true

    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable {
        let proposals: [Item]
        struct Item: Encodable, Sendable {
            let id: String
            let toolName: String
            let kind: String
            let summary: String
            /// The reason the proposing assistant gave (plan 23 K).
            let why: String?
            let createdAtISO: String
            /// When it expires unapplied (`PendingProposal.lifetime` after it arrived).
            let expiresAtISO: String
            let originTag: String
            /// Why its last apply failed, when one did.
            let failureReason: String?
            /// When the apply now running began, when one is.
            let applyingSince: String?
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_pending_proposals",
        description: "List proposals currently waiting for user review in the strip. Returns id, the tool that created it, kind, summary, origin, `failureReason` when its last apply failed, `applyingSince` while one runs (an image probe can take ten minutes — list_activity shows how far it has got), and `expiresAtISO` — a proposal nobody applies within 3 hours expires and leaves Pending.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
        let pending = await context.proposals.list(origin: nil)
        var items: [Output.Item] = []
        for p in pending {
            let status = await context.proposals.status(p.id)
            items.append(Output.Item(
                id: p.id.uuidString,
                toolName: p.toolName,
                kind: p.kind,
                summary: p.summary,
                why: p.why,
                createdAtISO: p.createdAt.formatted(.iso8601),
                expiresAtISO: p.expiresAt.formatted(.iso8601),
                originTag: AuditOrigin.from(p.origin).tag,
                failureReason: status.failureReason,
                applyingSince: status.applyingSince?.formatted(.iso8601)
            ))
        }
        do {
            let bytes = try JSONEncoder().encode(Output(proposals: items))
            return .data(bytes)
        } catch {
            return .failed(.backendError(errorWords(error)))
        }
    }
}

// MARK: - get_proposal_state

struct GetProposalStateTool: AITool {
    static let verbClass: VerbClass = .proposalLifecycle
    static let agentSafe: Bool = true

    struct Args: Decodable, Sendable {
        let id: String?
        let proposalId: String?

        var resolvedID: String? {
            let raw = id ?? proposalId
            let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    struct Output: Encodable, Sendable {
        let id: String
        let state: String
        /// Why the last apply failed, while the state is `failed`.
        var failureReason: String?
        /// When the apply began, while the state is `applying`.
        var applyingSince: String?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_proposal_state",
        description: "Look up the lifecycle state of a proposal by `id` or `proposalId` (pending, applying, applied, rejected, withdrawn, failed, expired, unknown). `applying` means it is being applied now, since `applyingSince` (an image probe can take ten minutes; list_activity shows how far it has got); `failed` means the last apply threw — or the app quit while it ran — and the item is still in the strip for retry, with `failureReason` saying why; `expired` means nobody applied it within 3 hours, so it was not applied and has left Pending (remembered for a day). Other outcomes are remembered ~5 min.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "id": { "type": "string", "description": "Proposal UUID." },
            "proposalId": { "type": "string", "description": "Alias of id (same UUID)." }
          },
          "additionalProperties": false
        }
        """#
    )

    func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
        let args: Args
        do {
            args = try decodedArguments(Args.self, from: arguments)
        } catch {
            return .failed(.invalidArgument(ArgumentProblem.said(error)))
        }
        guard let raw = args.resolvedID else {
            return .failed(.invalidArgument("pass id or proposalId"))
        }
        guard let uuid = UUID(uuidString: raw) else {
            return .failed(.invalidArgument("id is not a UUID"))
        }
        let status = await context.proposals.status(uuid)
        do {
            let bytes = try JSONEncoder().encode(Output(id: raw, state: status.state.rawValue,
                                                        failureReason: status.failureReason,
                                                        applyingSince: status.applyingSince?.formatted(.iso8601)))
            return .data(bytes)
        } catch {
            return .failed(.backendError(errorWords(error)))
        }
    }
}

// MARK: - withdraw_proposal

/// Agent retracts its own pending proposal. Same observable effect as
/// reject (gone from the strip, tombstone visible to get_proposal_state)
/// but a different audit category — withdrawn calls indicate the agent
/// self-corrected, vs. rejected calls indicate the user said no.
struct WithdrawProposalTool: AITool {
    static let verbClass: VerbClass = .proposalLifecycle
    static let agentSafe: Bool = true

    struct Args: Decodable, Sendable {
        let id: String
    }

    struct Output: Encodable, Sendable {
        let id: String
        let withdrew: Bool
        /// Proposals this client may still make; a withdrawn one's slot is given back.
        let budgetRemaining: Int
        /// Not withdrawn: where it stands — applied, rejected, withdrawn
        /// (an auto-apply that failed is, at once), expired or unknown (plan 36 2.13).
        var state: String? = nil
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "withdraw_proposal",
        description: "Retract one of your own pending proposals. Only meaningful for a proposal still waiting in Pending — one whose kind the person asks to approve (`get_current_view.permissions`); a kind they allow applies at once, leaving nothing to withdraw. Use when you realised mid-flow that the proposal was wrong; the user no longer sees it in the strip, and its slot in your proposal budget is given back (`budgetRemaining`). Returns withdrew=false, with its `state`, if the id is unknown or already resolved — an auto-apply that failed was withdrawn when it failed, and its error names the proposal.",
        schema: #"""
        {
          "type": "object",
          "required": ["id"],
          "properties": { "id": { "type": "string" } },
          "additionalProperties": false
        }
        """#
    )

    func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
        let args: Args
        do {
            args = try decodedArguments(Args.self, from: arguments)
        } catch {
            return .failed(.invalidArgument(ArgumentProblem.said(error)))
        }
        guard let uuid = UUID(uuidString: args.id) else {
            return .failed(.invalidArgument("id is not a UUID"))
        }
        let pending = await context.proposals.list(origin: nil).first { $0.id == uuid }
        // One's own: this client's, and of this session where both say which.
        if let pending, pending.origin != context.origin
            || (pending.session != nil && context.session != nil && pending.session != context.session) {
            return .failed(.invalidArgument("That proposal is not yours to withdraw: the person can reject it in Pending."))
        }
        let didWithdraw = await context.proposals.withdraw(uuid)
        if didWithdraw, let pending { await context.budget.release(origin: pending.origin) }
        do {
            let bytes = try JSONEncoder().encode(Output(id: args.id, withdrew: didWithdraw,
                                                        budgetRemaining: await context.budget.remaining(for: context.origin),
                                                        state: didWithdraw ? nil : await context.proposals.state(uuid).rawValue))
            return .data(bytes)
        } catch {
            return .failed(.backendError(errorWords(error)))
        }
    }
}

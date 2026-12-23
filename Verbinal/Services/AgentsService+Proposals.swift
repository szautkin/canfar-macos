// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

extension AgentsService {
    // MARK: - Proposal lifecycle (driven by the strip UI)

    /// Apply a pending proposal. Looks up the applier, invokes it, then
    /// marks the proposal applied on success, by `actor` — the person from
    /// Pending, auto-apply, or an agent's background start — which the
    /// applied event and the activity feed keep. Surfaces typed errors.
    func applyProposal(_ id: UUID, by actor: ApplyActor) async throws {
        _ = try await applyProposalReturningResult(id, by: actor)
    }

    /// Same as `applyProposal`, but returns extra JSON for the auto-apply
    /// ack when the applier is a `ResultReportingApplier`.
    func applyProposalReturningResult(_ id: UUID, by actor: ApplyActor) async throws -> Data? {
        try await apply(try await claimApply(id), by: actor)
    }

    /// A pending proposal this caller alone may now apply.
    struct ClaimedApply: Sendable {
        let proposal: PendingProposal
        let applier: any ProposalApplier
    }

    /// Claims a pending proposal for applying: one apply per change, as a
    /// second Apply (or an agent's background start) while the first runs
    /// would do the work twice. The claim must be applied.
    func claimApply(_ id: UUID) async throws -> ClaimedApply {
        await registering?.value
        let pending = await proposals.list(origin: nil)
        guard let proposal = pending.first(where: { $0.id == id }) else {
            throw ProposalApplyError.backendError("proposal not pending: \(id)")
        }
        guard let applier = await applierRegistry.applier(for: proposal.kind) else {
            throw ProposalApplyError.noApplierForKind(proposal.kind)
        }
        guard await proposals.beginApply(id) else {
            throw ProposalApplyError.backendError("\(proposal.kind) is already being applied")
        }
        applyingIDs.insert(id)
        return ClaimedApply(proposal: proposal, applier: applier)
    }

    /// Applies what `claimApply` claimed.
    func apply(_ claimed: ClaimedApply, by actor: ApplyActor) async throws -> Data? {
        let proposal = claimed.proposal, applier = claimed.applier
        let id = proposal.id
        defer { applyingIDs.remove(id) }
        let extra: Data?
        let retry = failedBefore.contains(id)
        do {
            // The change is the assistant's, whoever approved it (plan 17 A1),
            // its cause is the proposal's — its why, its call and session, and
            // who applied it (plan 23 K) — and it is recorded here, once, for
            // every kind of change an assistant makes (plan 23 C).
            extra = try await Initiator.$current.withValue(.assistant) {
                try await changes.applying(proposal, by: actor) {
                    try await ApplyAttempt.$isRetry.withValue(retry) {
                        try await ApplyAttempt.$proposed.withValue(proposal.createdAt) {
                            if let reporting = applier as? any ResultReportingApplier {
                                return try await reporting.applyReturningResult(proposal)
                            }
                            try await applier.apply(proposal)
                            return nil
                        }
                    }
                }
            }
        } catch {
            // It may have changed something before it failed.
            forgetLateAnswers()
            // The reason stays on the proposal, for the strip and
            // get_proposal_state, however the apply was started (QA N7).
            let failure = error as? ProposalApplyError ?? .backendError(errorWords(error))
            failedBefore.insert(id)
            _ = await proposals.markApplyFailed(id, reason: failure.message)
            await refreshPending()
            throw failure
        }
        forgetLateAnswers()
        _ = await proposals.markApplied(id, by: actor)
        activityStore.markApplied(forProposal: id, by: actor)
        // What it made is an assistant's; what it removed is gone (plan 30 A6).
        onApplied?(proposal, extra)
        forget(id)
        if actor != .person {
            if followAgentActivity,
               let target = Self.navigationTarget(forKind: proposal.kind),
               let nav = navigator {
                await nav(target)
            }
        }
        await refreshPending()
        return extra
    }

    /// The proposals waiting for the person, each with what holds it (plan
    /// 23 L3, plan 30 W3): their setting for its kind, or a failed apply to
    /// try again. One being applied is not waiting: it is a running task.
    func waitingProposals() async -> [(proposal: PendingProposal, waits: String)] {
        var waiting: [(PendingProposal, String)] = []
        for proposal in await proposals.list(origin: nil) {
            switch await proposals.state(proposal.id) {
            case .applying:
                continue
            case .failed:
                waiting.append((proposal, "failed when it was applied; it waits for the person to try again or discard it"))
            default:
                waiting.append((proposal, Self.waitingRule(proposal, kind: kind(of: proposal), permissions: permissions)))
            }
        }
        return waiting
    }

    /// Why a proposal still in Pending waits: the person asks to approve its
    /// kind — or allowed it only after it was proposed.
    nonisolated static func waitingRule(_ proposal: PendingProposal, kind: ChangeKind? = nil,
                                        permissions: ChangePermissions) -> String {
        let kind = kind ?? ChangeCatalog.kind(of: proposal)
        return permissions.allows(kind)
            ? "waits in Pending: it was proposed before the person allowed \"\(kind.title)\"; they apply it, or start_background_apply can"
            : AutoApplyPolicy.rule(forChange: kind, appliedAtOnce: false)
    }

    /// Reject a pending proposal — sets the tombstone and removes it
    /// from the queue. Idempotent; safe to call after apply.
    func rejectProposal(_ id: UUID) async {
        // Snapshot the proposal *before* we mark it rejected so the
        // activity feed entry carries the kind/summary/origin that the
        // tombstoned proposal would otherwise drop.
        let snapshot = await proposals.list(origin: nil).first(where: { $0.id == id })
        // False while it is being applied: then nothing was rejected.
        if await proposals.markRejected(id), let snapshot {
            activityStore.append(.rejected(proposal: snapshot))
            forget(id)
        }
        await refreshPending()
    }

    /// Reads kept for a repeat may predate a change: none is given after it.
    func forgetLateAnswers() {
        router?.forgetLateAnswers()
    }

    /// Refresh the @Observable `pendingProposals` snapshot from the
    /// store. Called after lifecycle transitions; the strip rebinds.
    func refreshPending() async {
        let earlier = refreshing
        let next = Task { [weak self] in
            await earlier?.value
            await self?.readPending()
        }
        refreshing = next
        await next.value
    }

    private func readPending() async {
        let snapshot = await proposals.list(origin: nil)
        var failures: [UUID: String] = [:]
        for proposal in snapshot {
            if let reason = await proposals.failureReason(proposal.id) { failures[proposal.id] = reason }
        }
        applyFailures = failures
        // What left Pending by waiting out its time goes into History.
        let still = Set(snapshot.map(\.id))
        for gone in pendingProposals where !still.contains(gone.id) {
            if await proposals.state(gone.id) == .expired { activityStore.append(.expired(proposal: gone)) }
            forget(gone.id)
        }
        pendingProposals = snapshot
    }

    /// Drops what was kept of a proposal that has left Pending.
    private func forget(_ id: UUID) {
        resolvedKinds[id] = nil
        failedBefore.remove(id)
    }
}

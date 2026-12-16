// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O2 (GateOracleTests, NewFilesOracleTests): read docs/oracles.md before changing it.

import Foundation
import VerbinalKit

/// The gate: whether an assistant's change applies at once or waits in Pending.
extension AgentsService {
    /// The router's gate: what the person allows, kind by kind (plan 30 A),
    /// applies at once; the rest waits in Pending for them. The server's,
    /// and a test's that drives calls as an assistant's go (plan 95 O2).
    func autoApplyHook() -> AutoApplyHook {
        AutoApplyHook(
            decide: { [weak self] _, proposal in
                guard let self else {
                    return AutoApplyDecision(appliesAtOnce: false, rule: "waits in Pending: Verbinal is closing")
                }
                return await self.decide(proposal)
            },
            apply: { [weak self] id in
                guard let self else {
                    throw ProposalApplyError.backendError("AgentsService deallocated")
                }
                return try await self.applyProposalReturningResult(id, by: .autoApply)
            }
        )
    }

    /// Whether an assistant's change applies at once: its kind, by what it
    /// acts on, and the person's setting for that kind.
    fileprivate func decide(_ proposal: PendingProposal) async -> AutoApplyDecision {
        let kind = await resolveKind(proposal)
        return ChangeCatalog.endedSessionDecision(proposal) ?? ChangeCatalog.decision(kind: kind, permissions: permissions)
    }
}

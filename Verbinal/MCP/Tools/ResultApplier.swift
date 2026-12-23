// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Applies an assistant's proposal by `result`, and answers with what it
/// did: the file written on this Mac — a figure (`export_fits_figure`,
/// `export_cube_figure`, `export_spectrum`), which before could be found
/// only by listing Downloads (QA N8) — or a note of where a Spec Viewer
/// project was written or removed.
struct ResultApplier<Request: Decodable & Sendable>: ProposalApplier, ResultReportingApplier {
    let kind: String
    /// What the answer says of the write: the file on this Mac, or a note.
    let result: @Sendable (Request) async throws -> AutoAppliedAck.Extra
    let activity: AgentActivityStore

    /// `run` returns the written file's path.
    init(kind: String, run: @escaping @Sendable (Request) async throws -> String, activity: AgentActivityStore) {
        self.init(kind: kind, result: { AutoAppliedAck.Extra(file: try await run($0)) }, activity: activity)
    }

    init(kind: String, result: @escaping @Sendable (Request) async throws -> AutoAppliedAck.Extra, activity: AgentActivityStore) {
        self.kind = kind
        self.result = result
        self.activity = activity
    }

    func applyReturningResult(_ proposal: PendingProposal) async throws -> Data {
        let request = try JSONDecoder().decode(Request.self, from: proposal.payload)
        let extra: AutoAppliedAck.Extra
        do {
            extra = try await result(request)
        } catch let pa as ProposalApplyError {
            throw pa
        } catch let f as ToolFailureReason {
            // A refusal of what was asked is one, not a failure of ours.
            if case .invalidArgument(let why) = f { throw ProposalApplyError.refused(argument: kind, why: why) }
            throw ProposalApplyError.backendError(f.message)
        } catch {
            throw ProposalApplyError.backendError("\(kind) failed: \(Problem(error).message)")
        }
        await MainActor.run { activity.append(.applied(proposal: proposal, kind: kind)) }
        return (try? JSONEncoder().encode(extra)) ?? Data()
    }
}

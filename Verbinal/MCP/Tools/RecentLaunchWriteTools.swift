// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// The Portal's Recent Launches: a row's Remove and the list's Clear, which no
// tool did (QA 80, 80-Z-8). The list is this Mac's; no session is touched.

// MARK: - remove_recent_launch (destructive)

struct RemoveRecentLaunchTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive

    struct Args: Decodable, Sendable {
        let id: String
    }

    struct Payload: Codable, Sendable {
        let id: String
    }

    /// The name of the launch listed with `id`; nil when none is.
    var launch: @Sendable (_ id: String) async -> String? = { _ in nil }

    let definition = AIToolDefinition.withStaticSchema(
        name: "remove_recent_launch",
        description: "Remove one launch from the Portal's Recent Launches, as its Remove button does: the row goes from the list on this Mac. No session is stopped or deleted — `delete_session` does that. `id` is an entry's from `list_recent_launches`; an id it does not list is refused.",
        schema: #"""
        {
          "type": "object",
          "required": ["id"],
          "properties": { "id": { "type": "string", "description": "The launch's id, from list_recent_launches." } },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        guard UUID(uuidString: args.id) != nil else {
            throw ToolFailureReason.invalidArgument("id is not a launch's id: list_recent_launches gives them")
        }
        guard let name = await launch(args.id) else {
            throw ToolFailureReason.unknownTarget("No recent launch \(args.id): list_recent_launches lists them")
        }
        return try ProposalPlan.encoding(
            kind: "remove_recent_launch",
            summary: "Remove the launch “\(name)” from Recent Launches on this Mac",
            payload: Payload(id: args.id))
    }
}

// MARK: - clear_recent_launches (destructive)

struct ClearRecentLaunchesTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive

    typealias Args = EmptyArgs

    struct Payload: Codable, Sendable {}

    let definition = AIToolDefinition.withStaticSchema(
        name: "clear_recent_launches",
        description: "Empty the Portal's Recent Launches, as its Clear button does: every row goes from the list on this Mac. No session is stopped or deleted.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: EmptyArgs, context: AIToolContext) async throws -> ProposalPlan {
        try ProposalPlan.encoding(kind: "clear_recent_launches", summary: "Empty Recent Launches on this Mac", payload: Payload())
    }
}

// MARK: - Appliers

struct RemoveRecentLaunchApplier: ProposalApplier {
    let kind = "remove_recent_launch"
    let store: RecentLaunchStore
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        let payload = try JSONDecoder().decode(RemoveRecentLaunchTool.Payload.self, from: proposal.payload)
        let id = UUID(uuidString: payload.id)
        try await MainActor.run {
            guard let launch = store.launches.first(where: { $0.id == id }) else {
                throw ProposalApplyError.backendError("That launch is no longer in Recent Launches")
            }
            store.remove(launch)
            activity.append(.applied(proposal: proposal, kind: kind))
        }
    }
}

struct ClearRecentLaunchesApplier: ProposalApplier {
    let kind = "clear_recent_launches"
    let store: RecentLaunchStore
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        await MainActor.run {
            store.clear()
            activity.append(.applied(proposal: proposal, kind: kind))
        }
    }
}

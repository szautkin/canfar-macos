// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - rename_recent_search

/// Rename an entry in the Recent Searches panel.
struct RenameRecentSearchTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite

    struct Args: Decodable, Sendable {
        let id: String
        let name: String
    }

    struct Payload: Codable, Sendable {
        let id: String
        let name: String
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "rename_recent_search",
        description: "Rename a Recent Searches entry (by id from `list_recent_searches`) — the panel's inline rename.",
        schema: #"""
        {
          "type": "object",
          "required": ["id", "name"],
          "properties": {
            "id":   { "type": "string", "description": "UUID string of the recent search." },
            "name": { "type": "string", "minLength": 1 }
          },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        guard UUID(uuidString: args.id) != nil else {
            throw ToolFailureReason.invalidArgument("id is not a UUID")
        }
        let name = args.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            throw ToolFailureReason.invalidArgument("name is empty")
        }
        return try ProposalPlan.encoding(
            kind: "rename_recent_search",
            summary: "Rename recent search to '\(name)'",
            payload: Payload(id: args.id, name: name)
        )
    }
}

// MARK: - remove_recent_search (destructive)

struct RemoveRecentSearchTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive

    struct Args: Decodable, Sendable {
        let id: String
    }

    struct Payload: Codable, Sendable {
        let id: String
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "remove_recent_search",
        description: "Remove one Recent Searches entry by id.",
        schema: #"""
        {
          "type": "object",
          "required": ["id"],
          "properties": { "id": { "type": "string", "description": "UUID string of the recent search." } },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        guard UUID(uuidString: args.id) != nil else {
            throw ToolFailureReason.invalidArgument("id is not a UUID")
        }
        return try ProposalPlan.encoding(
            kind: "remove_recent_search",
            summary: "Remove recent search \(args.id)",
            payload: Payload(id: args.id)
        )
    }
}

// MARK: - clear_recent_searches (destructive)

struct ClearRecentSearchesTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive

    typealias Args = EmptyArgs

    struct Payload: Codable, Sendable {}

    let definition = AIToolDefinition.withStaticSchema(
        name: "clear_recent_searches",
        description: "Remove ALL Recent Searches entries — the panel's Clear All.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: EmptyArgs, context: AIToolContext) async throws -> ProposalPlan {
        try ProposalPlan.encoding(
            kind: "clear_recent_searches",
            summary: "Clear all recent searches",
            payload: Payload()
        )
    }
}

// MARK: - Appliers

/// Runs when the user clicks Apply on a `rename_recent_search` proposal
/// (or immediately when auto-apply is on).
struct RenameRecentSearchApplier: ProposalApplier {
    let kind = "rename_recent_search"
    let store: RecentSearchStore
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        let payload = try JSONDecoder().decode(RenameRecentSearchTool.Payload.self, from: proposal.payload)
        guard let id = UUID(uuidString: payload.id) else {
            throw ProposalApplyError.backendError("invalid id")
        }
        try await MainActor.run {
            guard let existing = store.searches.first(where: { $0.id == id }) else {
                throw ProposalApplyError.backendError("recent search not found: \(id)")
            }
            store.rename(existing, to: payload.name)
            activity.append(.applied(proposal: proposal, kind: kind))
        }
    }
}

struct RemoveRecentSearchApplier: ProposalApplier {
    let kind = "remove_recent_search"
    let store: RecentSearchStore
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        let payload = try JSONDecoder().decode(RemoveRecentSearchTool.Payload.self, from: proposal.payload)
        guard let id = UUID(uuidString: payload.id) else {
            throw ProposalApplyError.backendError("invalid id")
        }
        try await MainActor.run {
            guard let existing = store.searches.first(where: { $0.id == id }) else {
                throw ProposalApplyError.backendError("recent search not found: \(id)")
            }
            store.remove(existing)
            activity.append(.applied(proposal: proposal, kind: kind))
        }
    }
}

struct ClearRecentSearchesApplier: ProposalApplier {
    let kind = "clear_recent_searches"
    let store: RecentSearchStore
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        await MainActor.run {
            store.clear()
            activity.append(.applied(proposal: proposal, kind: kind))
        }
    }
}

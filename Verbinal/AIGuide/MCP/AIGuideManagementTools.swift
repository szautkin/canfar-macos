// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// AI Guide management tools — the AI Guide screen's actions as tools
/// (Windows parity). An agent re-wording its own tool surface is a
/// meaningful act, so every mutation here is proposal-gated like any
/// other write: with auto-apply off the user approves each change in
/// the strip; guide names are validated against the live tool table so
/// a guide can never shadow a built-in tool.

// MARK: - list_guide_tools

struct ListGuideToolsTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable {
        let entries: [Entry]
        struct Entry: Encodable, Sendable {
            let id: String
            let name: String
            let description: String
            let hasBody: Bool
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "list_guide_tools",
        description: "List the user-authored AI Guide tools (stored instruction snippets exposed to agents as read-only tools): id, name, description, and whether a body is stored.",
        schema: #"""
        { "type": "object", "properties": {}, "additionalProperties": false }
        """#
    )

    let snapshot: @Sendable () async -> [Output.Entry]

    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output {
        Output(entries: await snapshot())
    }
}

// MARK: - set_tool_description / clear_tool_description

struct SetToolDescriptionTool: JSONWriteTool {
    static let verbClass: VerbClass = .standingInstruction

    typealias Args = Payload
    struct Payload: Codable, Sendable {
        let toolName: String
        let description: String
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "set_tool_description",
        description: "Override how another tool is advertised in tools/list (the AI Guide's per-tool 'Your description'). The override applies on the agent's next tools/list. Proposal-gated; the tool must exist.",
        schema: #"""
        {
          "type": "object",
          "required": ["toolName", "description"],
          "properties": {
            "toolName": { "type": "string", "description": "Exact name of an existing tool." },
            "description": { "type": "string", "description": "Replacement description text." }
          },
          "additionalProperties": false
        }
        """#
    )

    /// The tools there are, asked before anything waits (QA 79, 79-W-1).
    var toolNames: @Sendable () async -> Set<String> = { [] }

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let name = args.toolName.trimmingCharacters(in: .whitespaces)
        let desc = args.description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw ToolFailureReason.invalidArgument("toolName is empty") }
        guard !desc.isEmpty else { throw ToolFailureReason.invalidArgument("description is empty") }
        _ = try refusedBeforeItWaits { try AIGuideService.checkedDescription(desc) }
        guard await toolNames().contains(name) else {
            throw ToolFailureReason.unknownTarget("No tool is named '\(name)': tools/list gives their names")
        }
        return try ProposalPlan.encoding(
            kind: "set_tool_description",
            summary: "Override the advertised description of '\(name)'",
            payload: Payload(toolName: name, description: desc)
        )
    }
}

struct ClearToolDescriptionTool: JSONWriteTool {
    static let verbClass: VerbClass = .standingInstruction

    typealias Args = Payload
    struct Payload: Codable, Sendable { let toolName: String }

    let definition = AIToolDefinition.withStaticSchema(
        name: "clear_tool_description",
        description: "Revert a tool's advertised description to its built-in default (removes the AI Guide override). Proposal-gated.",
        schema: #"""
        {
          "type": "object",
          "required": ["toolName"],
          "properties": { "toolName": { "type": "string" } },
          "additionalProperties": false
        }
        """#
    )

    /// The tools there are, and those with a description of the person's:
    /// one of a tool since gone can still be cleared.
    var toolNames: @Sendable () async -> Set<String> = { [] }
    var overriddenNames: @Sendable () async -> Set<String> = { [] }

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let name = args.toolName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw ToolFailureReason.invalidArgument("toolName is empty") }
        let known = await toolNames().union(overriddenNames())
        guard known.contains(name) else {
            throw ToolFailureReason.unknownTarget("No tool is named '\(name)': tools/list gives their names")
        }
        return try ProposalPlan.encoding(
            kind: "clear_tool_description",
            summary: "Revert '\(name)' to its built-in description",
            payload: Payload(toolName: name)
        )
    }
}

// MARK: - add / update / delete guide tools

/// The store's own checks, asked before anything waits (QA 79).
private func refusedBeforeItWaits<T>(_ check: () throws -> T) throws -> T {
    do { return try check() } catch let error as AIGuideError {
        throw ToolFailureReason.invalidArgument(error.localizedDescription)
    }
}

/// A guide's name may not be a tool's: it would hide that tool. Asked
/// before anything waits — a guide named describe_app waited in Pending,
/// to be refused only when the person approved it (QA 79, 79-W-1).
enum GuideName {
    static func check(_ name: String, against tools: Set<String>) throws {
        let slug = AIGuideService.slug(name.trimmingCharacters(in: .whitespaces))
        guard !slug.isEmpty else {
            throw ToolFailureReason.invalidArgument(AIGuideError.nameEmpty.localizedDescription)
        }
        guard !tools.contains(slug) else {
            throw ToolFailureReason.invalidArgument("'\(slug)' is a tool's name: a guide named so would hide that tool. Name it otherwise.")
        }
    }
}

struct AddGuideToolTool: JSONWriteTool {
    static let verbClass: VerbClass = .standingInstruction

    /// The tools there are, for a name that would be one of them.
    var toolNames: @Sendable () async -> Set<String> = { [] }

    /// A guide by its name, for a name already taken.
    var findGuide: @Sendable (_ name: String) async -> UUID? = { _ in nil }

    typealias Args = Payload
    struct Payload: Codable, Sendable {
        let name: String
        let description: String
        let body: String?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "add_guide_tool",
        description: "Create a read-only 'guide' tool that stores instructions for future agent sessions (name, description, optional body returned when the guide is invoked). Names must not collide with built-in tools. Proposal-gated.",
        schema: #"""
        {
          "type": "object",
          "required": ["name", "description"],
          "properties": {
            "name": { "type": "string", "description": "snake_case tool name for the guide." },
            "description": { "type": "string" },
            "body": { "type": "string", "description": "Text returned when the guide tool is called." }
          },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let name = args.name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw ToolFailureReason.invalidArgument("name is empty") }
        let desc = args.description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !desc.isEmpty else { throw ToolFailureReason.invalidArgument("description is empty") }
        try GuideName.check(name, against: await toolNames())
        _ = try refusedBeforeItWaits { try AIGuideService.checkedDescription(desc) }
        let body = try refusedBeforeItWaits { try AIGuideService.checkedBody(args.body) }
        guard await findGuide(AIGuideService.slug(name)) == nil else {
            throw ToolFailureReason.invalidArgument(AIGuideError.nameTaken.localizedDescription)
        }
        return try ProposalPlan.encoding(
            kind: "add_guide_tool",
            summary: "Add guide tool '\(name)'",
            payload: Payload(name: name, description: desc, body: body)
        )
    }
}

struct UpdateGuideToolTool: JSONWriteTool {
    static let verbClass: VerbClass = .standingInstruction

    typealias Args = Payload
    struct Payload: Codable, Sendable {
        let id: String
        let name: String
        let description: String
        let body: String?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "update_guide_tool",
        description: "Update a user-authored guide tool by its id or its name (name, description, body — list_guide_tools gives both). Proposal-gated.",
        schema: #"""
        {
          "type": "object",
          "required": ["id", "name", "description"],
          "properties": {
            "id": { "type": "string" },
            "name": { "type": "string" },
            "description": { "type": "string" },
            "body": { "type": "string" }
          },
          "additionalProperties": false
        }
        """#
    )

    /// A guide by its name, for an `id` that is one (plan 36 1.5).
    var findGuide: @Sendable (_ name: String) async -> UUID? = { _ in nil }

    /// Whether a guide with this id is there.
    var guideExists: @Sendable (_ id: UUID) async -> Bool = { _ in true }

    /// The tools there are, for a name that would be one of them.
    var toolNames: @Sendable () async -> Set<String> = { [] }

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let id = try await GuideReference.id(args.id, lookup: findGuide, exists: guideExists)
        let name = args.name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { throw ToolFailureReason.invalidArgument("name is empty") }
        let desc = args.description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !desc.isEmpty else { throw ToolFailureReason.invalidArgument("description is empty") }
        try GuideName.check(name, against: await toolNames())
        _ = try refusedBeforeItWaits { try AIGuideService.checkedDescription(desc) }
        let body = try refusedBeforeItWaits { try AIGuideService.checkedBody(args.body) }
        if let taken = await findGuide(AIGuideService.slug(name)), taken != UUID(uuidString: id) {
            throw ToolFailureReason.invalidArgument(AIGuideError.nameTaken.localizedDescription)
        }
        return try ProposalPlan.encoding(
            kind: "update_guide_tool",
            summary: "Update guide tool '\(name)'",
            payload: Payload(id: id, name: name, description: desc, body: body)
        )
    }
}

struct DeleteGuideToolTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive

    typealias Args = Payload
    struct Payload: Codable, Sendable { let id: String }

    let definition = AIToolDefinition.withStaticSchema(
        name: "delete_guide_tool",
        description: "Permanently delete a user-authored guide tool by its id or its name (list_guide_tools gives both).",
        schema: #"""
        {
          "type": "object",
          "required": ["id"],
          "properties": { "id": { "type": "string" } },
          "additionalProperties": false
        }
        """#
    )

    /// A guide by its name, for an `id` that is one (plan 36 1.5).
    var findGuide: @Sendable (_ name: String) async -> UUID? = { _ in nil }

    /// Whether a guide with this id is there.
    var guideExists: @Sendable (_ id: UUID) async -> Bool = { _ in true }

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let id = try await GuideReference.id(args.id, lookup: findGuide, exists: guideExists)
        return try ProposalPlan.encoding(
            kind: "delete_guide_tool",
            summary: "Delete guide tool \(args.id.trimmingCharacters(in: .whitespacesAndNewlines))",
            payload: Payload(id: id)
        )
    }
}

/// A guide as an assistant names it: its id, or its name, as
/// list_guide_tools gives both (plan 36 1.5).
enum GuideReference {
    static func id(_ raw: String, lookup: @Sendable (String) async -> UUID?,
                   exists: @Sendable (UUID) async -> Bool) async throws -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = UUID(uuidString: text) {
            guard await exists(id) else {
                throw ToolFailureReason.unknownTarget("no guide has the id '\(text)'; list_guide_tools gives each guide's id and name")
            }
            return text
        }
        if let found = await lookup(text) { return found.uuidString }
        throw ToolFailureReason.invalidArgument("no guide '\(ToolFailureReason.clip(text, max: 60))'; list_guide_tools gives each guide's id and name")
    }
}

// MARK: - Appliers

/// All five appliers delegate to a single injected mutation closure so the
/// MainActor `AIGuideService` calls (and the built-in-name shadow check)
/// live in one place in the AppState wiring.
struct AIGuideMutationApplier: ProposalApplier {
    let kind: String
    /// Decodes the payload itself (kind-specific) and performs the mutation.
    let mutate: @Sendable (PendingProposal) async throws -> Void
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        do {
            try await mutate(proposal)
        } catch let pa as ProposalApplyError {
            throw pa
        } catch {
            throw ProposalApplyError.backendError("AI Guide update failed: \(error.localizedDescription)")
        }
        await MainActor.run { activity.append(.applied(proposal: proposal, kind: kind)) }
    }
}

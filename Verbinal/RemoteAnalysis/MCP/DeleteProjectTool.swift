// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// `delete_project`: a project and its runs, where it is kept — a removal,
/// by place (plan 67 phase 2b). Never what an assistant made, whoever made
/// the project: it can hold the person's runs.
struct DeleteProjectTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive
    typealias Args = SpecProjectTools.EntryArgs

    /// The proposal: the project, where it is kept, and what goes with it.
    struct Request: Codable, Sendable, Equatable {
        let name: String
        let place: SpecProjectPlace
    }
    typealias Payload = Request

    let definition = AIToolDefinition.withStaticSchema(
        name: "delete_project",
        description: "Delete a project, as the person's Delete Project… does: its project.json and its analysis runs with their results, where it is kept — in the person's CANFAR storage (Verbinal-Analysis/<name>/), and this Mac's copy of it, or on this Mac. The files it refers to are never deleted, nor their marks: remove_from_project takes one out, and deleting a file is the person's, in Research or Storage. Not offline: storage is asked first. Give `place` when two projects share a name (list_projects). The summary says what goes. Proposal-gated: a removal, of the kind of where it is kept.",
        schema: #"""
        {
          "type": "object",
          "required": ["name"],
          "properties": {
            "name": { "type": "string", "minLength": 1 },
            "place": { "type": "string", "enum": ["storage", "mac"] }
          },
          "additionalProperties": false
        }
        """#)

    /// The project named and what deleting it removes, as the store says it.
    let prepare: @Sendable (Args) async throws -> SpecProjectStore.Deletion

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let deletion = try await prepare(args)
        let from = deletion.places.count > 1 ? "your CANFAR storage and this Mac"
            : deletion.entry.place == .storage ? "your CANFAR storage" : "this Mac"
        let runs = "its \(deletion.runs) run\(deletion.runs == 1 ? "" : "s")"
        let kept = "the \(deletion.references) file\(deletion.references == 1 ? "" : "s") it refers to stay\(deletion.references == 1 ? "s" : "")"
        return try ProposalPlan.encoding(kind: "delete_project",
                                         summary: "Delete the project “\(deletion.title)” and \(runs) from \(from); \(kept)",
                                         payload: Request(name: deletion.entry.name, place: deletion.entry.place))
    }
}

extension AppState {
    func makeDeleteProjectTool() -> DeleteProjectTool {
        DeleteProjectTool { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            let store = await MainActor.run { self.projectSession.projects }
            await store.refresh()
            let entries = await MainActor.run { store.entries }
            let matching = SpecProjectTools.matching(args.name, in: entries.filter { args.place == nil || $0.place.rawValue == args.place })
            guard let entry = matching.first else {
                throw ToolFailureReason.unknownTarget("No project “\(args.name)”\(args.place.map { " in \($0)" } ?? "") (list_projects)")
            }
            guard matching.count == 1 else { throw ToolFailureReason.invalidArgument(SpecProjectTools.several(matching, asked: args.name)) }
            do { return try await store.deletion(of: entry) } catch {
                // Storage out of reach is not the call's argument at fault.
                let problem = Problem(error)
                switch problem.kind {
                case .signInRequired: throw ToolFailureReason.authRequired
                case .notFound: throw ToolFailureReason.unknownTarget(problem.message)
                default: throw ToolFailureReason.backendError(problem.message)
                }
            }
        }
    }

    /// What `delete_project` does once the person allows it.
    func makeDeleteProjectApplier(activity: AgentActivityStore) -> any ProposalApplier {
        ResultApplier<DeleteProjectTool.Request>(
            kind: "delete_project",
            result: { [weak self] request in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                let session = await MainActor.run { self.projectSession }
                try await session.deleteProject(.init(name: request.name, place: request.place))
                return AutoAppliedAck.Extra(note: "Deleted, with its runs; the files it referred to stay where they are")
            },
            activity: activity)
    }
}

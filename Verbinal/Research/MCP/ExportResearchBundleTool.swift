// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - export_research_bundle

/// Export the user's research archive as a portable bundle in Downloads,
/// optionally including copies of the downloaded files and optionally
/// uploading the bundle to VOSpace afterwards. `modules` chooses what else,
/// as File ▸ Export All… does (plan 85 D6): without it, Research alone.
struct ExportResearchBundleTool: JSONWriteTool {
    static let verbClass: VerbClass = .semanticWrite

    struct Args: Decodable, Sendable {
        var includeFileCopies: Bool?
        var uploadToVOSpace: Bool?
        var modules: [String]?
    }

    struct Payload: Codable, Sendable {
        let includeFileCopies: Bool
        let uploadToVOSpace: Bool
        /// The modules, by id; nil in a proposal from before plan 85: Research.
        var modules: [String]?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "export_research_bundle",
        description: "Export the person's work as a portable bundle in the user's Downloads folder, as File ▸ Export All… writes it. `modules` chooses what: by id — research, projects (Remote Analysis's), marks, bookmarks, workflows, search (saved and recent searches), guides (for assistants, tool descriptions, session instructions), computeHistory, jobHistory, userImages, recentLaunches, portalDefaults — or [\"all\"]; without it, research alone. `includeFileCopies` also copies the downloaded data files into the bundle (larger, but self-contained); `uploadToVOSpace` additionally uploads the finished bundle to the user's VOSpace. Both default to false.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "includeFileCopies": { "type": "boolean", "description": "Also copy the downloaded data files into the bundle. Default false." },
            "uploadToVOSpace":   { "type": "boolean", "description": "Upload the finished bundle to the user's VOSpace. Default false." },
            "modules":           { "type": "array", "items": { "type": "string" }, "description": "What to export, by id, or [\"all\"]. Default [\"research\"]." }
          },
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let includeFileCopies = args.includeFileCopies ?? false
        let uploadToVOSpace = args.uploadToVOSpace ?? false
        let modules = try Self.modules(args.modules)
        var summary = modules == ["research"] ? "Export research bundle to Downloads"
            : "Export \(modules.count == ExportAll.ids.count ? "everything that is yours" : modules.joined(separator: ", ")) to Downloads"
        if includeFileCopies {
            summary += " (with file copies)"
        }
        if uploadToVOSpace {
            summary += " + upload to VOSpace"
        }
        return try ProposalPlan.encoding(
            kind: "export_research_bundle",
            summary: summary,
            payload: Payload(
                includeFileCopies: includeFileCopies,
                uploadToVOSpace: uploadToVOSpace,
                modules: modules
            )
        )
    }

    /// The ids asked for, in Export All's order: `all` is every one; none, Research.
    static func modules(_ asked: [String]?) throws -> [String] {
        guard let asked, !asked.isEmpty else { return ["research"] }
        if asked.contains("all") { return ExportAll.ids }
        let unknown = asked.filter { !ExportAll.ids.contains($0) }
        guard unknown.isEmpty else {
            throw ToolFailureReason.invalidArgument("No module \(unknown.joined(separator: ", ")): the modules are \(ExportAll.ids.joined(separator: ", ")), or all")
        }
        return ExportAll.ids.filter(asked.contains)
    }
}

/// Concrete handler that runs when the user clicks Apply on an
/// `export_research_bundle` proposal (or immediately under auto-apply).
struct ExportResearchBundleApplier: ProposalApplier {
    let kind = "export_research_bundle"
    let run: @Sendable (_ includeFileCopies: Bool, _ uploadToVOSpace: Bool, _ modules: [String]) async throws -> Void
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        let payload = try JSONDecoder().decode(ExportResearchBundleTool.Payload.self, from: proposal.payload)
        do {
            try await run(payload.includeFileCopies, payload.uploadToVOSpace, payload.modules ?? ["research"])
        } catch let pa as ProposalApplyError {
            throw pa
        } catch {
            throw ProposalApplyError.backendError("export failed: \(error.localizedDescription)")
        }
        await MainActor.run { activity.append(.applied(proposal: proposal, kind: kind)) }
    }
}

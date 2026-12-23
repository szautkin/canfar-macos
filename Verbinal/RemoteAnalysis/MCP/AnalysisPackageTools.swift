// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// Settings ▸ AI Compute ▸ Analyses ▸ Verbinal's analysis code, for
/// assistants (plan 55 2.9.4): `get_analysis_package` reads it,
/// `remove_analysis_package` removes a version — the person's to allow.
struct GetAnalysisPackageTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable, Equatable {
        let version: String
        let folder: String
        /// deployed, different, none.
        let here: String
        let others: [String]
        let note: String
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_analysis_package",
        description: "Verbinal's analysis code in the person's CANFAR storage, as Settings ▸ AI Compute ▸ Analyses shows it: the `version` this Verbinal runs, its `folder` (`.verbinal/analysis/<version>`), whether it is `here` as this Verbinal deployed it (`deployed`), as another copy (`different` — the next analysis deploys it again) or not yet (`none` — the first analysis deploys it), and `others`, older versions left by earlier Verbinals. get_analysis_code reads its files; remove_analysis_package removes a version. Read-only; reads the person's storage.",
        schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)
    let read: @Sendable () async throws -> Output
    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output { try await read() }
}

struct RemoveAnalysisPackageTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive

    struct Args: Decodable, Sendable {
        var version: String?
    }

    struct Request: Codable, Sendable, Equatable {
        let version: String
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "remove_analysis_package",
        description: "Remove a version of Verbinal's analysis code from the person's CANFAR storage (`.verbinal/analysis/<version>`, get_analysis_package lists them): an older one an earlier Verbinal left, or — without `version` — this Verbinal's own, which the next analysis deploys again in a few seconds. Nothing else is touched. Proposal-gated: a removal from storage, which waits for the person unless they allow it.",
        schema: #"""
        {
          "type": "object",
          "properties": { "version": { "type": "string", "pattern": "^[0-9]+\\.[0-9]+\\.[0-9]+$" } },
          "additionalProperties": false
        }
        """#)

    /// This Verbinal's version, and the versions there — or why there are none to remove.
    let known: @Sendable () async throws -> (current: String, there: [String])

    func plan(_ args: Args, context: AIToolContext) async throws -> ProposalPlan {
        let known = try await known()
        let version = args.version ?? known.current
        guard known.there.contains(version) else {
            throw ToolFailureReason.invalidArgument("Version \(version) is not in the person's storage: get_analysis_package lists those there.")
        }
        let summary = version == known.current
            ? "Remove Verbinal's analysis code \(version) from your CANFAR storage (the next analysis puts it back)"
            : "Remove Verbinal's older analysis code \(version) from your CANFAR storage"
        return try ProposalPlan.encoding(kind: "remove_analysis_package", summary: summary, payload: Request(version: version))
    }
}

extension AppState {
    func makeAnalysisPackageTools() -> [any AITool] {
        [GetAnalysisPackageTool { [weak self] in
            guard let self else { throw ToolFailureReason.backendError("app state gone") }
            return try await self.analysisPackageAnswer()
        },
         RemoveAnalysisPackageTool { [weak self] in
            guard let self else { throw ToolFailureReason.backendError("app state gone") }
            let answer = try await self.analysisPackageAnswer()
            return (answer.version, (answer.here == "none" ? [] : [answer.version]) + answer.others)
        }]
    }

    func analysisPackageAnswer() async throws -> GetAnalysisPackageTool.Output {
        guard !username.isEmpty else { throw ToolFailureReason.authRequired }
        guard let deployer = analyses.canfar.deployer else { throw ToolFailureReason.backendError("This build has no analysis package.") }
        let survey: AnalysisDeployer.Survey
        do { survey = try await deployer.survey(username) } catch { throw ToolFailureReason.backendError(Problem(error).message) }
        let note: String
        switch survey.here {
        case .deployed: note = "This Verbinal's analysis code is in the person's storage as deployed; each run checks every file against its manifest."
        case .different: note = "A different copy is at this version: the next analysis deploys this Verbinal's again."
        case .none: note = "Not in the person's storage yet: the first analysis deploys it."
        }
        return .init(version: deployer.version, folder: deployer.folder, here: survey.here.rawValue, others: survey.others, note: note)
    }

    func makeAnalysisPackageAppliers(activity: AgentActivityStore) -> [any ProposalApplier] {
        [ResultApplier<RemoveAnalysisPackageTool.Request>(
            kind: "remove_analysis_package",
            result: { [weak self] request in
                guard let self else { throw ProposalApplyError.backendError("app state gone") }
                let (deployer, user) = await MainActor.run { (self.analyses.canfar.deployer, self.username) }
                guard !user.isEmpty else { throw ProposalApplyError.backendError("Sign in to CANFAR first.") }
                guard let deployer else { throw ProposalApplyError.backendError("This build has no analysis package.") }
                do { try await deployer.remove(user, version: request.version) } catch {
                    throw ProposalApplyError.backendError(Problem(error).message)
                }
                return AutoAppliedAck.Extra(note: "Removed .verbinal/analysis/\(request.version) from the person's storage.")
            },
            activity: activity)]
    }
}

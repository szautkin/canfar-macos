// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// What Verbinal keeps on this Mac of the images, cleared as Settings does:
// Portal's Clear Cache and Image Discovery's Clear, which no tool did (QA 80,
// 80-Z-12, 80-Z-13).

// MARK: - clear_image_cache (destructive)

struct ClearImageCacheTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive

    typealias Args = EmptyArgs

    struct Payload: Codable, Sendable {}

    let definition = AIToolDefinition.withStaticSchema(
        name: "clear_image_cache",
        description: "Delete the list of CANFAR's session images Verbinal keeps on this Mac, as Settings ▸ Portal ▸ Clear Cache does: the next time the Portal, the launch form or `list_session_images` needs it, it is fetched again. The images the person added from the registry (`list_my_images`) and their launch defaults stay. Nothing on CANFAR changes.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: EmptyArgs, context: AIToolContext) async throws -> ProposalPlan {
        try ProposalPlan.encoding(kind: "clear_image_cache", summary: "Delete the image list kept on this Mac; it is fetched again when needed",
                                  payload: Payload())
    }
}

// MARK: - clear_image_manifests (destructive)

struct ClearImageManifestsTool: JSONWriteTool {
    static let verbClass: VerbClass = .destructive

    typealias Args = EmptyArgs

    struct Payload: Codable, Sendable {}

    let definition = AIToolDefinition.withStaticSchema(
        name: "clear_image_manifests",
        description: "Forget every image Verbinal has looked into — each one's packages, as `discover_image_packages` found them, and each probe's failure — as Settings ▸ Image Discovery ▸ Clear does. Probes still running carry on. Finding an image's packages again takes a probe job, from the person's allocation; `get_image_manifest` and `find_images_with_packages` know nothing until then.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    func plan(_ args: EmptyArgs, context: AIToolContext) async throws -> ProposalPlan {
        try ProposalPlan.encoding(kind: "clear_image_manifests", summary: "Forget every image looked into, and what each has installed",
                                  payload: Payload())
    }
}

// MARK: - Appliers

struct ClearImageCacheApplier: ProposalApplier {
    let kind = "clear_image_cache"
    let clear: @MainActor @Sendable () -> Void
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        await MainActor.run {
            clear()
            activity.append(.applied(proposal: proposal, kind: kind))
        }
    }
}

struct ClearImageManifestsApplier: ProposalApplier {
    let kind = "clear_image_manifests"
    /// Resolves the coordinator at apply time (auth-scoped, nil pre-login).
    let resolveCoordinator: @Sendable () async -> ImageDiscoveryCoordinator?
    let activity: AgentActivityStore

    func apply(_ proposal: PendingProposal) async throws {
        guard let coordinator = await resolveCoordinator() else {
            throw ProposalApplyError.backendError("Sign in to CADC first: what was looked into is kept per account")
        }
        try await coordinator.clearCache()
        await MainActor.run { activity.append(.applied(proposal: proposal, kind: kind)) }
    }
}

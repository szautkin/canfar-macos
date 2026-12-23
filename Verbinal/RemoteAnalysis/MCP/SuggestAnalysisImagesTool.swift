// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// `suggest_analysis_images`: the images ranked for Verbinal's CANFAR
/// analyses, from Image Discovery's package lists (plan 55 2.4, layer 1).
struct SuggestAnalysisImagesTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable, Equatable {
        /// The image chosen in Settings ▸ AI Compute.
        let current: String?
        let images: [Image]
        let note: String

        struct Image: Encodable, Sendable, Equatable {
            let image: String
            let recommended: Bool
            let current: Bool
            /// Whether Image Discovery has looked inside it.
            let lookedInside: Bool
            /// Requirements missing or too old.
            let lacking: Int?
            let requirements: [Requirement]?
        }

        struct Requirement: Encodable, Sendable, Equatable {
            let name: String
            let minimum: String?
            let status: String
            let version: String?
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "suggest_analysis_images",
        description: "The compute images ranked for Verbinal's CANFAR analyses, from the package lists Image Discovery has cached: everything the analyses need present first, then the fewest missing, then newer versions of what they need, then the images the person has used. The first is `recommended` when it has everything. The person's current image (Settings ▸ AI Compute) is always listed, `current`, ready or not — `lookedInside: false` when no list of it is cached. Each says its requirements as the list has them: ok, tooOld or missing, with versions. A package list cannot see the account's ~/.local or whether anything imports: get_compute_env says what a check on the session found. Choosing the image is the person's decision (Settings ▸ AI Compute); a probe of an image not looked inside (discover_image_packages) is a batch job only they start. Read-only.",
        schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)

    let read: @Sendable () async -> Output
    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output { await read() }

    static func output(_ suggestions: [AnalysisImageSuggestion], current: String?) -> Output {
        Output(current: current, images: suggestions.map { suggestion in
            Output.Image(image: suggestion.image, recommended: suggestion.isRecommended, current: suggestion.isCurrent,
                         lookedInside: suggestion.report != nil, lacking: suggestion.report?.lacking,
                         requirements: suggestion.report?.requirements.map {
                             .init(name: $0.name, minimum: $0.minimum, status: $0.status.rawValue, version: $0.version)
                         })
        }, note: !suggestions.isEmpty ? "From the images' cached package lists, not a check on the session."
            : current != nil ? "This build of Verbinal holds no list of what its analyses need: the images cannot be ranked."
            : "No package list is cached and no image is chosen: Image Discovery looks inside images, which the person starts.")
    }

    /// The bundled package's requirements, read once: reading the package hashes every file of it.
    private static let requirements = AnalysisPackage.bundled().flatMap(AnalysisRequirements.bundled(in:))

    /// The cached package lists as reports, off the main actor: there are hundreds of images.
    static func reports(of coordinator: ImageDiscoveryCoordinator?) async -> [ComputeEnvReport]? {
        guard let requirements else { return nil }
        guard let coordinator else { return [] }
        var reports: [ComputeEnvReport] = []
        for id in await coordinator.knownImages() {
            if case .success(let manifest) = await coordinator.outcome(for: id) {
                reports.append(ComputeEnvReport(manifest: manifest, requirements: requirements))
            }
        }
        return reports
    }
}

extension AppState {
    /// The images ranked for the analyses, from Image Discovery's lists, and
    /// the image chosen, read once so the two agree.
    func analysisImageSuggestions() async -> (images: [AnalysisImageSuggestion], current: String?) {
        let reports = await SuggestAnalysisImagesTool.reports(of: imageDiscoveryCoordinator)
        let config = remoteCompute.current
        let current = config.isConfigured ? config.image : nil
        guard let reports else { return ([], current) }
        let history = remoteCompute.images.entries.map(\.image)
        let used = Set(recentLaunchStore.launches.map(\.image)).union(history)
        return (AnalysisImageSuggestion.ranked(reports, current: current, used: used, history: history), current)
    }

    func makeSuggestAnalysisImagesTool() -> SuggestAnalysisImagesTool {
        SuggestAnalysisImagesTool { [weak self] in
            guard let self else { return SuggestAnalysisImagesTool.output([], current: nil) }
            let found = await self.analysisImageSuggestions()
            return SuggestAnalysisImagesTool.output(found.images, current: found.current)
        }
    }
}

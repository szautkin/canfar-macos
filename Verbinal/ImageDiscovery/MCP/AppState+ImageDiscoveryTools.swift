// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Image discovery: package search over cached manifests and the
/// discovery sheet's diagnostics.
extension AppState {
    func makeFindImagesWithPackagesTool() -> FindImagesWithPackagesTool {
        // Three closures because the tool needs three orthogonal
        // signals from app state: query the cache, snapshot the
        // live catalogue (id + types for filtering), enumerate
        // what's been probed. All auth-scoped; pre-auth returns
        // empty for everything, which keeps the response shape
        // stable for the agent.
        return FindImagesWithPackagesTool(
            search: { [weak self] query in
                guard let coord = await self?.imageDiscoveryCoordinator else { return [] }
                return await coord.search(query)
            },
            catalogue: { [weak self] in
                guard let self else { return [] }
                return try await self.catalogueImages().map { (id: $0.id, types: $0.types) }
            },
            discoveredIDs: { [weak self] in
                await self?.imageDiscoveryCoordinator?.knownImages() ?? []
            },
            searchPartial: { [weak self] query, minScore, limit in
                guard let coord = await self?.imageDiscoveryCoordinator else { return [] }
                return await coord.searchPartial(query, minScore: minScore, limit: limit)
            }
        )
    }

    func makeListProbeFailuresTool() -> ListProbeFailuresTool {
        ListProbeFailuresTool(snapshot: { [weak self] in
            guard let coordinator = await self?.imageDiscoveryCoordinator else { return [] }
            var failures: [ListProbeFailuresTool.Output.Failure] = []
            for (_, outcome) in await coordinator.allOutcomes().sorted(by: { $0.key < $1.key }) {
                if case .failure(let imageID, let category, let message, let attemptedAt, let jobID) = outcome {
                    failures.append(.init(
                        imageID: imageID,
                        category: category.rawValue,
                        message: message,
                        attemptedAtISO: attemptedAt.formatted(.iso8601),
                        jobID: jobID))
                }
            }
            return failures
        })
    }

    func makeGetProbeLogsTool() -> GetProbeLogsTool {
        GetProbeLogsTool(fetch: { [weak self] jobID in
            guard let coordinator = await self?.imageDiscoveryCoordinator else {
                throw ToolFailureReason.authRequired
            }
            // Logs and events are independent fetches; run them together.
            async let logs = coordinator.fetchLogs(jobID: jobID)
            async let events = coordinator.fetchEvents(jobID: jobID)
            let logText: Result<String, Error>
            let eventText: Result<String, Error>
            do { logText = .success(try await logs) } catch { logText = .failure(error) }
            do { eventText = .success(try await events) } catch { eventText = .failure(error) }
            return try GetProbeLogsTool.combine(logs: logText, events: eventText)
        })
    }

    /// The image's manifest when its last probe succeeded.
    func probedManifest(_ imageID: String) async -> ImageManifest? {
        guard let coordinator = imageDiscoveryCoordinator,
              case .success(let manifest) = await coordinator.outcome(for: imageID) else { return nil }
        return manifest
    }

    func makeDescribeImageTool() -> DescribeImageTool {
        DescribeImageTool(manifest: { [weak self] image in await self?.probedManifest(image) })
    }

    func makeSearchPackagesTool() -> SearchPackagesTool {
        SearchPackagesTool(vocabulary: { [weak self] in
            await self?.imageDiscoveryCoordinator?.allPackages()
        })
    }

    func makeGetImageManifestTool() -> GetImageManifestTool {
        GetImageManifestTool(lookup: { [weak self] image in
            await self?.probedManifest(image).map(GetImageManifestTool.output(for:))
        })
    }
}

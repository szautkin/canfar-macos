// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os
import VerbinalKit

/// Where the runner keeps finished runs (plan 55 2.3): in the open project
/// — its record in `runs/<id>/run.json`, its line in the runs table — and,
/// with no project open, for as long as the app runs. An earlier run with
/// the same key is found in the project first, whichever engine ran it.
@MainActor
final class ProjectRunLog: AnalysisCache {
    private let projects: SpecProjectStore
    private let memory = AnalysisMemoryCache()
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "ProjectRunLog")

    init(projects: SpecProjectStore) {
        self.projects = projects
    }

    /// The open project's run with `key`; memory's only with none open, so
    /// one project is never given a run that another keeps.
    func run(for key: String) async -> AnalysisRun? {
        guard projects.open != nil else { return await memory.run(for: key) }
        return await projects.run(forCacheKey: key)
    }

    /// A record that cannot be written is said in the change log (the
    /// store records its write); the run's result is still the person's.
    func keep(_ run: AnalysisRun) async {
        guard projects.open != nil else { return await memory.keep(run) }
        do { try await projects.keep(run) } catch {
            Self.logger.error("A run could not be kept in the project: \(error.localizedDescription, privacy: .public)")
        }
    }
}

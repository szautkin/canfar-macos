// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os.log
import VerbinalKit

// `@Observable` SwiftUI source-of-truth + `@MainActor` so it's
// implicitly `Sendable` under Swift 6 (every mutator runs on the
// main actor anyway because views bind to it). Closes the
// "non-Sendable in @Sendable struct" warnings from the MCP
// applier types that hold a reference.
@Observable
@MainActor
final class RecentLaunchStore {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "RecentLaunches")
    private let maxEntries = 10
    private let persistence: DiskPersistence<[RecentLaunch]>
    private(set) var launches: [RecentLaunch] = []

    /// `fileName` lets a test keep its own list, as the other stores do.
    init(fileName: String = "recent_launches.json") {
        persistence = DiskPersistence<[RecentLaunch]>(subdirectory: "Verbinal", fileName: fileName, logger: Self.logger)
        launches = persistence.read() ?? []
    }

    func contains(name: String) -> Bool {
        launches.contains { $0.name == name }
    }

    func save(_ launch: RecentLaunch) {
        save([launch])
    }

    /// Saves each in turn, the last on top, written down once.
    func save(_ found: [RecentLaunch]) {
        guard !found.isEmpty else { return }
        for launch in found {
            if let idx = launches.firstIndex(where: { $0.name == launch.name }) {
                launches.remove(at: idx)
            }
            var updated = launch
            updated.launchedAt = Date()
            launches.insert(updated, at: 0)
            if launches.count > maxEntries {
                launches = Array(launches.prefix(maxEntries))
            }
        }
        persistence.write(launches)
    }

    func remove(_ launch: RecentLaunch) {
        remove(id: launch.id)
    }

    // MARK: - From another device (plan 36 3.6)

    /// Keeps `launch` as another device has it, in its place by when it was
    /// launched. A session name is one launch: the newer stays.
    func keep(_ launch: RecentLaunch) {
        var others = launches.filter { $0.id != launch.id }
        if let same = others.firstIndex(where: { $0.name == launch.name }) {
            guard others[same].launchedAt < launch.launchedAt else { return }
            others.remove(at: same)
        }
        launches = Array((others + [launch]).sorted { $0.launchedAt > $1.launchedAt }.prefix(maxEntries))
        persistence.write(launches)
    }

    func remove(id: UUID) {
        guard launches.contains(where: { $0.id == id }) else { return }
        launches.removeAll { $0.id == id }
        persistence.write(launches)
    }

    func clear() {
        launches.removeAll()
        persistence.write(launches)
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// A project on this Mac with one line fit in it, made by a fixture engine.
@MainActor
enum FixtureProject {
    /// After `test`, however it ends: the project open is closed, then `folder` removed.
    /// Closed first: its save, waiting for the edits to settle, would write it back.
    static func remove(_ folder: URL, of state: AppState, after test: XCTestCase) {
        test.addTeardownBlock { @MainActor in
            state.projectSession.closeProject()
            if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
        }
    }

    /// A project of a new name starting `prefix`, on this Mac and open; removed after `test`.
    static func open(_ state: AppState, prefix: String, removedAfter test: XCTestCase) async throws -> (name: String, folder: URL) {
        let name = "\(prefix)_\(UUID().uuidString.prefix(6))"
        let folder = MacProjectPlace.standard.root.appendingPathComponent(name)
        remove(folder, of: state, after: test)
        try await state.projectSession.createProject(named: name, in: .mac, adding: true)
        return (name, folder)
    }

    /// Removed after `test`, however the test ends.
    static func make(_ state: AppState, prefix: String, runID: String,
                     removedAfter test: XCTestCase) async throws -> (name: String, run: AnalysisRun) {
        let name = try await open(state, prefix: prefix, removedAfter: test).name
        let runner = AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)],
                                    cache: ProjectRunLog(projects: state.projectSession.projects), newRunID: { runID })
        let request = AnalysisRequest(analysis: SpectrumAnalyses.fitLineProfile.id,
                                      inputs: [.init(identity: "vos:a.fits", name: "a.fits", checksum: "sha256:a")],
                                      band: .init(lower: 6550, upper: 6575, unit: "Angstrom"))
        return (name, try await runner.run(request).run)
    }
}

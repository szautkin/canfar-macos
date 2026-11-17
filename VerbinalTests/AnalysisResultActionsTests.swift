// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// A result's actions (plan 55 2.9.3) know where its run is kept: its
/// project's folder, in storage or on this Mac — and none for a run that is
/// not the open project's.
@MainActor
final class AnalysisResultActionsTests: XCTestCase {
    private let fit = SpectrumAnalyses.fitLineProfile

    func testARunIsKeptInTheOpenProjectsFolderAndOnlyThere() async throws {
        let state = AppState()
        let name = "Kept_\(UUID().uuidString.prefix(6))"
        try await state.projectSession.createProject(named: name, in: .mac, adding: true)
        defer { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
        let runner = AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)],
                                    cache: ProjectRunLog(projects: state.projectSession.projects), newRunID: { "20261109-140000-0001" })
        let outcome = try await runner.run(AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "vos:a.fits", name: "a.fits", checksum: "sha256:a")],
                                                           band: .init(lower: 6550, upper: 6575, unit: "Angstrom")))

        let place = try XCTUnwrap(state.place(of: outcome.run))
        guard case .mac(let folder) = place else { return XCTFail("\(place)") }
        XCTAssertEqual(folder.lastPathComponent, name)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("runs/20261109-140000-0001/run.json").path),
                      "the folder Show in Finder opens holds the run's record")
        XCTAssertEqual(AnalysisRunPlace.storage(project: "Verbinal-Analysis/HD 1").runFolder("r1"), "Verbinal-Analysis/HD 1/runs/r1")

        state.projectSession.closeProject()
        XCTAssertNil(state.place(of: outcome.run), "not the open project's: no folder to show")
    }
}

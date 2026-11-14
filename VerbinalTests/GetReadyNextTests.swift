// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit
import XCTest
@testable import Verbinal

/// After Get Ready, what comes next (the person's question of 2026-11-09):
/// the analyses a check that holds lets run, and the one next step — open
/// a spectrum, select a band, or run — said with the button for it.
@MainActor
final class GetReadyNextTests: XCTestCase {
    private let image = "images.canfar.net/p/compute:1"

    func testOnlyAReportThatHoldsMakesAnalysesReady() throws {
        let ready = try ComputeEnvReport(check: Data(ComputeEnvironmentTests.liveCheck.utf8), image: image)
        let lacking = try ComputeEnvReport(check: Data(ComputeEnvironmentTests.check("scipy", "missing").utf8), image: image)
        XCTAssertEqual(GetReadySheet.readyAnalyses(.verified(ready), catalog: .standard).map(\.id),
                       ["spec_fit_line_profile", "spec_line_moments", "spec_normalize_continuum", "spec_baseline",
                        "spec_stack_epochs", "spec_radial_velocity", "spec_template_redshift"])
        // Each by its own needs: line moments (plan 66) needs numpy and astropy, not scipy.
        // Baseline (plan 66 P2) needs numpy and astropy only, as moments do: ready without scipy too.
        XCTAssertEqual(GetReadySheet.readyAnalyses(.verified(lacking), catalog: .standard).map(\.id), ["spec_line_moments", "spec_baseline"])
        XCTAssertEqual(GetReadySheet.readyAnalyses(.stale(ready, .packageUpdated), catalog: .standard), [], "stale: check again first")
        XCTAssertEqual(GetReadySheet.readyAnalyses(.unverified, catalog: .standard), [])
    }

    func testTheNextStepIsTheOneThingStillToDo() async throws {
        let state = AppState()
        let ready = [SpectrumAnalyses.fitLineProfile]
        XCTAssertEqual(GetReadySheet.nextStep(state.specViewer, ready: ready), .openSpectrum)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("next-\(UUID().uuidString).csv")
        try Data("wavelength [Angstrom],flux\n6500,1\n6600,2\n6700,1\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        _ = await state.specViewer.open(url)
        XCTAssertEqual(GetReadySheet.nextStep(state.specViewer, ready: ready), .selectBand)
        state.specViewer.display.band = 6550...6650
        XCTAssertEqual(GetReadySheet.nextStep(state.specViewer, ready: ready), .run("Fit line profile", onBand: true))
        XCTAssertEqual(GetReadySheet.next(.run("Fit line profile", onBand: true)),
                       "Next: run Fit line profile from Analyses, on the band selected.")

        // One that needs no band can run without one.
        let both = [SpectrumAnalyses.fitLineProfile, SpectrumAnalyses.normalizeContinuum]
        state.specViewer.display.band = nil
        XCTAssertEqual(GetReadySheet.nextStep(state.specViewer, ready: both), .run("Normalize continuum", onBand: false))
        XCTAssertEqual(GetReadySheet.next(.run("Normalize continuum", onBand: false)),
                       "Next: run Normalize continuum from Analyses, on the whole spectrum or a band of it.")
        state.specViewer.display.band = 6550...6650
        XCTAssertEqual(GetReadySheet.nextStep(state.specViewer, ready: both), .run("Fit line profile", onBand: true))

        // Stack epochs first, one spectrum open: not named until a second is.
        let stackFirst = [SpectrumAnalyses.stackEpochs, SpectrumAnalyses.fitLineProfile]
        XCTAssertEqual(GetReadySheet.nextStep(state.specViewer, ready: stackFirst), .run("Fit line profile", onBand: true))
        let second = FileManager.default.temporaryDirectory.appendingPathComponent("next-\(UUID().uuidString).csv")
        try Data("wavelength [Angstrom],flux\n6500,1\n6600,3\n6700,1\n".utf8).write(to: second)
        defer { try? FileManager.default.removeItem(at: second) }
        _ = await state.specViewer.open(second)
        state.specViewer.display.band = 6550...6650
        XCTAssertEqual(GetReadySheet.nextStep(state.specViewer, ready: stackFirst), .run("Stack epochs", onBand: true))
        for id in state.specViewer.sources.map(\.id) { state.specViewer.close(id) }
    }

    func testTheImageListScrollsAfterAFewRowsAndTakesOnlyItsRoomBefore() {
        XCTAssertEqual(min(2 * GetReadySheet.imageRowHeight + 16, GetReadySheet.imageListHeight), 104, "two rows: their room")
        XCTAssertEqual(min(14 * GetReadySheet.imageRowHeight + 16, GetReadySheet.imageListHeight), GetReadySheet.imageListHeight,
                       "fourteen: the list scrolls, the steps stay in sight")
    }
}

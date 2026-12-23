// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

final class SearchFormStateTests: XCTestCase {

    // MARK: - hasValues

    func testHasValuesFalseOnFreshState() {
        let state = SearchFormState()
        XCTAssertFalse(state.hasValues, "A freshly constructed form should report no values.")
    }

    func testHasValuesFalseAfterReset() {
        let state = SearchFormState()
        // Populate a spread of fields, then reset.
        state.observationID = "obs123"
        state.target = "M31"
        state.spectralCoverage = "400..700nm"
        state.intent = .science
        state.publicOnly = true
        state.datePreset = .pastWeek
        state.selectedCollections = ["JWST"]
        state.selectedBands = ["Optical"]
        state.spatialCutout = true
        state.spectralCutout = true
        state.resolver = .ned
        state.searchRadius = "0.2"
        XCTAssertTrue(state.hasValues, "Populated form should report values before reset.")

        state.reset()
        XCTAssertFalse(state.hasValues, "Reset form should report no values.")
        XCTAssertFalse(state.spatialCutout)
        XCTAssertFalse(state.spectralCutout)
        XCTAssertEqual(state.resolver, .all)
        XCTAssertEqual(state.searchRadius, "")
    }

    /// Each field `hasValues` looks at, alone, and gone after a reset.
    func testEachFieldAloneIsAValueUntilReset() {
        let fields: [(String, (SearchFormState) -> Void)] = [
            ("observationID", { $0.observationID = "x" }), ("piName", { $0.piName = "x" }),
            ("proposalID", { $0.proposalID = "x" }), ("proposalTitle", { $0.proposalTitle = "x" }),
            ("proposalKeywords", { $0.proposalKeywords = "x" }), ("dataRelease", { $0.dataRelease = "x" }),
            ("publicOnly", { $0.publicOnly = true }), ("intent", { $0.intent = .science }),
            ("target", { $0.target = "x" }), ("pixelScale", { $0.pixelScale = "1" }),
            ("observationDate", { $0.observationDate = "2020" }), ("datePreset", { $0.datePreset = .pastWeek }),
            ("integrationTime", { $0.integrationTime = "1" }), ("timeSpan", { $0.timeSpan = "1" }),
            ("spectralCoverage", { $0.spectralCoverage = "1" }), ("spectralSampling", { $0.spectralSampling = "1" }),
            ("resolvingPower", { $0.resolvingPower = "1" }), ("bandpassWidth", { $0.bandpassWidth = "1" }),
            ("restFrameEnergy", { $0.restFrameEnergy = "1" }), ("selectedBands", { $0.selectedBands = ["x"] }),
            ("selectedCollections", { $0.selectedCollections = ["x"] }),
            ("selectedInstruments", { $0.selectedInstruments = ["x"] }),
            ("selectedFilters", { $0.selectedFilters = ["x"] }), ("selectedCalLevels", { $0.selectedCalLevels = ["x"] }),
            ("selectedDataTypes", { $0.selectedDataTypes = ["x"] }), ("selectedObsTypes", { $0.selectedObsTypes = ["x"] }),
        ]
        for (name, set) in fields {
            let state = SearchFormState()
            set(state)
            XCTAssertTrue(state.hasValues, name)
            state.reset()
            XCTAssertFalse(state.hasValues, "\(name) after reset")
        }
    }

    func testHasValuesTrueForTarget() {
        let state = SearchFormState()
        state.target = "M31"
        XCTAssertTrue(state.hasValues)
    }

    func testHasValuesTrueForSpectralCoverage() {
        let state = SearchFormState()
        state.spectralCoverage = "400..700nm"
        XCTAssertTrue(state.hasValues)
    }

    func testHasValuesTrueForSelectedCollections() {
        let state = SearchFormState()
        state.selectedCollections = ["JWST"]
        XCTAssertTrue(state.hasValues)
    }

    func testHasValuesTrueForIntent() {
        let state = SearchFormState()
        state.intent = .science
        XCTAssertTrue(state.hasValues)
    }

    func testHasValuesTrueForPublicOnly() {
        let state = SearchFormState()
        state.publicOnly = true
        XCTAssertTrue(state.hasValues)
    }

    func testHasValuesTrueForDatePreset() {
        let state = SearchFormState()
        state.datePreset = .pastMonth
        XCTAssertTrue(state.hasValues)
    }

    func testHasValuesTrueForPixelScale() {
        let state = SearchFormState()
        state.pixelScale = "0.5"
        XCTAssertTrue(state.hasValues)
    }

    func testHasValuesTrueForRestFrameEnergy() {
        let state = SearchFormState()
        state.restFrameEnergy = "5keV"
        XCTAssertTrue(state.hasValues)
    }
}

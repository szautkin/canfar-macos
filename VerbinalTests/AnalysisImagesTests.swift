// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit
import XCTest
@testable import Verbinal

/// Layer 1 of the environment check, before any session (plan 55 2.4): an
/// image's cached package list against `requirements.json`, and the images
/// ranked for the analyses, the person's own always listed (D16).
@MainActor
final class AnalysisImagesTests: XCTestCase {
    private var requirements: AnalysisRequirements!

    override func setUpWithError() throws {
        let package = try XCTUnwrap(AnalysisPackage.bundled())
        requirements = try XCTUnwrap(AnalysisRequirements.bundled(in: package), "the package's requirements.json reads")
    }

    private func manifest(_ id: String, _ packages: [String: String], python: String = "3.11.15") -> ImageManifest {
        ImageManifest(schemaVersion: 3, imageID: id, contentHash: "sha256:\(id)", capturedAt: Date(timeIntervalSince1970: 1_794_000_000),
                      osFamily: "ubuntu", osVersion: "24.04", kernel: "Linux",
                      pythonPackages: packages.map { .init(name: $0.key, version: $0.value, source: "pip", env: "") },
                      pythonVersion: python)
    }

    private let everything = ["numpy": "2.4.6", "scipy": "1.17.1", "astropy": "8.0.1", "specutils": "2.4.0", "photutils": "3.0.0"]

    func testTheRequirementsAreTheBundledList() {
        XCTAssertEqual(requirements.packages.map(\.name), ["numpy", "scipy", "astropy", "specutils", "photutils"])
        XCTAssertEqual(requirements.python, "3.10")
    }

    /// The same cases as the package's own `VersionTests`: the image's list
    /// and the session's check say "too old" alike.
    func testAVersionComparesAsTheSessionsCheckCompares() {
        XCTAssertEqual(AnalysisRequirements.leading("2.4.6"), [2, 4, 6])
        XCTAssertEqual(AnalysisRequirements.leading("2.0rc1"), [2, 0])
        XCTAssertEqual(AnalysisRequirements.leading("1.17.1.dev0+g1"), [1, 17, 1])
        XCTAssertTrue(AnalysisRequirements.atLeast("6.1", "6.1.0"))
        XCTAssertTrue(AnalysisRequirements.atLeast("8.0.1", "6.1"))
        XCTAssertFalse(AnalysisRequirements.atLeast("6.0.9", "6.1"))
        XCTAssertFalse(AnalysisRequirements.atLeast("", "1.0"))
        XCTAssertEqual(AnalysisRequirements.normalized("Photutils_Extra.x"), "photutils-extra-x")
    }

    func testAnImagesListSaysWhatIsThereTooOldOrMissing() {
        var packages = everything
        packages["astropy"] = "6.0.1"
        packages["photutils"] = nil
        let report = ComputeEnvReport(manifest: manifest("myimage:dev", packages), requirements: requirements)
        XCTAssertEqual(report.source, .imageManifest)
        XCTAssertEqual(report.python, "3.11.15")
        XCTAssertEqual(report.requirements.map(\.status), [.ok, .ok, .tooOld, .ok, .missing])
        XCTAssertEqual(report.lacking, 2)
        XCTAssertEqual(report.unusable(SpectrumAnalyses.fitLineProfile.engine.needs), ["astropy"])
        XCTAssertTrue(report.knownAnswers.isEmpty, "a package list computes nothing")
    }

    func testImagesRankEverythingFirstThenFewestMissingThenNewerThenUsed() {
        func report(_ id: String, _ change: [String: String?] = [:]) -> ComputeEnvReport {
            var packages = everything
            for (name, version) in change { packages[name] = version }
            return ComputeEnvReport(manifest: manifest(id, packages), requirements: requirements)
        }
        let reports = [
            report("scipy-notebook:1.8", ["photutils": nil]),
            report("myimage:dev", ["specutils": nil, "photutils": nil, "astropy": "6.0"]),
            report("astro-analysis:2026.09", ["astropy": "7.1.0"]),
            report("astro-analysis:2026.10"),
            report("survey:3.2", ["astropy": "7.1.0"]),
        ]
        let ranked = AnalysisImageSuggestion.ranked(reports, current: "myimage:dev", used: ["survey:3.2"])
        XCTAssertEqual(ranked.map(\.image), ["astro-analysis:2026.10", "survey:3.2", "astro-analysis:2026.09",
                                             "scipy-notebook:1.8", "myimage:dev"])
        XCTAssertEqual(ranked.map(\.isRecommended), [true, false, false, false, false])
        XCTAssertEqual(ranked.last?.isCurrent, true)
    }

    func testThePersonsImageIsListedEvenNeverLookedInside() {
        let ranked = AnalysisImageSuggestion.ranked([], current: "images.canfar.net/me/mine:1", used: [])
        XCTAssertEqual(ranked, [AnalysisImageSuggestion(image: "images.canfar.net/me/mine:1", report: nil, isCurrent: true)])
        XCTAssertFalse(ranked[0].isRecommended, "nothing known of it: not recommended")
    }
}

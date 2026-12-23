// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import os
import VerbinalKit
import XCTest
@testable import Verbinal

/// The compute environment for the analyses (plan 55 2.4): the report read
/// from the package's answer — the live one of 2026-11-08 on
/// verbinal-execution:0.0.2 — kept by image, never silently trusted, and
/// what it does to an analysis: a first run checks with it, a report that
/// holds blocks what it lacks, an import that fails makes it stale.
@MainActor
final class ComputeEnvironmentTests: XCTestCase {
    private let image = "images.canfar.net/private-test/verbinal-execution:0.0.2"
    private let manifest = ComputeEnvironmentTests.liveManifest
    /// The manifest's hash of the package as deployed for the live check.
    static let liveManifest = "918005559c1482bc6e3d2a731e31b2ceb0c5a2aec0db5b67b8289bb4228ee64e"

    /// The check's answer from the person's session, the username replaced.
    static let liveCheck = #"""
    {"check":"environment","package":"1.0.0","environment":{"check":"environment","python":{"path":"/opt/venv/bin/python3","version":"3.11.15","minimum":"3.10","ok":true},"packages":[{"name":"numpy","minimum":"1.24","version":"2.4.6","origin":"image","path":"/opt/venv/lib/python3.11/site-packages/numpy/__init__.py","status":"ok"},{"name":"scipy","minimum":"1.10","version":"1.17.1","origin":"image","path":"/opt/venv/lib/python3.11/site-packages/scipy/__init__.py","status":"ok"},{"name":"astropy","minimum":"6.1","version":"8.0.1","origin":"image","path":"/opt/venv/lib/python3.11/site-packages/astropy/__init__.py","status":"ok"},{"name":"specutils","minimum":"2.0","version":"2.4.0","origin":"image","path":"/opt/venv/lib/python3.11/site-packages/specutils/__init__.py","status":"ok"},{"name":"photutils","minimum":"2.0","version":"3.0.0","origin":"image","path":"/opt/venv/lib/python3.11/site-packages/photutils/__init__.py","status":"ok"}],"places":{"verbinal":null,"userSite":"/arc/home/someone/.local/lib/python3.11/site-packages","image":["/opt/venv/lib/python3.11/site-packages"]},"linearAlgebra":{"ok":true,"got":[2.0,3.0]},"writable":{"project":{"path":"/arc/home/someone/.verbinal/exec/scratch/env-check-live1","ok":true},"cache":{"path":"/arc/home/someone/.verbinal/exec/scratch/env-check-live1/cache","ok":true}},"cadc":{"proxyCertificate":true,"data":"ok","status":200},"scratch":{"path":"/scratch","freeBytes":6706779459584},"resources":{"cores":4.0,"memoryBytes":8589934592},"package":{"intact":true,"version":"1.0.0","manifest":"918005559c1482bc6e3d2a731e31b2ceb0c5a2aec0db5b67b8289bb4228ee64e","changed":[],"missing":[],"extra":[]}},"knownAnswers":{"cases":[{"name":"numpy.linalg.solve","status":"ok"},{"name":"scipy.optimize.least_squares","status":"ok"},{"name":"astropy.units.spectral_density","status":"ok"},{"name":"specutils.analysis","status":"ok"},{"name":"photutils.aperture","status":"ok"}],"passed":5,"failed":0,"skipped":0}}
    """#

    /// The live answer with `name` changed to `status`.
    static func check(_ name: String, _ status: String, wrong: String? = nil) -> String {
        var text = liveCheck.replacingOccurrences(
            of: #"{"name":"\#(name)","minimum""#, with: #"{"name":"\#(name)","status":"\#(status)","minimum""#)
        text = text.replacingOccurrences(of: #""path":"/opt/venv/lib/python3.11/site-packages/\#(name)/__init__.py","status":"ok"}"#,
                                         with: #""path":"x"}"#)
        if let wrong {
            text = text.replacingOccurrences(of: #"{"name":"\#(wrong)","status":"ok"}"#, with: #"{"name":"\#(wrong)","status":"wrong"}"#)
        }
        return text
    }

    @MainActor
    func testAnImageIsStillBeingCheckedUntilItsLastCheckEnds() {
        let environment = ComputeEnvironment(persistence: nil)
        environment.begin("i")
        environment.begin("i")
        environment.end("i")
        XCTAssertEqual(environment.state(of: "i", manifest: nil), .checking)
        environment.end("i")
        XCTAssertEqual(environment.state(of: "i", manifest: nil), .unverified)
    }

    /// What a wrong known answer blames (plan 59 Q1), judged as the runner
    /// judges it, from the fixture both suites read: the case's own word —
    /// a recipe's wrong answer blames the recipe, never numpy, scipy or astropy.
    func testAWrongKnownAnswerBlamesWhatItsCaseSaysAsTheRunnerJudgesIt() throws {
        struct Fixture: Decodable { let needs: [String]; let cases: [JSONValue]; let unusable: [String]; let recipesWrong: [String] }
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Verbinal/RemoteAnalysis/tests/fixtures/known_answer_blame.json")
        let fixture = try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
        guard case .object(var check) = try JSONDecoder().decode(JSONValue.self, from: Data(Self.liveCheck.utf8)) else {
            return XCTFail("the live check is an object")
        }
        check["knownAnswers"] = .object(["cases": .array(fixture.cases), "passed": .int(0), "failed": .int(0), "skipped": .int(0)])
        let report = try ComputeEnvReport(check: try JSONEncoder().encode(JSONValue.object(check)), image: image)
        XCTAssertEqual(report.unusable(fixture.needs), fixture.unusable)
        XCTAssertEqual(report.recipesWrong, fixture.recipesWrong)
    }

    func testTheLiveAnswerReadsAsItsReport() throws {
        let report = try ComputeEnvReport(check: Data(Self.liveCheck.utf8), image: image)
        XCTAssertEqual(report.source, .session)
        XCTAssertEqual(report.package, "1.0.0")
        XCTAssertEqual(report.packageManifest, manifest)
        XCTAssertEqual(report.python, "3.11.15")
        XCTAssertEqual(report.requirements.map(\.name), ["numpy", "scipy", "astropy", "specutils", "photutils"])
        XCTAssertEqual(report.requirements.map(\.version), ["2.4.6", "1.17.1", "8.0.1", "2.4.0", "3.0.0"])
        XCTAssertTrue(report.requirements.allSatisfy { $0.status == .ok && $0.origin == "image" })
        XCTAssertEqual(report.knownAnswersPassed, 5)
        XCTAssertEqual(report.knownAnswers.first { $0.name == "specutils.analysis" }?.needs, ["specutils"])
        XCTAssertEqual(report.linearAlgebra, true)
        XCTAssertEqual(report.projectWritable, true)
        XCTAssertEqual(report.proxyCertificate, true)
        XCTAssertEqual(report.dataReachable, true)
        XCTAssertEqual(report.cores, 4)
        XCTAssertEqual(report.memoryBytes, 8_589_934_592)
        XCTAssertEqual(report.unusable(SpectrumAnalyses.fitLineProfile.engine.needs), [])
    }

    func testWhatAReportFindsUnusableBlocksTheAnalysesThatNeedIt() throws {
        let missing = try ComputeEnvReport(check: Data(Self.check("specutils", "missing").utf8), image: image)
        XCTAssertEqual(missing.unusable(["numpy", "specutils", "photutils"]), ["specutils"])
        let wrong = try ComputeEnvReport(check: Data(Self.check("photutils", "ok", wrong: "scipy.optimize.least_squares").utf8), image: image)
        XCTAssertEqual(wrong.unusable(["numpy", "scipy"]), ["scipy"], "a wrong known answer blames its package")
        let shadowed = try ComputeEnvReport(check: Data(Self.check("astropy", "shadowed").utf8), image: image)
        XCTAssertEqual(shadowed.unusable(["astropy"]), [], "a shadowed package works, and is said")
        XCTAssertEqual(shadowed.shadowed.map(\.name), ["astropy"])
    }

    /// Plan 59 Q1: a recipe's wrong known answer blames the recipe, "which
    /// then says its known answer was wrong" — the runner refused it on the
    /// session, but the app showed it ready and said nothing before Run.
    /// Blocked by the one rule every place reads, that analysis alone.
    func testAnAnalysisWhoseOwnKnownAnswerIsWrongIsBlockedAndSaid() throws {
        let fit = SpectrumAnalyses.fitLineProfile
        let stack = try XCTUnwrap(AnalysisCatalog.standard["spec_stack_epochs"])
        let text = Self.liveCheck.replacingOccurrences(
            of: #"{"name":"photutils.aperture","status":"ok"}]"#,
            with: #"{"name":"photutils.aperture","status":"ok"},{"name":"spec_fit_line_profile","status":"wrong","blames":["spec_fit_line_profile"]}]"#)
        let report = try ComputeEnvReport(check: Data(text.utf8), image: image)
        XCTAssertEqual(report.block(of: fit), .knownAnswerWrong)
        XCTAssertNil(report.block(of: stack), "never the analyses beside it, nor their packages")

        let environment = ComputeEnvironment(persistence: nil)
        environment.record(report)
        XCTAssertEqual(environment.availability(of: fit, on: image, manifest: manifest), .blocked(.knownAnswerWrong))
        XCTAssertEqual(environment.availability(of: stack, on: image, manifest: manifest), .ready)
        XCTAssertFalse(GetReadySheet.readyAnalyses(.verified(report), catalog: .standard).contains { $0.id == fit.id })
        XCTAssertEqual(report.blocked(AnalysisCatalog.standard.analyses(.canfar)), .init(analyses: 1, packages: [], wrong: [fit.title]))
        XCTAssertTrue(ComputeEnvTools.sentence(report, descriptors: [fit, stack])
            .hasSuffix("1 of 2 CANFAR analyses blocked: known answer wrong: \(fit.title)."))
        XCTAssertEqual(AnalysisBlock.knownAnswerWrong.code, "knownAnswerWrong", "the runner's own code for it")
        XCTAssertTrue(AnalysisInspector.said(.knownAnswerWrong).contains("known answer"))
    }

    /// The chip says nothing of an image until the session is read: at
    /// launch it said "check again" of the one in Settings (seen live, 2026-11-10).
    func testTheChipWaitsForTheSessionBeforeSayingAnything() throws {
        let environment = ComputeEnvironment(persistence: nil)
        let report = try ComputeEnvReport(check: Data(Self.liveCheck.utf8), image: "images.canfar.net/p/compute:1")
        environment.record(report)
        XCTAssertEqual(CanfarChip.state(known: false, of: "images.canfar.net/p/compute:1", environment, manifest: nil), .checking)
        XCTAssertEqual(CanfarChip.state(known: false, of: "images.canfar.net/p/other:1", environment, manifest: nil), .checking)
        XCTAssertEqual(CanfarChip.state(known: true, of: "images.canfar.net/p/compute:1", environment, manifest: nil),
                       .verified(report))
        XCTAssertEqual(CanfarChip.state(known: true, of: "images.canfar.net/p/other:1", environment, manifest: nil), .unverified)
    }

    func testAReportIsKeptByImageAndNeverSilentlyTrusted() throws {
        let environment = ComputeEnvironment(persistence: nil)
        let fit = SpectrumAnalyses.fitLineProfile
        XCTAssertEqual(environment.state(of: image, manifest: manifest), .unverified)
        XCTAssertTrue(environment.needsCheck(image, manifest: manifest))
        XCTAssertEqual(environment.availability(of: fit, on: image, manifest: manifest), .ready, "unchecked: its first run checks")

        let report = try ComputeEnvReport(check: Data(Self.check("scipy", "missing").utf8), image: image)
        environment.record(report)
        XCTAssertEqual(environment.state(of: image, manifest: manifest), .verified(report))
        XCTAssertFalse(environment.needsCheck(image, manifest: manifest))
        XCTAssertEqual(environment.availability(of: fit, on: image, manifest: manifest), .blocked(.needs(["scipy"])))
        XCTAssertEqual(environment.state(of: "images.canfar.net/other:1", manifest: manifest), .unverified, "another image: its own")

        XCTAssertEqual(environment.state(of: image, manifest: "a new package"), .stale(report, .packageUpdated))
        XCTAssertEqual(environment.availability(of: fit, on: image, manifest: "a new package"), .ready, "stale: the next run checks")

        environment.markStale(image, .importFailed)
        XCTAssertEqual(environment.state(of: image, manifest: manifest), .stale(report, .importFailed))
        environment.record(report)
        XCTAssertEqual(environment.state(of: image, manifest: manifest), .verified(report), "a new check holds again")

        environment.begin(image)
        XCTAssertEqual(environment.state(of: image, manifest: manifest), .checking)
        environment.end(image)
        XCTAssertEqual(environment.state(of: image, manifest: manifest), .verified(report), "the check ended: the report again")
    }

    func testReportsAreKeptOnThisMacAcrossLaunches() throws {
        let persistence = DiskPersistence<[String: ComputeEnvironment.Kept]>(
            subdirectory: "VerbinalTests", fileName: "compute_env_reports-\(UUID().uuidString).json",
            logger: Logger(subsystem: "test", category: "env"))
        defer { if let url = persistence.fileURL { try? FileManager.default.removeItem(at: url) } }
        let report = try ComputeEnvReport(check: Data(Self.liveCheck.utf8), image: image)
        ComputeEnvironment(persistence: persistence).record(report)
        XCTAssertEqual(ComputeEnvironment(persistence: persistence).state(of: image, manifest: manifest), .verified(report))
    }

    /// Kept before a check was kept as the image its run went to (found
    /// 2026-11-10: the session's image's check kept as the one Settings
    /// named): not trusted — the next analysis checks again.
    func testAReportKeptBeforeItsImageWasSureIsNotTrusted() throws {
        let persistence = DiskPersistence<[String: ComputeEnvironment.Kept]>(
            subdirectory: "VerbinalTests", fileName: "compute_env_reports-\(UUID().uuidString).json",
            logger: Logger(subsystem: "test", category: "env"))
        defer { if let url = persistence.fileURL { try? FileManager.default.removeItem(at: url) } }
        let report = try ComputeEnvReport(check: Data(Self.liveCheck.utf8), image: image)
        _ = persistence.write([image: .init(report: report, stale: nil)])
        let environment = ComputeEnvironment(persistence: persistence)
        XCTAssertEqual(environment.state(of: image, manifest: manifest), .stale(report, .imageUnsure))
        XCTAssertTrue(environment.needsCheck(image, manifest: manifest))
        environment.record(report)
        XCTAssertEqual(environment.state(of: image, manifest: manifest), .verified(report), "checked again, it holds")
        XCTAssertEqual(ComputeAnalysesSection.said(.imageUnsure), "it may have been of another image")
    }

    // MARK: - The tools' answer

    func testGetComputeEnvSaysTheStateAndEveryAnalysis() throws {
        let environment = ComputeEnvironment(persistence: nil)
        let fit = SpectrumAnalyses.fitLineProfile
        let unverified = ComputeEnvTools.output(image: image, signedIn: true, environment: environment, manifest: manifest,
                                                analyses: [(fit, .ready)])
        XCTAssertEqual(unverified.state, "unverified")
        XCTAssertNil(unverified.requirements)
        XCTAssertEqual(unverified.analyses.first?.availability, "ready")

        environment.record(try ComputeEnvReport(check: Data(Self.check("scipy", "missing").utf8), image: image))
        let verified = ComputeEnvTools.output(image: image, signedIn: true, environment: environment, manifest: manifest,
                                              analyses: [(fit, .blocked(.needs(["scipy"])))])
        XCTAssertEqual(verified.state, "verified")
        XCTAssertEqual(verified.requirements?.first { $0.name == "scipy" }?.status, "missing")
        XCTAssertEqual(verified.knownAnswers?.passed, 5)
        XCTAssertEqual(verified.memoryGB, 8)
        XCTAssertEqual(verified.analyses.first?.blockedBy, "needsPackages")

        XCTAssertEqual(ComputeEnvTools.output(image: nil, signedIn: true, environment: environment, manifest: manifest, analyses: []).state, "notSetUp")
        XCTAssertEqual(ComputeEnvTools.output(image: image, signedIn: false, environment: environment, manifest: manifest, analyses: []).state, "signedOut")
    }

    func testTheCheckSaysWhatItFoundInOneSentence() throws {
        let ready = try ComputeEnvReport(check: Data(Self.liveCheck.utf8), image: image)
        XCTAssertEqual(ComputeEnvTools.sentence(ready, descriptors: [SpectrumAnalyses.fitLineProfile]),
                       "Checked on \(image): 5 of 5 packages usable, known answers 5 of 5 right. Every CANFAR analysis can run.")
        let lacking = try ComputeEnvReport(check: Data(Self.check("scipy", "missing").utf8), image: image)
        XCTAssertTrue(ComputeEnvTools.sentence(lacking, descriptors: [SpectrumAnalyses.fitLineProfile])
            .hasSuffix("1 of 1 CANFAR analyses blocked: scipy missing or not working."))
    }
}

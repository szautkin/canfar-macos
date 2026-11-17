// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// Show Code (plan 55 2.9.2): the recipe as it runs, the package's files, and
/// for a run its record, what started it, and the run as Python — for the
/// person in a sheet, for an assistant in `get_analysis_code`, from one place.
@MainActor
final class AnalysisCodeTests: XCTestCase {
    private let fit = SpectrumAnalyses.fitLineProfile

    private func run(_ id: String = "20261109-120000-0001") throws -> AnalysisRun {
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { id })
            .call(for: AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "vos:a.fits", name: "a.fits")],
                                       band: .init(lower: 6550, upper: 6575, unit: "Angstrom"),
                                       parameters: ["centres": .array([.double(6563)])]))
        var envelope = FixtureEngine.holding(call)
        envelope.env = ["python": "3.11.15", "numpy": "2.4.6", "verbinal_analysis": "1.0.0"]
        return AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: envelope)
    }

    func testTheRecipeComesFirstAsItRunsAndARunKeptInStorageIsItsOwnCode() throws {
        let package = try XCTUnwrap(AnalysisPackage.bundled())
        let code = AnalysisCode.make(fit, package: package, run: try run(), project: .init(name: "HD 1", place: .storage))
        let recipe = try XCTUnwrap(code.recipe)
        XCTAssertEqual(recipe.path, "verbinal_analysis/recipes/spec_fit_line_profile.py")
        XCTAssertTrue(recipe.text.contains("def fit_profile(x, y, sigma"), "the file that runs")
        XCTAssertEqual(recipe.sha256, package.files[recipe.path], "what each run checks it against")
        XCTAssertEqual(Set(code.files.map(\.path)), Set(package.files.keys), "every file of the package")
        XCTAssertEqual(code.packageFolder, ".verbinal/analysis/\(package.version)")

        let ran = try XCTUnwrap(code.run)
        XCTAssertEqual(ran.folder, "Verbinal-Analysis/HD 1/runs/20261109-120000-0001")
        XCTAssertTrue(ran.recordAt.contains("Verbinal-Analysis/HD 1/runs/20261109-120000-0001/run.json"))
        XCTAssertTrue(ran.started.contains(#""~/Verbinal-Analysis/HD 1/runs/20261109-120000-0001/request.json""#), ran.started)
        XCTAssertTrue(ran.started.contains(#""~/.verbinal/analysis/1.0.0""#), "the package it ran with")
        XCTAssertEqual(try AnalysisRun.decoded(from: Data(ran.record.utf8)).id, "20261109-120000-0001", "run.json, whole")
        let python = try XCTUnwrap(ran.python)
        XCTAssertTrue(python.contains(#"{"table": "runs/20261109-120000-0001/inputs/0.ecsv"}"#), "the run's own input")
        XCTAssertTrue(python.contains(#"seed="20261109-120000-0001""#))
        XCTAssertEqual(PastedCode.kinds(in: python), [], "nothing Remote Compute's editor flags: it opens there (found live, 2026-11-09)")
        XCTAssertEqual(PastedCode.kinds(in: ran.started), [])
        XCTAssertEqual(AnalysisCodeSheet.environment(ran.environment), "Python 3.11.15, numpy 2.4.6, verbinal_analysis 1.0.0")
    }

    func testARunOnTheMacSaysItsInputWasNotKeptOnCanfar() throws {
        let package = try XCTUnwrap(AnalysisPackage.bundled())
        let ran = try XCTUnwrap(AnalysisCode.make(fit, package: package, run: try run(), project: .init(name: "HD 1", place: .mac)).run)
        XCTAssertNil(ran.folder)
        XCTAssertTrue(ran.recordAt.contains("On this Mac"))
        XCTAssertTrue(ran.python?.contains("is not in your CANFAR storage") == true)
        XCTAssertEqual(PastedCode.kinds(in: ran.python ?? ""), [])
    }

    func testShowCodeOpensWithTheRunShownWhenItIsOneOfThatAnalysis() throws {
        let model = AnalysisInspectorModel()
        model.show(try run())
        model.showCode(fit.id)
        XCTAssertEqual(model.code?.run?.id, "20261109-120000-0001")
        XCTAssertEqual(model.code?.tab, .recipe)
        model.showCode("another_analysis")
        XCTAssertNil(model.code?.run, "not its run")
    }

    /// Show in Storage opened the package's folder before Verbinal had put
    /// its code there (the person, 2026-11-12). It is offered for a folder
    /// storage has, never for one it does not have, and says why.
    func testShowInStorageIsOfferedOnlyForAFolderThatIsThere() {
        typealias Sheet = AnalysisCodeSheet
        XCTAssertTrue(Sheet.showInStorage(.there, recipe: true, signedIn: true).active)
        let recipe = Sheet.showInStorage(.notThere, recipe: true, signedIn: true)
        XCTAssertFalse(recipe.active, "the code is not there yet")
        XCTAssertTrue(recipe.help.contains("first CANFAR analysis"), "says when it will be: \(recipe.help)")
        let run = Sheet.showInStorage(.notThere, recipe: false, signedIn: true)
        XCTAssertFalse(run.active)
        XCTAssertTrue(run.help.contains("run's folder"), run.help)
        XCTAssertFalse(Sheet.showInStorage(.looking, recipe: true, signedIn: true).active, "not before storage answers")
        XCTAssertTrue(Sheet.showInStorage(.unknown, recipe: true, signedIn: true).active,
                      "storage could not be asked: the person may still look")
        XCTAssertFalse(Sheet.showInStorage(.there, recipe: true, signedIn: false).active, "signed out")
        XCTAssertEqual([Sheet.Found(true), Sheet.Found(false), Sheet.Found(nil)], [.there, .notThere, .unknown])
    }

    func testTheToolReadsTheRecipeAFileAndARunsCodeAndRefusesByName() async throws {
        let state = AppState()
        let recipe = try await state.analysisCodeAnswer(.init(analysis: fit.id))
        XCTAssertEqual(recipe.file.path, "verbinal_analysis/recipes/spec_fit_line_profile.py")
        XCTAssertEqual(recipe.files.first, recipe.file.path)
        XCTAssertNil(recipe.run)
        XCTAssertNil(recipe.inStorage, "signed out, storage cannot be asked: not said to be there, nor not")
        let runner = try await state.analysisCodeAnswer(.init(analysis: fit.id, file: "verbinal_analysis/runner.py"))
        XCTAssertTrue(runner.file.text.contains("def main("))
        do {
            _ = try await state.analysisCodeAnswer(.init(analysis: fit.id, file: "nope.py"))
            XCTFail("no such file")
        } catch let failure as ToolFailureReason {
            XCTAssertTrue("\(failure)".contains("`files` lists them"), "\(failure)")
        }

        let name = "Code_\(UUID().uuidString.prefix(6))"
        try await state.projectSession.createProject(named: name, in: .mac, adding: true)
        defer { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
        let made = AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)],
                                  cache: ProjectRunLog(projects: state.projectSession.projects), newRunID: { "20261109-130000-0001" })
        _ = try await made.run(AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "vos:a.fits", name: "a.fits", checksum: "sha256:a")],
                                               band: .init(lower: 6550, upper: 6575, unit: "Angstrom")))
        let code = try await state.analysisCodeAnswer(.init(analysis: fit.id, run: "20261109-130000-0001"))
        XCTAssertEqual(code.run?.id, "20261109-130000-0001")
        XCTAssertTrue(code.run?.python?.contains("recipe.fit_profile(") == true)
        do {
            _ = try await state.analysisCodeAnswer(.init(analysis: fit.id, run: "nope"))
            XCTFail("no such run")
        } catch let failure as ToolFailureReason {
            XCTAssertTrue("\(failure)".contains("list_analysis_runs"), "\(failure)")
        }
    }
}

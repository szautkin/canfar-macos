// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit
import XCTest
@testable import Verbinal

/// The analysis package ships in the app as its source, whole (plan 55
/// 2.2): the app deploys it to the person's CANFAR home from the bundle.
final class AnalysisPackageBundleTests: XCTestCase {
    func testTheAppShipsTheAnalysisPackageAsItsSourceAlone() throws {
        let package = try XCTUnwrap(Bundle.main.url(forResource: "verbinal_analysis", withExtension: nil),
                                    "the folder resource is missing from the app")
        for file in ["__init__.py", "runner.py", "envelope.py", "environment.py", "integrity.py",
                     "known_answers.py", "requirements.json", "recipes/__init__.py"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: package.appendingPathComponent(file).path), file)
        }
        let root = package.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        let files = try XCTUnwrap(FileManager.default.enumerator(at: package, includingPropertiesForKeys: nil))
        let everything = files.compactMap { $0 as? URL }.map { url in
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            XCTAssertTrue(path.hasPrefix(root), path)
            return String(path.dropFirst(root.count))
        }
        XCTAssertTrue(everything.contains("runner.py"), "the folder was read: \(everything)")
        let strays = everything.filter { $0.contains("__pycache__") || $0.hasSuffix(".pyc") || $0.hasPrefix("tests") }
        XCTAssertEqual(strays, [], "run the package's tests with python3 -B, and keep its tests out of Resources/")
    }

    /// The template redshift's reach, which refuses before the run (plan 65),
    /// is its library's rest range and its recipe's least redshift: a
    /// template added, or LEAST_Z changed, and this says the descriptor is behind.
    func testTheTemplateRedshiftsReachIsItsLibraryAndItsRecipes() throws {
        let package = try XCTUnwrap(Bundle.main.url(forResource: "verbinal_analysis", withExtension: nil))
        struct Index: Decodable { struct Template: Decodable { let rest: [Double] }; let templates: [Template] }
        let index = try JSONDecoder().decode(Index.self, from: Data(contentsOf: package.appendingPathComponent("templates/index.json")))
        let reach = try XCTUnwrap(SpectrumAnalyses.templateRedshift.inputs.reach)
        XCTAssertEqual(reach.rest.lowerBound / 1e-10, try XCTUnwrap(index.templates.compactMap(\.rest.first).min()), accuracy: 1e-6)
        XCTAssertEqual(reach.rest.upperBound / 1e-10, try XCTUnwrap(index.templates.compactMap(\.rest.last).max()), accuracy: 1e-6)

        let recipe = try String(contentsOf: package.appendingPathComponent("recipes/spec_template_redshift.py"), encoding: .utf8)
        let line = try XCTUnwrap(recipe.split(separator: "\n").first { $0.hasPrefix("LEAST_Z = ") })
        XCTAssertEqual(Double(line.dropFirst("LEAST_Z = ".count)), reach.leastZ)
        XCTAssertNotNil(SpectrumAnalyses.templateRedshift.parameter(reach.zmax), "its largest redshift is one of its parameters")
    }

    /// Every CANFAR recipe's Show Code entry function must accept `seed=`, because
    /// AnalysisPython.script always passes it (QA astronomer audit S6).
    func testEveryRecipeFunctionAcceptsSeedForShowCode() throws {
        let package = try XCTUnwrap(Bundle.main.url(forResource: "verbinal_analysis", withExtension: nil))
        var checked = 0
        for analysis in AnalysisCatalog.standard.all {
            guard case .canfar(_, _, let entry) = analysis.engine else { continue }
            let id = analysis.id
            let text = try String(contentsOf: package.appendingPathComponent("recipes/\(id).py"), encoding: .utf8)
            // The whole header, however many lines it is written on.
            let header = try XCTUnwrap(text.range(of: #"(?ms)^def \#(entry)\(.*?\)\s*(->[^:\n]*)?:[ \t]*(#[^\n]*)?$"#,
                                                  options: .regularExpression).map { String(text[$0]) }, "\(id): missing def \(entry)")
            XCTAssertTrue(header.contains("seed="), "\(id): \(header) must accept seed= for Show Code")
            checked += 1
        }
        XCTAssertGreaterThanOrEqual(checked, 7, "every CANFAR recipe")
    }
}

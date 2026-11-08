// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest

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
        let everything = FileManager.default.enumerator(at: package, includingPropertiesForKeys: nil)?
            .compactMap { ($0 as? URL)?.path.replacingOccurrences(of: package.path + "/", with: "") } ?? []
        let strays = everything.filter { $0.contains("__pycache__") || $0.hasSuffix(".pyc") || $0.hasPrefix("tests") }
        XCTAssertEqual(strays, [], "run the package's tests with python3 -B, and keep its tests out of Resources/")
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalPi

/// Covers the off-actor dependency scan behind `NotebookModel.checkDependencies`.
///
/// `checkDependencies` hands plain value inputs to a detached task, does the
/// blocking `pip list` work inside the extracted `nonisolated` helper
/// `scanMissingPackages` (which captures no `self`), then marshals the result
/// back to the MainActor. Which packages the code asks for is checked without
/// a subprocess; what is missing, against a shell script in place of Python.
final class NotebookDependencyScanTests: XCTestCase {

    // A path guaranteed not to be a launchable interpreter.
    private let unreachablePython = "/nonexistent/path/to/python3-\(UUID().uuidString)"

    /// A script that answers as `python -m pip list` would.
    private func fakePython(_ body: String) throws -> String {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("python-\(UUID().uuidString)")
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url.path
    }

    // MARK: - Direct helper tests (nonisolated, off-actor)

    func testScanMissingPackagesReturnsEmptyWhenOnlyStdlibImports() {
        let sources = [
            "import os\nimport sys",
            "from collections import defaultdict\nimport json",
        ]
        // All imports are stdlib → no pip names → guard short-circuits before
        // any subprocess, so the python path is never consulted.
        let missing = NotebookModel.scanMissingPackages(
            sources: sources,
            pythonPath: unreachablePython
        )
        XCTAssertTrue(missing.isEmpty, "stdlib-only imports should yield no missing packages")
    }

    func testScanMissingPackagesReturnsEmptyWhenNoImports() {
        let missing = NotebookModel.scanMissingPackages(
            sources: ["x = 1\nprint(x)", "# a comment only"],
            pythonPath: unreachablePython
        )
        XCTAssertTrue(missing.isEmpty)
    }

    func testNothingIsOfferedWhenPipListFails() throws {
        let sources = ["import numpy"]
        XCTAssertEqual(NotebookModel.scanMissingPackages(sources: sources, pythonPath: unreachablePython), [])
        let failing = try fakePython("exit 1")
        XCTAssertEqual(NotebookModel.scanMissingPackages(sources: sources, pythonPath: failing), [])
    }

    func testThirdPartyImportsAreAskedFor() {
        let sources = [
            "import numpy as np",
            "from pandas import DataFrame\nimport requests",
        ]
        XCTAssertEqual(Set(DependencyScanner.requiredPackages(in: sources)), ["numpy", "pandas", "requests"])
    }

    func testModuleNamesMapToPipNames() {
        let sources = ["import cv2\nfrom PIL import Image\nimport yaml"]
        XCTAssertEqual(Set(DependencyScanner.requiredPackages(in: sources)), ["opencv-python", "Pillow", "PyYAML"])
    }

    func testStandardLibraryImportsAreNotAskedFor() {
        let sources = ["import os\nimport numpy\nfrom json import loads\nimport requests",
                       "import tarfile, codecs, zoneinfo, tomllib\nfrom array import array"]
        XCTAssertEqual(Set(DependencyScanner.requiredPackages(in: sources)), ["numpy", "requests"])
    }

    func testImportsAreReadAsPythonReadsThem() {
        let source = #"""
        from   numpy import x
        import\#tscipy
        import os; import astropy.io.fits as fits, emcee  # see, evilpkg
        import \
            photutils
        from . import local
        import $(id), --extra-index-url=x
        """
        import docstring
        """
        s = "a; import quoted"
        """#
        XCTAssertEqual(DependencyScanner.extractImports(from: [source]),
                       ["numpy", "scipy", "os", "astropy", "emcee", "photutils"])
    }

    func testAListLongerThanThePipeIsReadAndNamesAreNormalized() throws {
        // Far more than a pipe holds: waiting before reading would never end.
        let python = try fakePython("""
        printf '['
        i=0
        while [ $i -lt 4000 ]; do
          printf '{"name": "a-package-with-a-rather-long-name-%s", "version": "1.0"},' $i
          i=$((i+1))
        done
        printf '{"name": "Typing.Extensions", "version": "1.0"}]'
        """)
        XCTAssertEqual(NotebookModel.scanMissingPackages(sources: ["import typing_extensions, emcee"],
                                                         pythonPath: python), ["emcee"])
    }

    // MARK: - checkDependencies MainActor state

    @MainActor
    func testCheckDependenciesDoesNothingWithoutPython() {
        let model = NotebookModel()
        model.cells = [NotebookCell(cellType: .code, source: "import numpy")]

        model.checkDependencies(pythonPath: nil)

        XCTAssertNil(model.dependencyScan, "no scan is begun")
        XCTAssertTrue(model.missingPackages.isEmpty)
        XCTAssertFalse(model.showDependencyAlert)
    }

    @MainActor
    func testCheckDependenciesOffersWhatTheCodeCellsMiss() async throws {
        let python = try fakePython(#"echo '[{"name": "numpy", "version": "2.0"}]'"#)
        let model = NotebookModel()
        model.cells = [NotebookCell(cellType: .code, source: "import numpy\nimport emcee"),
                       NotebookCell(cellType: .markdown, source: "import astropy")]

        model.checkDependencies(pythonPath: python)
        await model.dependencyScan?.value

        XCTAssertEqual(model.missingPackages, ["emcee"])
        XCTAssertTrue(model.showDependencyAlert)
    }
}

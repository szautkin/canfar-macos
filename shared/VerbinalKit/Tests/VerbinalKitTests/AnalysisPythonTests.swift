// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import XCTest
@testable import VerbinalKit

/// A CANFAR run as Python (plan 55 2.9): the recipe's function on the run's
/// own spectrum, every value written out — a spectral one converted from the
/// band's unit by astropy — with the run's seed, then what it found by name.
final class AnalysisPythonTests: XCTestCase {
    private let fit = SpectrumAnalyses.fitLineProfile

    private func run(parameters: [String: JSONValue], unit: String = "nm") throws -> AnalysisRun {
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "20261109-104233-0001" })
            .call(for: AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "vos:a.fits", name: "a.fits")],
                                       band: .init(lower: 655, upper: 657.5, unit: unit), parameters: parameters))
        return AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: FixtureEngine.holding(call))
    }

    func testARunKeptInStorageIsItsFunctionOnItsOwnInputWithItsValuesAndSeed() throws {
        let made = try run(parameters: ["components": .int(2), "centres": .array([.double(656.3), .double(656.5)])])
        let script = try XCTUnwrap(AnalysisPython.script(fit, run: made, package: ".verbinal/analysis/1.0.0",
                                                         input: .kept(project: "Verbinal-Analysis/HD 1")))
        XCTAssertTrue(script.hasPrefix("# Fit line profile 1.0.0, run 20261109-104233-0001, from Verbinal.\n"))
        XCTAssertTrue(script.contains(#"sys.path.insert(0, os.path.expanduser("~/.verbinal/analysis/1.0.0"))"#))
        XCTAssertTrue(script.contains("from verbinal_analysis.recipes import spec_fit_line_profile as recipe"))
        XCTAssertTrue(script.contains(#"folder = os.path.expanduser("~/Verbinal-Analysis/HD 1")"#))
        XCTAssertTrue(script.contains(#"{"table": "runs/20261109-104233-0001/inputs/0.ecsv"}"#), "the run's own input")
        XCTAssertTrue(script.contains("found = recipe.fit_profile(\n    spectrum.x, spectrum.flux, spectrum.sigma,\n"))
        XCTAssertTrue(script.contains("    components=2,\n    profile=\"gaussian\",\n    continuum=\"linear\",\n"),
                      "every value, the defaults too, in the descriptor's order")
        XCTAssertTrue(script.contains(#"    centres=u.Quantity([656.3, 656.5], "nm").to_value(spectrum.x_unit, equivalencies=u.spectral()),"#),
                      "typed in the band's unit, converted to the data's")
        XCTAssertTrue(script.contains("import astropy.units as u"))
        XCTAssertTrue(script.contains("    draws=200,\n"))
        XCTAssertTrue(script.contains(#"    seed="20261109-104233-0001","#), "the run's draws")
        XCTAssertTrue(script.contains("recipe.measured(found, spectrum)"))
    }

    func testWithNoSpectralValueThereIsNoUnitsImportAndARunOnTheMacNamesAFile() throws {
        let made = try run(parameters: [:])
        let script = try XCTUnwrap(AnalysisPython.script(fit, run: made, package: ".verbinal/analysis/1.0.0", input: .notKept))
        XCTAssertFalse(script.contains("astropy.units"))
        XCTAssertTrue(script.contains("    centres=[],\n"), "none given: none, with nothing to convert")
        XCTAssertTrue(script.contains("not in your CANFAR storage: export its band (655 to 657.5 nm)\n# as ECSV from Spec Viewer"))
        XCTAssertTrue(script.contains(#"{"table": "spectrum.ecsv"}"#))
    }

    func testValuesArePythonLiterals() {
        XCTAssertEqual(AnalysisPython.literal(.bool(true)), "True")
        XCTAssertEqual(AnalysisPython.literal(.null), "None")
        XCTAssertEqual(AnalysisPython.literal(.array([.int(1), .double(2.5), .string("a\"b")])), #"[1, 2.5, "a\"b"]"#)
        XCTAssertEqual(AnalysisPython.literal(.object(["b": .int(1), "a": .bool(false)])), #"{"a": False, "b": 1}"#)
    }
}

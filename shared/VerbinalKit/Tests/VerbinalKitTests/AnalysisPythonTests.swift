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
        XCTAssertTrue(script.hasPrefix("# Fit line profile \(fit.version), run 20261109-104233-0001, from Verbinal.\n"))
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

    /// Plan 68 T1: a baseline on the whole spectrum, its windows typed in nm on
    /// a spectrum kept in Å: its code converts them from the unit its record
    /// says, as the run did — as typed, they hold none of the spectrum.
    func testWindowsWithoutABandAreConvertedFromTheUnitTheRunSays() throws {
        let baseline = SpectrumAnalyses.baseline
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "20261114-184828-0fe6" })
            .call(for: AnalysisRequest(analysis: baseline.id, inputs: [.init(identity: "vos:hd1.fits", name: "hd1.fits")],
                                       parameters: ["exclude": .array([.array([.double(654.5), .double(656)])])],
                                       parametersUnit: "nm"))
        let made = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: FixtureEngine.holding(call))
        let script = try XCTUnwrap(AnalysisPython.script(baseline, run: made, package: ".verbinal/analysis/1.5.0",
                                                         input: .kept(project: "Verbinal-Analysis/HD 1")))
        XCTAssertTrue(script.contains("import astropy.units as u"), script)
        XCTAssertTrue(script.contains(#"    exclude=u.Quantity([[654.5, 656.0]], "nm").to_value(spectrum.x_unit, equivalencies=u.spectral()),"#),
                      script)
        XCTAssertTrue(script.contains("    order=1,\n"))
    }

    /// Plan 66 P1: moments' code is its function on the run's input, with its
    /// clip, the rms when given, and the seed every recipe takes (the recipe
    /// test `test_it_takes_the_call_show_code_writes` makes this very call).
    func testMomentsCodeCallsItsFunctionWithItsValuesAndSeed() throws {
        let moments = SpectrumAnalyses.lineMoments
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "20261113-143356-49a9" })
            .call(for: AnalysisRequest(analysis: moments.id, inputs: [.init(identity: "vos:co.ecsv", name: "co.ecsv")],
                                       band: .init(lower: 230.531, upper: 230.555, unit: "GHz"),
                                       parameters: ["clip": .double(3), "rms": .double(0.05)]))
        let made = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: FixtureEngine.holding(call))
        let script = try XCTUnwrap(AnalysisPython.script(moments, run: made, package: ".verbinal/analysis/1.4.3",
                                                         input: .kept(project: "Verbinal-Analysis/16293-2422")))
        XCTAssertTrue(script.contains("from verbinal_analysis.recipes import spec_line_moments as recipe"))
        XCTAssertTrue(script.contains("found = recipe.line_moments(\n    spectrum.x, spectrum.flux, spectrum.sigma,\n    clip=3.0,\n    rms=0.05,\n"),
                      script)
        XCTAssertTrue(script.contains(#"    seed="20261113-143356-49a9","#))
        XCTAssertFalse(script.contains("astropy.units"), "no value on the spectral axis")
        // Seen live: moments' script said "the spectrum the run fitted" and "the Monte Carlo draws" —
        // it fits nothing and draws nothing.
        XCTAssertFalse(script.contains("fitted"), script)
        XCTAssertTrue(script.contains("# The spectrum the run measured, cut to its band"), script)
        XCTAssertTrue(script.contains(#"    seed="20261113-143356-49a9",  # its seed: any random draws, as the run drew them"#), script)
    }

    /// A redshift needs the axis in Å and the medium, whatever the spectrum's
    /// own unit: its code as Python hands it them, so it gives the run's z.
    func testAnAnalysisOfAnAbsoluteAxisIsHandedItInAngstroms() throws {
        let redshift = SpectrumAnalyses.templateRedshift
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "20261111-010000-0003" })
            .call(for: AnalysisRequest(analysis: redshift.id, inputs: [.init(identity: "a", name: "a.fits")]))
        let made = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: FixtureEngine.holding(call))
        let script = try XCTUnwrap(AnalysisPython.script(redshift, run: made, package: ".verbinal/analysis/1.3.0",
                                                         input: .kept(project: "Verbinal-Analysis/Q 1")))
        XCTAssertTrue(script.contains("found = recipe.template_redshift(\n    *recipe.in_angstrom(spectrum),\n"), script)
        XCTAssertTrue(script.contains("    medium=spectrum.medium,"))
        XCTAssertTrue(script.canBeConverted(to: .ascii), "plain ASCII, as code is typed")

        let normalize = SpectrumAnalyses.normalizeContinuum
        let otherCall = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "20261111-010000-0004" })
            .call(for: AnalysisRequest(analysis: normalize.id, inputs: [.init(identity: "a", name: "a.fits")]))
        let other = AnalysisRun(call: otherCall, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: FixtureEngine.holding(otherCall))
        let plain = try XCTUnwrap(AnalysisPython.script(normalize, run: other, package: ".verbinal/analysis/1.3.0", input: .notKept))
        XCTAssertTrue(plain.contains("    spectrum.x, spectrum.flux, spectrum.sigma,"), "the spectrum's own unit will do for the rest")
        XCTAssertFalse(plain.contains("medium=spectrum.medium"))
    }

    /// A recipe that needs each spectrum's time and place is handed them, so
    /// its code as Python gives the run's numbers.
    func testAnAnalysisOfObservationsIsHandedThem() throws {
        let velocity = SpectrumAnalyses.radialVelocity
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "20261111-010000-0001" })
            .call(for: AnalysisRequest(analysis: velocity.id, inputs: [.init(identity: "a", name: "a.fits"), .init(identity: "b", name: "b.fits")]))
        let made = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: FixtureEngine.holding(call))
        let script = try XCTUnwrap(AnalysisPython.script(velocity, run: made, package: ".verbinal/analysis/1.2.0",
                                                         input: .kept(project: "Verbinal-Analysis/HD 1")))
        XCTAssertTrue(script.contains("found = recipe.radial_velocities(\n    xs, ys, sigmas,\n"))
        XCTAssertTrue(script.contains("    observations=[source.observation for source in sources],"))
        XCTAssertTrue(script.canBeConverted(to: .ascii), "plain ASCII, as code is typed")
        XCTAssertTrue(script.contains("# The spectra the run used, as Spec Viewer read them"), "not any one analysis's word")
        XCTAssertTrue(script.contains("# The recipe's own function on the spectra the run used,"), "several, said as several")

        // Stack epochs asks for them too since plan 59 1.3; one that does not ask is not handed them.
        let normalize = SpectrumAnalyses.normalizeContinuum
        let normalizeCall = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "20261111-010000-0002" })
            .call(for: AnalysisRequest(analysis: normalize.id, inputs: [.init(identity: "a", name: "a.fits")]))
        let normalized = AnalysisRun(call: normalizeCall, cacheKey: nil, startedAt: Date(), finishedAt: Date(),
                                     envelope: FixtureEngine.holding(normalizeCall))
        let other = try XCTUnwrap(AnalysisPython.script(normalize, run: normalized, package: ".verbinal/analysis/1.2.0", input: .notKept))
        XCTAssertFalse(other.contains("observations="), "only one that asks")
    }

    /// What an analysis is told of an observation, read from an ESPaDOnS
    /// product's own keywords.
    func testAnObservationSaysWhenWhereAndItsFrame() {
        var header = FITSHeader()
        for (keyword, value) in [("MJD-OBS", "55971.4403676"), ("EXPTIME", "1.0"), ("LATITUDE", "19.825252"),
                                 ("LONGITUD", "-155.468876"), ("TELESCOP", "CFHT 3.6m")] {
            header.add(FITSCard(keyword: keyword, value: value, comment: ""))
        }
        var observation = SpectrumHeader.observation([header])
        XCTAssertEqual(observation.siteLatitude, 19.825252)
        XCTAssertEqual(observation.siteLongitude, -155.468876)
        XCTAssertNil(observation.siteElevation)
        observation.frameCorrection = .init(frame: "heliocentric", velocity: -24324)
        let meta = Dictionary(uniqueKeysWithValues: observation.meta)
        XCTAssertEqual(meta["mjd"], "55971.4403676")
        XCTAssertEqual(meta["longitude"], "-155.468876")
        XCTAssertEqual(meta["telescope"], "CFHT 3.6m")
        XCTAssertEqual(meta["frame"], "heliocentric")
        XCTAssertEqual(meta["frame_velocity"], "-24324.0")
        XCTAssertNil(meta["elevation"], "only what is known")
    }

    func testValuesArePythonLiterals() {
        XCTAssertEqual(AnalysisPython.literal(.bool(true)), "True")
        XCTAssertEqual(AnalysisPython.literal(.null), "None")
        XCTAssertEqual(AnalysisPython.literal(.array([.int(1), .double(2.5), .string("a\"b")])), #"[1, 2.5, "a\"b"]"#)
        XCTAssertEqual(AnalysisPython.literal(.object(["b": .int(1), "a": .bool(false)])), #"{"a": False, "b": 1}"#)
    }

    /// A run's record can come from shared storage: nothing in it may leave its comment or literal.
    func testNothingInARunsRecordRunsAsCode() throws {
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "x\nimport evil # coding: utf_7" })
            .call(for: AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "vos:a.fits", name: "a.fits")],
                                       band: .init(lower: 655, upper: 657, unit: "nm\r\nevil()")))
        let made = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: FixtureEngine.holding(call))
        for input in [AnalysisPython.Input.notKept, .kept(project: "p\n\"q")] {
            let script = try XCTUnwrap(AnalysisPython.script(fit, run: made, package: "a\nb", input: input))
            for line in script.split(whereSeparator: \.isNewline) {
                XCTAssertFalse(line.hasPrefix("import evil") || line.hasPrefix("evil"), script)
            }
            XCTAssertNil(script.split(separator: "\n")[0].range(of: #"coding[=:]"#, options: .regularExpression))
        }
        XCTAssertEqual(AnalysisPython.literal(.string("a\"\\\n\r\t\u{1}é/")), #""a\"\\\n\r\t\u0001é/""#)
    }
}

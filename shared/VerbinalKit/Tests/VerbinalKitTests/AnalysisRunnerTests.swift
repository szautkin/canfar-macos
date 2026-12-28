// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
@testable import VerbinalKit
import XCTest

/// The runner and the result's contract (plan 55 2.1): a request is checked
/// before anything is sent, a blocked analysis is never sent, a run is
/// reused only for the same data, and a result that breaks the contract is
/// refused, whichever engine gave it.
final class AnalysisRunnerTests: XCTestCase {
    private let fit = SpectrumAnalyses.fitLineProfile
    private static let native = AnalysisDescriptor(
        id: "spec_line_measures", version: "1.0.0", title: "Line measures",
        summary: "Measures a line in a band.", method: "direct integration",
        area: .spectrum, engine: .native(basedOn: "specutils.analysis.line_flux"),
        inputs: .init(.spectrum, band: .required),
        outputs: [.init("flux", "Line flux", .value(.lineFlux))], usualSeconds: 0...0)
    private let catalog = AnalysisCatalog([SpectrumAnalyses.fitLineProfile, AnalysisRunnerTests.native])

    private let source = AnalysisInput(identity: "caom:HST/oezt010e0/oezt010e0_x1d.fits", name: "oezt010e0_x1d.fits",
                                       checksum: "md5:1f2e")
    private let band = AnalysisBand(lower: 6540, upper: 6590, unit: "Angstrom")

    private func request(_ parameters: [String: JSONValue] = [:], inputs: [AnalysisInput]? = nil,
                         band: AnalysisBand?? = nil) -> AnalysisRequest {
        AnalysisRequest(analysis: fit.id, inputs: inputs ?? [source], band: band ?? self.band, parameters: parameters)
    }

    private func runner(_ engines: [any AnalysisEngine], cache: (any AnalysisCache)? = AnalysisMemoryCache()) -> AnalysisRunner {
        AnalysisRunner(catalog: catalog, engines: engines, cache: cache, newRunID: { "20261109-104233-0001" })
    }

    private func failure(_ work: () async throws(AnalysisFailure) -> AnalysisOutcome) async -> AnalysisFailure? {
        do {
            _ = try await work()
            return nil
        } catch {
            return error
        }
    }

    // MARK: - Checked before anything is sent

    func testARequestThatBreaksItsDescriptorIsRefusedByNameAndNeverSent() async {
        let engine = FixtureEngine(kind: .canfar)
        let runner = runner([engine])
        let cases: [(AnalysisRequest, AnalysisFailure)] = [
            (request(band: .some(nil)), .invalidInput(input: "band", why: "It needs a band: give one, or select one in the viewer.")),
            (request(band: AnalysisBand(lower: 6590, upper: 6540, unit: "Angstrom")),
             .invalidInput(input: "band", why: "The band must go from a lower to a higher value.")),
            (request(inputs: []), .invalidInput(input: "sources", why: "It takes 1 spectrum, not 0.")),
            (request(["components": .int(5)]), .invalidInput(input: "components", why: "components must be from 1 to 3.")),
            (request(["shape": .string("voigt")]),
             .invalidInput(input: "shape", why: "shape is not one of its parameters (components, profile, continuum, centres, draws, sigmaFrom).")),
            (AnalysisRequest(analysis: "spec_nothing", inputs: [source]), .unknownAnalysis("spec_nothing")),
        ]
        for (request, expected) in cases {
            let failure = await failure { () async throws(AnalysisFailure) in try await runner.run(request) }
            XCTAssertEqual(failure, expected)
        }
        let sent = await engine.calls
        XCTAssertEqual(sent, [], "nothing that breaks its descriptor reaches an engine")
        // Each refusal is one sentence, as the person and an assistant read it.
        XCTAssertEqual(AnalysisFailure.invalidInput(input: "components", why: "components must be from 1 to 3.").english,
                       "components must be from 1 to 3.")
        for (_, failure) in cases { XCTAssertFalse(failure.english.hasSuffix(".."), failure.english) }
    }

    func testABlockedAnalysisIsNeverSentAndSaysWhy() async {
        let engine = FixtureEngine(kind: .canfar, availability: .blocked(.needs(["specutils"])))
        let runner = runner([engine])
        let failure = await failure { () async throws(AnalysisFailure) in try await runner.run(request()) }
        XCTAssertEqual(failure, .blocked(.needs(["specutils"])))
        XCTAssertEqual(failure?.code, "needsPackages")
        XCTAssertEqual(failure?.english, "The compute image needs specutils: Get Ready for Analyses.")
        let sent = await engine.calls
        XCTAssertEqual(sent, [])
    }

    func testWithoutAnEngineOfItsKindItIsBlockedNotLost() async {
        let runner = runner([FixtureEngine(kind: .native)])
        let availability = await runner.availability(of: fit)
        XCTAssertEqual(availability, .blocked(.noEngine(.canfar)))
        let failure = await failure { () async throws(AnalysisFailure) in try await runner.run(request()) }
        XCTAssertEqual(failure, .blocked(.noEngine(.canfar)))
    }

    // MARK: - A run

    func testEachAnalysisGoesToItsOwnEngineWithEveryParameterResolved() async throws {
        let canfar = FixtureEngine(kind: .canfar)
        let native = FixtureEngine(kind: .native)
        let runner = runner([canfar, native])
        let outcome = try await runner.run(request(["profile": .string("voigt")]))
        XCTAssertFalse(outcome.reused)
        let run = outcome.run
        XCTAssertEqual(run.id, "20261109-104233-0001")
        XCTAssertEqual(run.analysis, fit.id)
        XCTAssertEqual(run.version, fit.version)
        XCTAssertEqual(run.engine, .canfar)
        XCTAssertEqual(run.method, fit.method)
        XCTAssertEqual(run.parameters, ["components": .int(1), "profile": .string("voigt"), "continuum": .string("linear"),
                                        "centres": .array([]), "draws": .int(200), "sigmaFrom": .string("auto")])
        XCTAssertEqual(run.inputs, [source])
        XCTAssertEqual(run.band, band)
        XCTAssertNotNil(run.cacheKey)
        let toCanfar = await canfar.calls.count
        let toNative = await native.calls.count
        XCTAssertEqual(toCanfar, 1)
        XCTAssertEqual(toNative, 0)

        let measured = try await runner.run(AnalysisRequest(analysis: Self.native.id, inputs: [source], band: band))
        XCTAssertEqual(measured.run.engine, .native)
        let nowNative = await native.calls.count
        XCTAssertEqual(nowNative, 1)
    }

    func testTheSameDataAndParametersReuseTheRunUnlessAskedToRunAgain() async throws {
        let engine = FixtureEngine(kind: .canfar)
        let runner = runner([engine])
        let first = try await runner.run(request())
        let again = try await runner.run(request(["components": .int(1), "draws": .double(200)]))
        XCTAssertTrue(again.reused, "a default given or left out is the same run")
        XCTAssertEqual(again.run, first.run)
        var sent = await engine.calls.count
        XCTAssertEqual(sent, 1)

        let rerun = try await runner.run(request(), rerun: true)
        XCTAssertFalse(rerun.reused)
        _ = try await runner.run(request(["components": .int(2)]))
        sent = await engine.calls.count
        XCTAssertEqual(sent, 3, "run again, and another parameter, each run anew")
    }

    /// Found live, 2026-11-10: the recipe's σ had changed, and Run offered
    /// the earlier run's. A result from other code is never reused.
    func testAResultFromOtherCodeIsNeverReused() async throws {
        let engine = FixtureEngine(kind: .canfar, code: "manifest-a")
        let runner = runner([engine])
        _ = try await runner.run(request())
        let same = try await runner.run(request())
        XCTAssertTrue(same.reused, "the same code, data and values")
        await engine.set(code: "manifest-b")
        let changed = try await runner.run(request())
        XCTAssertFalse(changed.reused, "the code changed")
        let sent = await engine.calls.count
        XCTAssertEqual(sent, 2)
    }

    func testDataWithoutAChecksumIsNeverReused() async throws {
        let engine = FixtureEngine(kind: .canfar)
        let runner = runner([engine])
        let unknown = AnalysisInput(identity: "/Users/someone/spectrum.csv", name: "spectrum.csv")
        let first = try await runner.run(request(inputs: [unknown]))
        XCTAssertNil(first.run.cacheKey)
        let second = try await runner.run(request(inputs: [unknown]))
        XCTAssertFalse(second.reused)
        let sent = await engine.calls.count
        XCTAssertEqual(sent, 2)
    }

    func testTheCacheKeyIsTheDataNotTheNameOrTheRun() throws {
        func key(_ input: AnalysisInput, _ parameters: [String: JSONValue] = [:], runID: String = "a") throws -> String? {
            AnalysisRunner.cacheKey(of: try AnalysisRunner.call(for: request(parameters, inputs: [input]), of: fit, runID: runID))
        }
        let base = try key(source)
        XCTAssertEqual(base?.count, 64)
        XCTAssertEqual(try key(source, runID: "b"), base)
        XCTAssertEqual(try key(AnalysisInput(identity: source.identity, name: "renamed.fits", checksum: source.checksum)), base)
        XCTAssertNotEqual(try key(AnalysisInput(identity: source.identity, name: source.name, checksum: "md5:9999")), base)
        XCTAssertNotEqual(try key(AnalysisInput(identity: source.identity, name: source.name, choice: "COL3", checksum: source.checksum)), base)
        XCTAssertNotEqual(try key(source, ["continuum": .string("constant")]), base)
        // Who asked for a run is its provenance, never its identity (2026-11-12).
        var asked = request(inputs: [source])
        asked.by = .assistant
        let call = try AnalysisRunner.call(for: asked, of: fit, runID: "a")
        XCTAssertEqual(call.by, .assistant)
        XCTAssertEqual(AnalysisRunner.cacheKey(of: call), base)
    }

    /// Plan 68 T1: a run with no band says the unit its spectral parameters
    /// are in — 654.5 nm is not 654.5 Å — and that unit is part of what it
    /// is; with a band, or with no such value given, there is none to say.
    func testWithoutABandTheUnitOfItsSpectralValuesIsPartOfTheRun() throws {
        let baseline = SpectrumAnalyses.baseline
        let windows: [String: JSONValue] = ["exclude": .array([.array([.double(654.5), .double(656)])])]
        func call(_ parameters: [String: JSONValue], unit: String?, band: AnalysisBand? = nil) throws -> AnalysisCall {
            try AnalysisRunner.call(for: AnalysisRequest(analysis: baseline.id, inputs: [source], band: band,
                                                         parameters: parameters, parametersUnit: unit),
                                    of: baseline, runID: "a")
        }
        let inNanometres = try call(windows, unit: "nm")
        XCTAssertEqual(inNanometres.parametersUnit, "nm")
        XCTAssertEqual(inNanometres.spectralParametersUnit, "nm")
        let key = try XCTUnwrap(AnalysisRunner.cacheKey(of: inNanometres))
        XCTAssertNotEqual(AnalysisRunner.cacheKey(of: try call(windows, unit: "Angstrom")), key)
        XCTAssertNotEqual(AnalysisRunner.cacheKey(of: try call(windows, unit: nil)), key)

        XCTAssertNil(try call([:], unit: "nm").parametersUnit, "no window given: nothing to say the unit of")
        let banded = try call(windows, unit: "nm", band: AnalysisBand(lower: 6500, upper: 6600, unit: "Angstrom"))
        XCTAssertNil(banded.parametersUnit, "with a band, its unit says it")
        XCTAssertEqual(banded.spectralParametersUnit, "Angstrom")
    }

    /// A run kept before plan 68 is found again: without the unit, the key is
    /// the one the code made before it could say one.
    func testAKeyWithoutTheUnitIsTheOneMadeBefore() throws {
        // Made by the code at 07b99806 for this call at version 1.1.0; a bump updates the key (1.4.0).
        let before = "ffd7cbb04a28a731cf2af5811b57e075c45f25a0f2e9e275fda530e628a74f49"
        let call = try AnalysisRunner.call(for: request(["centres": .array([.double(6563)])]), of: fit, runID: "a")
        XCTAssertNil(call.parametersUnit)
        XCTAssertEqual(AnalysisRunner.cacheKey(of: call), before)
    }

    /// The unit is kept in the run's record; a record kept before reads, with none.
    func testARunKeepsTheUnitOfItsSpectralValuesAndOneKeptBeforeReads() throws {
        let baseline = SpectrumAnalyses.baseline
        let call = try AnalysisRunner.call(for: AnalysisRequest(analysis: baseline.id, inputs: [source],
                                                                parameters: ["exclude": .array([.array([.double(654.5), .double(656)])])],
                                                                parametersUnit: "nm"),
                                           of: baseline, runID: "20261114-184828-0fe6")
        let run = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(timeIntervalSince1970: 0),
                              finishedAt: Date(timeIntervalSince1970: 1), envelope: FixtureEngine.holding(call))
        XCTAssertEqual(try AnalysisRun.decoded(from: run.data()).parametersUnit, "nm")
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: run.data()) as? [String: Any])
        XCTAssertNotNil(old["parametersUnit"])
        old["parametersUnit"] = nil
        let kept = try AnalysisRun.decoded(from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(kept.parametersUnit, "kept before: no unit said")
        XCTAssertNil(kept.spectralParametersUnit)
    }

    /// A run keeps who asked for it, in its record; one kept before says no one.
    func testARunKeepsWhoAskedForIt() throws {
        var asked = request()
        asked.by = .assistant
        let call = try AnalysisRunner.call(for: asked, of: fit, runID: "20261112-150000-0001")
        let run = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(timeIntervalSince1970: 0),
                              finishedAt: Date(timeIntervalSince1970: 1), envelope: FixtureEngine.holding(call))
        XCTAssertEqual(run.by, .assistant)
        let again = try AnalysisRun.decoded(from: run.data())
        XCTAssertEqual(again.by, .assistant)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: run.data()) as? [String: Any])
        old["by"] = nil
        XCTAssertNil(try AnalysisRun.decoded(from: JSONSerialization.data(withJSONObject: old)).by, "kept before: no one said")
    }

    // MARK: - What comes back

    func testWhatTheRecipeRefusesOrFailsComesBackAsItsFailure() async {
        let engine = FixtureEngine(kind: .canfar)
        let runner = runner([engine])
        let answers: [(AnalysisEnvelope, AnalysisFailure)] = [
            (.init(analysis: fit.id, version: fit.version, status: .invalidInput,
                   problem: .init(code: "tooFewPoints", input: "band", text: "The band holds 3 points; a fit needs 8.")),
             .invalidInput(input: "band", why: "The band holds 3 points; a fit needs 8.")),
            (.init(analysis: fit.id, version: fit.version, status: .failed,
                   problem: .init(code: "fitDiverged", text: "The fit did not converge.")),
             .failed(code: "fitDiverged", text: "The fit did not converge.", details: nil)),
            ({ var withLog = AnalysisEnvelope(analysis: fit.id, version: fit.version, status: .failed,
                                              problem: .init(code: "recipeFailed", text: "The analysis stopped."))
               withLog.details = "Traceback (most recent call last): …"
               return withLog }(),
             .failed(code: "recipeFailed", text: "The analysis stopped.", details: "Traceback (most recent call last): …")),
        ]
        for (envelope, expected) in answers {
            await engine.set(answer: { _ in envelope })
            let failure = await failure { () async throws(AnalysisFailure) in try await runner.run(request(), rerun: true) }
            XCTAssertEqual(failure, expected)
        }
    }

    func testAResultThatBreaksTheContractIsRefusedAndNeverReused() async throws {
        let engine = FixtureEngine(kind: .canfar)
        let cache = AnalysisMemoryCache()
        let runner = runner([engine], cache: cache)
        await engine.set(answer: { call in
            var envelope = FixtureEngine.holding(call)
            envelope.values["centre_1"] = nil
            envelope.products["profile"] = "../elsewhere.ecsv"
            return envelope
        })
        let failure = await failure { () async throws(AnalysisFailure) in try await runner.run(request()) }
        XCTAssertEqual(failure, .badResult(["it gives no centre_<n>", "product profile is not inside products/: ../elsewhere.ecsv"]))

        await engine.set(answer: { FixtureEngine.holding($0) })
        let next = try await runner.run(request())
        XCTAssertFalse(next.reused, "a refused result is never kept")
    }

    func testAnEnginesOwnErrorAndACancellationAreSaidAsSuch() async {
        struct Broken: Error {}
        let engine = FixtureEngine(kind: .canfar, answer: { _ in throw Broken() })
        let runner = runner([engine])
        let broken = await failure { () async throws(AnalysisFailure) in try await runner.run(request()) }
        XCTAssertEqual(broken?.code, "engineFailed")

        await engine.set(answer: { _ in throw CancellationError() })
        let cancelled = await failure { () async throws(AnalysisFailure) in try await runner.run(request()) }
        XCTAssertEqual(cancelled, .cancelled)
    }

    // MARK: - The envelope

    func testTheEnvelopeReadsWhatARecipePrints() throws {
        let json = #"""
        { "analysis": "spec_fit_line_profile", "version": "1.1.0", "status": "ok",
          "values": { "flux_1": { "value": 3.1e-15, "sigma": 0.2e-15, "unit": "erg / (s cm2)" },
                      "chi2r": { "value": 1.04 } },
          "series": { "model": { "x": [6560, 6563], "y": [1.0, 2.5] } },
          "products": { "profile": "products/HD12345_Halpha_profile.ecsv" },
          "warnings": [ { "code": "noErrorColumn", "text": "σ from the scatter." },
                        { "code": "monteCarloFailures", "text": "3 of 200 Monte Carlo refits did not converge; each σ comes from the rest.",
                          "args": { "failed": 3, "draws": 200 } } ],
          "env": { "python": "3.11.15", "astropy": "8.0.1" },
          "timing": { "seconds": 1.8 } }
        """#
        let envelope = try JSONDecoder().decode(AnalysisEnvelope.self, from: Data(json.utf8))
        XCTAssertEqual(envelope.values["flux_1"], .init(value: 3.1e-15, sigma: 0.2e-15, unit: "erg / (s cm2)"))
        XCTAssertEqual(envelope.products["profile"], "products/HD12345_Halpha_profile.ecsv")
        XCTAssertEqual(envelope.warnings.first?.code, "noErrorColumn")
        XCTAssertNil(envelope.warnings.first?.args, "a warning with no numbers, as older runs have them")
        // Its numbers by name, for the app to say it in the person's language.
        XCTAssertEqual(envelope.warnings.last?.number("failed"), 3)
        XCTAssertEqual(envelope.warnings.last?.number("draws"), 200)
        XCTAssertNil(envelope.warnings.last?.number("lost"))
        XCTAssertEqual(envelope.timing?.seconds, 1.8)

        let failed = try JSONDecoder().decode(AnalysisEnvelope.self, from: Data(#"""
        { "analysis": "spec_fit_line_profile", "version": "1.4.0", "status": "packageChanged",
          "problem": { "code": "packageChanged", "text": "recipes/fit.py is not what the manifest says." } }
        """#.utf8))
        XCTAssertEqual(failed.values, [:])
        XCTAssertEqual(failed.problems(for: fit), [])
        XCTAssertEqual(try JSONDecoder().decode(AnalysisEnvelope.self, from: JSONEncoder().encode(envelope)), envelope)
    }

    func testTheContractNamesEachBreak() throws {
        var envelope = AnalysisEnvelope(analysis: "spec_other", version: "0.9.0", status: .failed)
        envelope.values["chi2r"] = .init(value: .nan)
        envelope.values["fwhm_1"] = .init(value: 2, sigma: -1, unit: "Angstrom")
        envelope.series["model"] = .init(x: [1, 2], y: [1])
        XCTAssertEqual(envelope.problems(for: fit), [
            "it answers for spec_other, not spec_fit_line_profile",
            "it was made by version 0.9.0, not \(fit.version)",
            "it says failed without saying why",
            "chi2r is not a finite number",
            "fwhm_1's σ is not a finite number ≥ 0",
            "series model has 2 x and 1 y",
        ])
        var unitless = FixtureEngine.holding(try AnalysisRunner.call(for: request(), of: fit, runID: "r"))
        unitless.values["flux_1"]?.unit = nil
        XCTAssertEqual(unitless.problems(for: fit), ["flux_1 has no unit"])
        for path in ["products/a.ecsv", "products/run/a.ecsv"] { XCTAssertTrue(AnalysisEnvelope.isProductPath(path), path) }
        for path in ["a.ecsv", "/products/a.ecsv", "products/../a", "products/", "products//a"] {
            XCTAssertFalse(AnalysisEnvelope.isProductPath(path), path)
        }
    }

    func testARunsRecordReadsBackToTheMillisecondAndReadsOneWithout() throws {
        let call = try AnalysisRunner.call(for: request(), of: fit, runID: "r")
        let run = AnalysisRun(call: call, cacheKey: "k", startedAt: Date(timeIntervalSince1970: 1_794_200_000.123),
                              finishedAt: Date(timeIntervalSince1970: 1_794_200_001.456), envelope: FixtureEngine.holding(call))
        let text = String(decoding: try run.data(), as: UTF8.self)
        XCTAssertTrue(text.contains(#""finishedAt" : "2026-11-09T04:53:21.456Z""#), text)
        let back = try AnalysisRun.decoded(from: try run.data())
        XCTAssertEqual(back.finishedAt.timeIntervalSince1970, 1_794_200_001.456, accuracy: 0.0005)
        XCTAssertEqual(back.envelope, run.envelope)
        let older = text.replacingOccurrences(of: "21.456Z", with: "21Z")
        XCTAssertEqual(try AnalysisRun.decoded(from: Data(older.utf8)).finishedAt.timeIntervalSince1970, 1_794_200_001)
    }

    func testARunIDSortsByWhenAndIsAFolderName() {
        let id = AnalysisRunner.runID(at: Date(timeIntervalSince1970: 1_794_200_000))
        XCTAssertNotNil(id.range(of: #"^\d{8}-\d{6}-[0-9a-f]{4}$"#, options: .regularExpression), id)
        XCTAssertTrue(id.hasPrefix("20261109-0453"), id)
    }

    func testAResultWithNumbersThatAreNoneOrUnitsLeftOutBreaksTheContract() throws {
        var envelope = FixtureEngine.holding(try AnalysisRunner.call(for: request(), of: fit, runID: "r"))
        envelope.values["centre_2"] = .init(value: 1)
        envelope.series["model"] = .init(x: [0, .nan], y: [0, 1])
        envelope.timing = .init(seconds: .infinity)
        XCTAssertEqual(envelope.problems(for: fit), [
            "centre_2 has no unit",
            "series model holds a number that is not finite",
            "its time is not a finite number ≥ 0",
        ])
        for path in ["products/.", "products/./a", "products/a\nb", "products\\a", "products/a\u{0}"] {
            XCTAssertFalse(AnalysisEnvelope.isProductPath(path), path)
        }
    }

    func testAWholeNumberTooLargeIsOutOfRangeNotAFraction() throws {
        let components = try XCTUnwrap(fit.parameter("components"))
        for large in [JSONValue.int(.max), .double(1e18), .double(1e300)] {
            XCTAssertEqual(components.checked(large), .failure(.outOfRange(lower: 1, upper: 3)), "\(large)")
        }
    }

    func testAnEmptyParametersUnitIsNone() throws {
        let call = try AnalysisRunner.call(
            for: AnalysisRequest(analysis: fit.id, inputs: [source], parameters: ["centres": .array([.double(6563)])],
                                 parametersUnit: " "),
            of: AnalysisDescriptor(id: fit.id, version: fit.version, title: fit.title, summary: fit.summary, method: fit.method,
                                   area: fit.area, engine: fit.engine, inputs: .oneSpectrum, parameters: fit.parameters,
                                   outputs: fit.outputs, usualSeconds: fit.usualSeconds),
            runID: "r")
        XCTAssertNil(call.parametersUnit)
    }

    func testACancelledRequestIsACancellationNotAFailure() async {
        let engine = FixtureEngine(kind: .canfar, answer: { _ in throw URLError(.cancelled) })
        let runner = runner([engine])
        let failure = await failure { () async throws(AnalysisFailure) in try await runner.run(request()) }
        XCTAssertEqual(failure, .cancelled)
    }

    func testARunIdIsItsTimeInUTCAndTheMemoryCacheKeepsOnlySoMany() async throws {
        XCTAssertTrue(AnalysisRunner.runID(at: Date(timeIntervalSince1970: 1_794_200_000.9)).hasPrefix("20261109-045320-"))
        let cache = AnalysisMemoryCache(capacity: 2)
        let call = try AnalysisRunner.call(for: request(), of: fit, runID: "r")
        for key in ["a", "b", "c"] {
            await cache.keep(AnalysisRun(call: call, cacheKey: key, startedAt: Date(), finishedAt: Date(),
                                         envelope: FixtureEngine.holding(call)))
        }
        let a = await cache.run(for: "a"), c = await cache.run(for: "c")
        XCTAssertNil(a)
        XCTAssertNotNil(c)
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// A CANFAR analysis end to end against a fake home on /arc that answers
/// as the session's watcher does (plan 55 2.3): the package deployed once,
/// the source sent as the spectrum the viewer reads, the request in the
/// run's own folder, the stub through Remote Compute, the envelope back.
@MainActor
final class CanfarEngineTests: XCTestCase {
    private var arc = FakeArc()
    private var user = "me"
    private var image = "images.canfar.net/p/compute:1"
    private var compute: RemoteComputeService!
    private var package: AnalysisPackage!
    private var workplace = CanfarEngine.Workplace.storage("Verbinal-Analysis/HD 1")
    private var environment = ComputeEnvironment(persistence: nil)
    /// Products brought back to a project on this Mac, by path.
    private var brought: [String: Data] = [:]

    override func setUp() async throws {
        arc = FakeArc()
        environment = ComputeEnvironment(persistence: nil)
        package = try XCTUnwrap(AnalysisPackage.bundled(), "the app bundles the analysis package")
        compute = RemoteComputeService(
            runs: ComputeRunStore(persistence: nil),
            sessions: FakeComputeSessions([.compute(id: "s1", status: "Running")]), files: arc,
            username: { [unowned self] in user }, configuration: { [unowned self] in .init(image: image, cores: 2, ram: 8) },
            registryAuth: { nil }, pollInterval: .milliseconds(10))
    }

    private func engine(package: AnalysisPackage?? = nil, userSite: (any ComputeFolderChanges)? = nil,
                        sources: CanfarEngine.Sources? = nil) -> CanfarEngine {
        let deployer = (package ?? self.package).map { AnalysisDeployer(files: arc, package: $0, changes: ChangeLog()) }
        return CanfarEngine(compute: compute, files: arc, deployer: deployer, environment: environment,
                            username: { [unowned self] in user },
                            workplace: { [unowned self] in workplace }, sources: sources ?? { _, _ in .spectrum(Self.spectrum) },
                            products: { [unowned self] path, data in brought[path] = data },
                            dataURL: { "https://cadc.example/files/x.fits" }, userSite: userSite, waitStep: .milliseconds(5))
    }

    /// The account's user site, as storage says when it last changed.
    private final class SiteFolder: ComputeFolderChanges, @unchecked Sendable {
        @Guarded var changed: Date? = Date(timeIntervalSince1970: 1_800_000_000)
        @Guarded var fails = false
        @Guarded private(set) var asked: [String] = []
        func folderChanged(username: String, path: String) async throws -> Date? {
            $asked.withValue { $0.append(path) }
            if fails { throw URLError(.timedOut) }
            return changed
        }
    }

    /// Plan 55: a check is stale once the account's ~/.local has changed
    /// since — a package there may now hide the image's — read through
    /// storage, with no session.
    func testACheckIsStaleOnceTheUserSiteHasChangedSince() async throws {
        XCTAssertEqual(CanfarEngine.userSiteFolder(python: "3.11.15"), ".local/lib/python3.11/site-packages")
        XCTAssertNil(CanfarEngine.userSiteFolder(python: nil))
        XCTAssertNil(CanfarEngine.userSiteFolder(python: "three"))
        XCTAssertEqual(ComputeEnvReport.fromHome("/arc/home/someone/.local/lib/python3.11/site-packages"),
                       ".local/lib/python3.11/site-packages")

        let site = SiteFolder()
        arc.answer = { _, _ in
            .printing(ComputeEnvironmentTests.liveCheck.replacingOccurrences(of: ComputeEnvironmentTests.liveManifest,
                                                                             with: self.package.manifestHash))
        }
        let engine = engine(userSite: site)
        let report = try await engine.verify()
        XCTAssertEqual(report.userSitePath, ".local/lib/python3.11/site-packages", "where the check found it")
        XCTAssertEqual(report.userSite, "1800000000", "when it last changed, kept with the report")
        XCTAssertEqual(site.asked, [".local/lib/python3.11/site-packages"])

        await engine.noteUserSiteChange(on: image, as: user)
        XCTAssertEqual(environment.state(of: image, manifest: package.manifestHash), .verified(report), "unchanged")
        site.fails = true
        await engine.noteUserSiteChange(on: image, as: user)
        XCTAssertEqual(environment.state(of: image, manifest: package.manifestHash), .verified(report),
                       "a read that failed concludes nothing")
        site.fails = false
        site.changed = Date(timeIntervalSince1970: 1_800_000_600)
        await engine.noteUserSiteChange(on: image, as: user)
        XCTAssertEqual(environment.state(of: image, manifest: package.manifestHash), .stale(report, .userSiteChanged))
    }

    private func runner(_ engine: CanfarEngine) -> AnalysisRunner {
        AnalysisRunner(catalog: .standard, engines: [engine], newRunID: { "20261109-104233-0001" })
    }

    /// 6500–6620 Å in 1 Å steps, with errors.
    static let spectrum: Spectrum1D = {
        let x = (0...120).map { 6500.0 + Double($0) }
        return Spectrum1D(spectralUnit: .angstroms, fluxUnit: .fLambdaCGS, medium: .vacuum,
                          segments: [.make(spectral: x, flux: x.map { _ in 1e-15 }, uncertainty: x.map { _ in 1e-17 })!],
                          provenance: .init(reader: "test", hdu: 1, detail: "synthetic"))!
    }()

    private let source = AnalysisInput(identity: "caom:HST/o1/o1_x1d.fits", name: "o1_x1d.fits", checksum: "md5:1")

    private func request(band: AnalysisBand = .init(lower: 6550, upper: 6575, unit: "Angstrom")) -> AnalysisRequest {
        AnalysisRequest(analysis: SpectrumAnalyses.fitLineProfile.id, inputs: [source], band: band,
                        parameters: ["components": .int(2)])
    }

    // MARK: - A run

    /// A source goes with what it is — its object, instrument, frame, a radio
    /// line's rest — so the run's product carries it and opens as its source
    /// did (plan 66 piece 0); each key once, beside the time and place an
    /// analysis that asks for them gets.
    func testASourceGoesWithWhatItIs() async throws {
        arc.answer = { request, _ in .printing(FakeArc.envelope(for: request)) }
        var o = Spectrum1D.Observation()
        o.object = "HD 12345"
        o.instrument = "ESPaDOnS"
        o.dateObs = "2012-02-14T05:00:00"
        o.restWavelength = 6.5628e-7
        o.frameCorrection = .init(frame: "heliocentric", velocity: -24324)
        // When and from where (plan 68 T6): in what it is, and in what an analysis of observations asks.
        o.mjd = 55971.2083
        o.exposure = 1.2
        o.siteLatitude = 19.8253
        o.siteLongitude = -155.4689
        o.siteElevation = 4204
        let described = try XCTUnwrap(Spectrum1D(spectralUnit: .angstroms, fluxUnit: .fLambdaCGS, medium: .air,
                                                 segments: Self.spectrum.segments, observation: o,
                                                 provenance: .init(reader: "test", hdu: 1, detail: "synthetic")))
        let runner = runner(engine(sources: { _, _ in .spectrum(described) }))
        _ = try await runner.run(AnalysisRequest(analysis: SpectrumAnalyses.stackEpochs.id, inputs: [
            source, AnalysisInput(identity: "caom:HST/o2/o2_x1d.fits", name: "o2_x1d.fits", checksum: "md5:2"),
        ]))
        let table = try XCTUnwrap(arc.text("Verbinal-Analysis/HD 1/runs/20261109-104233-0001/inputs/0.ecsv"))
        for line in ["#   object: HD 12345", "#   instrument: ESPaDOnS", "#   rest_wavelength: 6.5628e-07",
                     "#   frame: heliocentric", "#   medium: air"] {
            XCTAssertTrue(table.contains(line), "\(line) in\n\(table.prefix(1200))")
        }
        for key in ["date_obs", "frame", "frame_velocity", "mjd", "exposure", "latitude", "longitude", "elevation"] {
            XCTAssertEqual(table.components(separatedBy: "#   \(key): ").count - 1, 1, "\(key) once")
        }
        XCTAssertTrue(table.contains("#   latitude: 19.8253"), String(table.prefix(1200)))
    }

    /// Plan 66 P2: a baseline's line windows go in the spectrum's own unit, as its band does —
    /// given in GHz on a spectrum kept in Å, each low end first again.
    func testRangesGoInTheSpectrumsUnitLowFirst() async throws {
        arc.answer = { request, _ in .printing(FakeArc.envelope(for: request)) }
        let ghz = { (angstrom: Double) in 2.99792458e18 / angstrom / 1e9 }
        let runner = runner(engine())
        _ = try await runner.run(AnalysisRequest(analysis: SpectrumAnalyses.baseline.id, inputs: [source],
                                                 band: .init(lower: ghz(6619), upper: ghz(6501), unit: "GHz"),
                                                 parameters: ["exclude": .array([.array([.double(ghz(6560)), .double(ghz(6545))])])]))
        let sent = try XCTUnwrap(arc.json("Verbinal-Analysis/HD 1/runs/20261109-104233-0001/request.json"))
        let window = try XCTUnwrap(((sent["parameters"] as? [String: Any])?["exclude"] as? [[Double]])?.first)
        XCTAssertEqual(window[0], 6545, accuracy: 1e-6, "low first, in Å")
        XCTAssertEqual(window[1], 6560, accuracy: 1e-6)
    }

    /// Plan 68 T1: with no band — a baseline on the whole spectrum — the windows still go in the
    /// spectrum's own unit, from the unit the run was set up in. As typed, in nm on a spectrum
    /// kept in Å, they held none of its channels, and the line was fitted through.
    func testRangesGoInTheSpectrumsUnitWithoutABand() async throws {
        arc.answer = { request, _ in .printing(FakeArc.envelope(for: request)) }
        let runner = runner(engine())
        _ = try await runner.run(AnalysisRequest(analysis: SpectrumAnalyses.baseline.id, inputs: [source],
                                                 parameters: ["exclude": .array([.array([.double(654.5), .double(656.0)])])],
                                                 parametersUnit: "nm"))
        let sent = try XCTUnwrap(arc.json("Verbinal-Analysis/HD 1/runs/20261109-104233-0001/request.json"))
        XCTAssertNil(sent["band"], "the whole spectrum")
        let window = try XCTUnwrap(((sent["parameters"] as? [String: Any])?["exclude"] as? [[Double]])?.first)
        XCTAssertEqual(window[0], 6545, accuracy: 1e-6, "in Å, not nm")
        XCTAssertEqual(window[1], 6560, accuracy: 1e-6)
    }

    func testARunDeploysOnceSendsTheBandAndReadsTheEnvelope() async throws {
        arc.answer = { request, _ in .printing(FakeArc.envelope(for: request)) }
        let runner = runner(engine())
        let outcome = try await runner.run(request())
        XCTAssertEqual(outcome.run.envelope.values["centre_1"]?.unit, "Angstrom")

        // The package, its manifest last.
        let root = ".verbinal/analysis/\(package.version)"
        XCTAssertEqual(Set(arc.uploadOrder.filter { $0.hasPrefix(root) }), Set(package.files.keys.map { "\(root)/\($0)" } + ["\(root)/manifest.json"]))
        XCTAssertEqual(arc.uploadOrder.last { $0.hasPrefix(root) }, "\(root)/manifest.json")

        // The source, cut to the band, as ECSV with its units.
        let folder = "Verbinal-Analysis/HD 1/runs/20261109-104233-0001"
        let table = try XCTUnwrap(arc.text("\(folder)/inputs/0.ecsv"))
        XCTAssertTrue(table.contains("# - {name: wavelength, unit: Angstrom, datatype: float64}"))
        XCTAssertTrue(table.contains("#   identity: \"caom:HST/o1/o1_x1d.fits\""))
        XCTAssertEqual(table.split(separator: "\n").filter { $0.hasPrefix("65") }.count, 26, "6550…6575 Å")

        // The request the package reads.
        let sent = try XCTUnwrap(arc.json("\(folder)/request.json"))
        XCTAssertEqual(sent["analysis"] as? String, "spec_fit_line_profile")
        XCTAssertEqual(sent["workdir"] as? String, "~/Verbinal-Analysis/HD 1")
        XCTAssertEqual(sent["result"] as? String, "runs/20261109-104233-0001/result.json")
        XCTAssertEqual((sent["parameters"] as? [String: Any])?["components"] as? Int, 2)
        let input = try XCTUnwrap((sent["inputs"] as? [[String: Any]])?.first)
        XCTAssertEqual(input["table"] as? String, "runs/20261109-104233-0001/inputs/0.ecsv")
        XCTAssertEqual(input["points"] as? Int, 26)
        XCTAssertEqual(input["medium"] as? String, "vacuum")

        // The stub, and Remote Compute naming the analysis.
        let run = try XCTUnwrap(compute.runs.find("analysis-20261109-104233-0001"))
        XCTAssertTrue(run.code.contains(#"os.path.expanduser("~/.verbinal/analysis/\#(package.version)")"#), run.code)
        XCTAssertTrue(run.code.contains(#"os.path.expanduser("~/\#(folder)/request.json")"#), run.code)
        XCTAssertEqual(run.purpose, .init(analysis: "spec_fit_line_profile", title: "Fit line profile",
                                          runID: "20261109-104233-0001", workdir: "Verbinal-Analysis/HD 1"))
        XCTAssertEqual(RemoteComputeView.title(of: run), "You · Fit line profile · ok")

        // Another app run finds this very manifest there, and sends none of the package.
        arc.uploadOrder = []
        _ = try await self.runner(engine()).run(request(), rerun: true)
        XCTAssertFalse(arc.uploadOrder.contains { $0.hasPrefix(root) })
    }

    func testAnAnswerCutShortIsReadWholeFromTheRunsFolder() async throws {
        arc.answer = { request, store in
            store("\(request.workdirFromHome)/\(request.result)", FakeArc.envelope(for: request))
            return .init(status: "ok", stdout: "{\"analysis\":", truncated: true)
        }
        let outcome = try await runner(engine()).run(request())
        XCTAssertEqual(outcome.run.envelope.status, .ok)
    }

    func testAResultFileIsReadWhenTheLastLinePrintedIsNotTheAnswer() async throws {
        arc.answer = { request, store in
            store("\(request.workdirFromHome)/\(request.result)", FakeArc.envelope(for: request))
            return .init(stdout: "UserWarning: deprecated\n")
        }
        let outcome = try await runner(engine()).run(request())
        XCTAssertEqual(outcome.run.envelope.status, .ok)
    }

    func testARunGoneFromTheListIsNotWaitedFor() async {
        do {
            _ = try await engine().finished("analysis-nowhere")
            XCTFail("there is no such run")
        } catch {
            XCTAssertEqual((error as? AnalysisFailure)?.code, "noResult")
        }
    }

    func testARunGivenUpStillTakesItsScratchAway() async throws {
        workplace = .mac
        var running: Task<Void, Never>?
        arc.answer = { request, _ in
            running?.cancel()
            return .printing(FakeArc.envelope(for: request))
        }
        let engine = engine()
        running = Task { _ = try? await self.runner(engine).run(self.request()) }
        await running?.value
        XCTAssertEqual(arc.removed, [".verbinal/exec/scratch/20261109-104233-0001"])
    }

    func testAProductTooLargeToBringBackStaysInStorage() async throws {
        workplace = .mac
        arc.answer = { request, _ in
            self.arc.put("\(request.workdirFromHome)/products/x.ecsv", Data(count: CanfarEngine.maxProductBytes + 1))
            return .printing(FakeArc.envelope(for: request))
        }
        do {
            _ = try await runner(engine()).run(request())
            XCTFail("it does not fit")
        } catch {
            XCTAssertEqual(error.code, "productNotKept")
        }
        XCTAssertTrue(arc.removed.isEmpty)
        XCTAssertTrue(brought.isEmpty)
    }

    func testAPackageChangedInTheHomeIsDeployedAgainAndRunOnce() async throws {
        var attempts = 0
        arc.answer = { request, _ in
            attempts += 1
            return attempts == 1
                ? .printing(#"{"analysis":"spec_fit_line_profile","version":"\#(SpectrumAnalyses.fitLineProfile.version)","status":"packageChanged","problem":{"code":"packageChanged","text":"numpy.py is not Verbinal's."}}"#)
                : .printing(FakeArc.envelope(for: request))
        }
        let outcome = try await runner(engine()).run(request())
        XCTAssertEqual(outcome.run.envelope.status, .ok)
        XCTAssertNotNil(compute.runs.find("analysis-20261109-104233-0001-2"), "the second attempt is its own compute run")
        XCTAssertEqual(arc.uploadOrder.filter { $0.hasSuffix("/manifest.json") }.count, 2, "deployed, then deployed again")
        XCTAssertEqual(arc.removed.filter { $0.hasPrefix(".verbinal/analysis/") }.count, 1,
                       "its folder goes first: a file written over is still an extra one")
    }

    func testAFailedRecipeSaysItsSentenceWithItsLogBehindDetails() async {
        arc.answer = { _, _ in
            .init(status: "ok", stdout: #"{"analysis":"spec_fit_line_profile","version":"\#(SpectrumAnalyses.fitLineProfile.version)","status":"failed","problem":{"code":"recipeFailed","text":"The analysis stopped: ValueError."}}"#,
                  stderr: "Traceback (most recent call last):\n  ValueError: bad\n")
        }
        do {
            _ = try await runner(engine()).run(request())
            XCTFail("it failed")
        } catch {
            XCTAssertEqual(error, .failed(code: "recipeFailed", text: "The analysis stopped: ValueError.",
                                          details: "Traceback (most recent call last):\n  ValueError: bad"))
        }
    }

    func testNoAnswerFromTheSessionIsSaidAsSuch() async {
        arc.answer = { _, _ in .init(status: "timeout", stdout: "", stderr: "killed") }
        do {
            _ = try await runner(engine()).run(request())
            XCTFail("no envelope")
        } catch {
            XCTAssertEqual(error.code, "timeout")
        }
    }

    func testAMacProjectsRunHasAScratchFolderOfItsOwnThatGoesOnceItsProductsAreBack() async throws {
        workplace = .mac
        let scratch = ".verbinal/exec/scratch/20261109-104233-0001"
        arc.answer = { request, store in
            store("\(request.workdirFromHome)/products/x.ecsv", "# %ECSV 1.0\n")
            return .printing(FakeArc.envelope(for: request))
        }
        let outcome = try await runner(engine()).run(request())
        XCTAssertTrue(arc.uploadOrder.contains("\(scratch)/runs/20261109-104233-0001/request.json"), "the run in its own scratch")
        XCTAssertEqual(compute.runs.find("analysis-20261109-104233-0001")?.purpose?.workdir, scratch)
        XCTAssertEqual(brought, ["products/x.ecsv": Data("# %ECSV 1.0\n".utf8)], "the product, into the project on this Mac")
        XCTAssertEqual(outcome.run.envelope.products["profile"], "products/x.ecsv")
        XCTAssertEqual(arc.removed, [scratch], "the scratch removed after it")

        // A product that cannot come back fails the run, saying where it is;
        // its scratch stays, so it is not lost.
        arc.answer = { request, _ in .printing(FakeArc.envelope(for: request)) }
        do {
            _ = try await runner(engine()).run(request(), rerun: true)
            XCTFail("the product did not come back")
        } catch {
            XCTAssertEqual(error.code, "productNotKept")
            XCTAssertTrue(error.english.contains("It is still in your storage, at \(scratch)/products/x.ecsv."), error.english)
        }
        XCTAssertEqual(arc.removed, [scratch])

        // A run that fails otherwise leaves no scratch behind.
        arc.answer = { _, _ in .init(status: "timeout") }
        do {
            _ = try await runner(engine()).run(request(), rerun: true)
            XCTFail("no envelope")
        } catch {
            XCTAssertEqual(error.code, "timeout")
        }
        XCTAssertEqual(arc.removed, [scratch, scratch])
    }

    // MARK: - The environment (plan 55 2.4)

    func testTheFirstRunChecksTheEnvironmentInItsOwnRequestAndTheNextDoesNot() async throws {
        var checked: [Bool] = []
        arc.answer = { request, store in
            checked.append(request.check)
            if request.check {
                // The package as this build deploys it checked itself.
                store("\(request.workdirFromHome)/runs/20261109-104233-0001/check.json",
                      ComputeEnvironmentTests.liveCheck.replacingOccurrences(of: ComputeEnvironmentTests.liveManifest, with: self.package.manifestHash))
            }
            return .printing(FakeArc.envelope(for: request))
        }
        _ = try await runner(engine()).run(request())
        let sent = try XCTUnwrap(arc.json("Verbinal-Analysis/HD 1/runs/20261109-104233-0001/request.json"))
        XCTAssertEqual(sent["check"] as? Bool, true)
        XCTAssertEqual(sent["dataURL"] as? String, "https://cadc.example/files/x.fits")
        guard case .verified(let report) = environment.state(of: image, manifest: package.manifestHash) else {
            return XCTFail("the check that rode with the run is kept: \(environment.state(of: image, manifest: package.manifestHash))")
        }
        XCTAssertEqual(report.knownAnswersPassed, 5)
        _ = try await runner(engine()).run(request(), rerun: true)
        XCTAssertEqual(checked, [true, false], "checked once; the next run trusts the report that holds")
    }

    func testAReportThatHoldsBlocksAnAnalysisItLacksAndNothingIsSent() async throws {
        var report = try ComputeEnvReport(check: Data(ComputeEnvironmentTests.check("scipy", "missing").utf8), image: image)
        report.packageManifest = package.manifestHash
        environment.record(report)
        XCTAssertEqual(engine().availability(of: SpectrumAnalyses.fitLineProfile), .blocked(.needs(["scipy"])))
        do {
            _ = try await runner(engine()).run(request())
            XCTFail("blocked")
        } catch {
            XCTAssertEqual(error, .blocked(.needs(["scipy"])))
        }
        XCTAssertTrue(compute.runs.runs.isEmpty, "a blocked analysis is never sent")
    }

    func testWhatTheSessionLacksBlocksTheRunAndAFailedImportMakesTheReportStale() async throws {
        arc.answer = { _, _ in
            .printing(#"{"analysis":"spec_fit_line_profile","version":"\#(SpectrumAnalyses.fitLineProfile.version)","status":"failed","problem":{"code":"needsPackages","input":"specutils","text":"The compute image needs specutils."}}"#)
        }
        do {
            _ = try await runner(engine()).run(request())
            XCTFail("it lacks specutils")
        } catch {
            XCTAssertEqual(error, .blocked(.needs(["specutils"])))
        }

        var report = try ComputeEnvReport(check: Data(ComputeEnvironmentTests.liveCheck.utf8), image: image)
        report.packageManifest = package.manifestHash
        environment.record(report)
        arc.answer = { _, _ in
            .init(stdout: #"{"analysis":"spec_fit_line_profile","version":"\#(SpectrumAnalyses.fitLineProfile.version)","status":"failed","problem":{"code":"recipeFailed","text":"The analysis stopped: ImportError: undefined symbol."}}"# + "\n")
        }
        do {
            _ = try await runner(engine()).run(request(), rerun: true)
            XCTFail("the import failed")
        } catch {
            XCTAssertEqual(error.code, "recipeFailed")
        }
        XCTAssertEqual(environment.state(of: image, manifest: package.manifestHash), .stale(report, .importFailed))
    }

    func testVerifyNowChecksInAScratchFolderOfItsOwnAndKeepsTheReport() async throws {
        var commands: [String] = []
        arc.answer = { request, _ in
            commands.append(request.command)
            return .printing(ComputeEnvironmentTests.liveCheck.replacingOccurrences(of: ComputeEnvironmentTests.liveManifest,
                                                                                    with: self.package.manifestHash))
        }
        let report = try await engine().verify()
        XCTAssertEqual(commands, ["check"])
        XCTAssertEqual(report.requirements.count, 5)
        XCTAssertEqual(environment.state(of: image, manifest: package.manifestHash), .verified(report))
        let run = try XCTUnwrap(compute.runs.runs.first)
        XCTAssertEqual(run.purpose?.analysis, "verify_compute_env")
        XCTAssertEqual(RemoteComputeView.title(of: run), "You · Check the compute environment · ok")
        let folder = try XCTUnwrap(run.purpose?.workdir)
        XCTAssertTrue(folder.hasPrefix(".verbinal/exec/scratch/check-"), folder)
        try await eventually("the scratch to be removed") { !arc.removed.isEmpty }
        XCTAssertEqual(arc.removed, [folder], "its scratch removed after it")
    }

    /// Seen live, 2026-11-10: the session ran verbinal-execution while
    /// Settings named openscience, and the check was kept as openscience's
    /// — "Ready" for an image nothing had run on. It is the session's image.
    func testACheckIsKeptAsTheImageItRanOnNotTheOneInSettings() async throws {
        let running = "images.canfar.net/p/compute:0"
        compute = RemoteComputeService(
            runs: ComputeRunStore(persistence: nil),
            sessions: FakeComputeSessions([.compute(id: "s1", status: "Running", image: running)]), files: arc,
            username: { [unowned self] in user }, configuration: { [unowned self] in .init(image: image, cores: 2, ram: 8) },
            registryAuth: { nil }, pollInterval: .milliseconds(10))
        let next = await compute.imageForNextRun()
        XCTAssertEqual(next, running)
        arc.answer = { _, _ in
            .printing(ComputeEnvironmentTests.liveCheck.replacingOccurrences(of: ComputeEnvironmentTests.liveManifest,
                                                                             with: self.package.manifestHash))
        }
        let report = try await engine().verify()
        XCTAssertEqual(report.image, running)
        XCTAssertEqual(environment.state(of: running, manifest: package.manifestHash), .verified(report))
        XCTAssertEqual(environment.state(of: image, manifest: package.manifestHash), .unverified,
                       "the image in Settings was not checked")
    }

    // MARK: - Before anything is sent

    func testABandInAnotherUnitIsTheSpectrumsAndABandOffItIsRefused() async throws {
        let converted = try CanfarEngine.range(of: .init(lower: 657.5, upper: 655, unit: "nm"), in: .angstroms)
        XCTAssertEqual(converted.lowerBound, 6550, accuracy: 1e-6)
        XCTAssertEqual(converted.upperBound, 6575, accuracy: 1e-6)
        XCTAssertTrue(converted.contains(6550) && converted.contains(6575), "the points at its edges stay in")
        arc.answer = { request, _ in .printing(FakeArc.envelope(for: request)) }
        do {
            _ = try await runner(engine()).run(request(band: .init(lower: 7000, upper: 7100, unit: "Angstrom")))
            XCTFail("the band is off the spectrum")
        } catch {
            XCTAssertEqual(error, .invalidInput(input: "band", why: "The band holds none of o1_x1d.fits's points."))
        }
        XCTAssertTrue(compute.runs.runs.isEmpty, "nothing was sent")
    }

    func testValuesGivenInTheBandsUnitReachTheRecipeInTheDatas() async throws {
        arc.answer = { request, _ in .printing(FakeArc.envelope(for: request)) }
        let inNanometres = AnalysisRequest(analysis: SpectrumAnalyses.fitLineProfile.id, inputs: [source],
                                           band: .init(lower: 655, upper: 657.5, unit: "nm"),
                                           parameters: ["centres": .array([.double(656.3)]), "components": .int(1)])
        let outcome = try await runner(engine()).run(inNanometres)
        let sent = try XCTUnwrap(arc.json("Verbinal-Analysis/HD 1/runs/20261109-104233-0001/request.json"))
        let centres = try XCTUnwrap((sent["parameters"] as? [String: Any])?["centres"] as? [Double])
        XCTAssertEqual(centres.first ?? 0, 6563, accuracy: 1e-9, "the data is in Å: the recipe compares in Å")
        XCTAssertEqual(outcome.run.parameters["centres"], .array([.double(656.3)]), "the record keeps them as given")
        XCTAssertEqual(outcome.run.band?.unit, "nm")
    }

    func testItIsReadyOnlySignedInWithAnImageAndItsPackage() async {
        let fit = SpectrumAnalyses.fitLineProfile
        XCTAssertEqual(engine().availability(of: fit), .ready)
        image = ""
        XCTAssertEqual(engine().availability(of: fit), .blocked(.noComputeImage))
        user = ""
        XCTAssertEqual(engine().availability(of: fit), .blocked(.signedOut))
        XCTAssertEqual(engine(package: .some(nil)).availability(of: fit), .blocked(.noEngine(.canfar)))
    }

    /// A session on which Verbinal's runner does not answer runs nothing: an
    /// analysis says so, by the image, and is not sent (plan 62; seen live,
    /// 2026-11-13: a fit waited on openscience:latest).
    func testASessionWithNoRunnerBlocksItByItsImage() async throws {
        let fit = SpectrumAnalyses.fitLineProfile
        let silent = CanfarEngine(compute: compute, files: arc, deployer: AnalysisDeployer(files: arc, package: package!, changes: ChangeLog()),
                                  environment: environment, username: { [unowned self] in user },
                                  workplace: { [unowned self] in workplace }, sources: { _, _ in .spectrum(Self.spectrum) },
                                  products: { _, _ in }, imageNow: { "images.canfar.net/astroai/openscience:latest" },
                                  runnerSilent: { true }, waitStep: .milliseconds(5))
        XCTAssertEqual(silent.availability(of: fit), .blocked(.noRunner(image: "openscience:latest")))
        XCTAssertEqual(AnalysisBlock.noRunner(image: "openscience:latest").code, "noRunner")
        XCTAssertTrue(AnalysisInspector.said(.noRunner(image: "openscience:latest")).contains("openscience:latest"))
    }

    // MARK: - In the app

    func testTheAppsRunnerSendsTheViewersSpectrumAndRunsAMacProjectInScratch() async throws {
        let state = AppState()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("analysis-\(UUID().uuidString).csv")
        try Data("wavelength [Angstrom],flux\n6500,1\n6600,2\n6700,1\n".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let source = try await XCTUnwrapAsync(await state.analysisWorkspace.open(url))
        XCTAssertEqual(state.analysisSpectrum(.init(identity: source.identity, name: url.lastPathComponent))?.pointCount, 3)
        XCTAssertNil(state.analysisSpectrum(.init(identity: "caom:HST/none/x.fits", name: "x.fits")), "not open, not sent")
        XCTAssertEqual(state.analysisWorkplace, .mac, "no project in storage: a scratch folder of its own")
        XCTAssertEqual(state.analyses.runner.catalog, .standard)
    }

    private func XCTUnwrapAsync<T>(_ value: T?, file: StaticString = #filePath, line: UInt = #line) async throws -> T {
        try XCTUnwrap(value, file: file, line: line)
    }

    // MARK: - Sources of every kind (plan 55 2.10)

    /// An analysis of one photometry table, or of one image, for these tests.
    private static func descriptor(_ kind: AnalysisDescriptor.DataKind) -> AnalysisDescriptor {
        AnalysisDescriptor(id: kind == .image ? "phot_test" : "sed_test", version: "1.0.0", title: "Test", summary: "A test.",
                           method: "none", area: kind == .image ? .photometry : .sed,
                           engine: .canfar(needs: [], runs: .session, calls: "test"), inputs: .init(kind),
                           outputs: [.init("n", "N", .value(.none))], usualSeconds: 1...2)
    }

    /// Runs `descriptor` on one source given by `sources`, answering a
    /// fixed envelope; the request as the package reads it.
    private func sent(_ descriptor: AnalysisDescriptor, _ sources: @escaping CanfarEngine.Sources) async throws -> [String: Any] {
        arc.answer = { request, _ in
            .printing("{\"analysis\":\"\(request.analysis)\",\"version\":\"1.0.0\",\"status\":\"ok\",\"values\":{\"n\":{\"value\":2}}}")
        }
        let runner = AnalysisRunner(catalog: AnalysisCatalog([descriptor]), engines: [engine(sources: sources)],
                                    newRunID: { "20261110-100000-0001" })
        let input = AnalysisInput(identity: "x", name: "x.fits", checksum: "sha256:ab")
        _ = try await runner.run(AnalysisRequest(analysis: descriptor.id, inputs: [input]))
        return try XCTUnwrap(arc.json("Verbinal-Analysis/HD 1/runs/20261110-100000-0001/request.json"))
    }

    func testPhotometryGoesAsECSVBesideTheRun() async throws {
        let table = try PhotometryTable.read(text: "band,wavelength [um],flux [mJy]\nJ,1.235,20.1\nW1,3.4,12.5\n")
        let request = try await sent(Self.descriptor(.photometry)) { _, kind in
            XCTAssertEqual(kind, .photometry)
            return .photometry(table)
        }
        let input = try XCTUnwrap((request["inputs"] as? [[String: Any]])?.first)
        XCTAssertEqual(input["kind"] as? String, "photometry")
        XCTAssertEqual(input["table"] as? String, "runs/20261110-100000-0001/inputs/0.ecsv")
        XCTAssertEqual(input["points"] as? Int, 2)
        XCTAssertTrue(arc.text("Verbinal-Analysis/HD 1/runs/20261110-100000-0001/inputs/0.ecsv")?.contains("\"W1\" 3.4 12.5") == true)
    }

    /// Time, place and frame go with every source, as what it is (plan 68 T6:
    /// before, only with an analysis that asked, and a Baseline or Normalize
    /// product of a spectrum as observed could not be put in a frame); an
    /// analysis that asks is given each key once.
    func testASpectrumsTimePlaceAndFrameGoWithItEachKeyOnce() async throws {
        var observation = Spectrum1D.Observation()
        observation.mjd = 55971.44
        observation.frameCorrection = .init(frame: "heliocentric", velocity: -24324)
        let x = (0...120).map { 6500.0 + Double($0) }
        let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: .angstroms, fluxUnit: .fLambdaCGS, medium: .vacuum,
                                                segments: [.make(spectral: x, flux: x.map { _ in 1e-15 }, uncertainty: nil)!],
                                                observation: observation, provenance: .init(reader: "test", hdu: 1, detail: "")))
        func descriptor(_ asks: Bool) -> AnalysisDescriptor {
            AnalysisDescriptor(id: "spec_test", version: "1.0.0", title: "Test", summary: "A test.", method: "none", area: .spectrum,
                               engine: .canfar(needs: [], runs: .session, calls: "test"), inputs: .init(.spectrum, observations: asks),
                               outputs: [.init("n", "N", .value(.none))], usualSeconds: 1...2)
        }
        let table = "Verbinal-Analysis/HD 1/runs/20261110-100000-0001/inputs/0.ecsv"
        _ = try await sent(descriptor(true)) { _, _ in .spectrum(spectrum) }
        let asked = try XCTUnwrap(arc.text(table))
        XCTAssertTrue(asked.contains("#   mjd: 55971.44\n"), asked)
        XCTAssertTrue(asked.contains("#   frame: heliocentric\n"))
        XCTAssertEqual(asked.components(separatedBy: "#   mjd: ").count - 1, 1, "once")
        _ = try await sent(descriptor(false)) { _, _ in .spectrum(spectrum) }
        let unasked = try XCTUnwrap(arc.text(table))
        XCTAssertTrue(unasked.contains("#   mjd: 55971.44\n"), "what it is: its product can still be put in a frame")
        XCTAssertTrue(unasked.contains("#   frame: heliocentric\n"))
    }

    func testAnImageIsReadWhereItIsSentOnlyWhenOnlyOnThisMac() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("image-\(UUID().uuidString).fits")
        try Data(repeating: 1, count: 2880).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let image = Self.descriptor(.image)

        var request = try await sent(image) { _, _ in .image(file: file, storagePath: "m31/r.fits", archiveURL: nil) }
        var input = try XCTUnwrap((request["inputs"] as? [[String: Any]])?.first)
        XCTAssertEqual(input["kind"] as? String, "image")
        XCTAssertEqual(input["file"] as? String, "~/m31/r.fits", "in the person's storage: read there")
        XCTAssertNil(input["url"])
        XCTAssertFalse(arc.uploadOrder.contains { $0.hasSuffix(".fits") }, "not moved")

        request = try await sent(image) { _, _ in .image(file: file, storagePath: nil, archiveURL: "https://cadc.example/files/r.fits") }
        input = try XCTUnwrap((request["inputs"] as? [[String: Any]])?.first)
        XCTAssertEqual(input["url"] as? String, "https://cadc.example/files/r.fits", "CADC's: the session fetches it")
        XCTAssertEqual(input["checksum"] as? String, "sha256:ab", "its key in the project's cache")

        request = try await sent(image) { _, _ in .image(file: file, storagePath: nil, archiveURL: nil) }
        input = try XCTUnwrap((request["inputs"] as? [[String: Any]])?.first)
        XCTAssertEqual(input["file"] as? String, "runs/20261110-100000-0001/inputs/0.fits", "only on this Mac: sent with the run")
        XCTAssertTrue(arc.uploadOrder.contains("Verbinal-Analysis/HD 1/runs/20261110-100000-0001/inputs/0.fits"))
    }

    /// Plan 59 Q7: the cache key held the package's code and not the Swift
    /// readers', so a file read differently since — a reader fixed — reused
    /// the run made on what was read before.
    func testTheCodeARunIsReusedForHoldsHowItsSpectrumWasRead() async throws {
        let found = await engine().codeIdentity()
        let identity = try XCTUnwrap(found)
        XCTAssertTrue(identity.contains(package.manifestHash), "the recipes' code")
        XCTAssertTrue(identity.contains("readers \(SpectrumFile.readerVersion)"), "and the readers': \(identity)")
    }

    // MARK: - The package

    func testThePackageIsTheBundlesFilesWithTheirManifest() throws {
        // A recipe or a template added is a new version (1.3.0 adds spec_template_redshift, 1.4.0 its F, K and
        // red-galaxy templates, 1.5.0 plan 59's recipes at 1.1.0, 1.6.0 QA astronomer fixes S1–S6, 1.7.0 the code review's fixes, 1.8.0 lines
        // kept in a clean spectrum, epochs scaled only by what stands out of their noise); a released version's files never change.
        XCTAssertEqual(package.version, "1.8.0")
        XCTAssertNotNil(package.files["verbinal_analysis/runner.py"])
        XCTAssertNotNil(package.files["verbinal_analysis/recipes/spec_normalize_continuum.py"])
        XCTAssertNotNil(package.files["verbinal_analysis/recipes/__init__.py"])
        XCTAssertFalse(package.files.keys.contains { $0.contains("__pycache__") })
        let manifest = try JSONDecoder().decode(AnalysisPackage.Manifest.self, from: package.manifest)
        XCTAssertEqual(manifest.files, package.files)
        // Compact, keys sorted: the form Python's json.dumps(sort_keys=True,
        // separators=(",", ":")) writes, so either side makes the same bytes.
        let text = String(decoding: package.manifest, as: UTF8.self)
        XCTAssertTrue(text.hasPrefix(#"{"files":{"verbinal_analysis/__init__.py":""#), text)
        XCTAssertTrue(text.hasSuffix(#"},"format":1,"version":"\#(package.version)"}"#), text)
        XCTAssertFalse(text.contains(" ") || text.contains("\\/"), text)
        XCTAssertEqual(AnalysisPackage.version(in: "x = 1\n__version__ = \"2.10.3\"\n"), "2.10.3")
        XCTAssertNil(AnalysisPackage.version(in: "__version__ = version()"))
    }

    func testAPackageReachedThroughALinkNamesItsFilesFromItsOwnFolder() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("package-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temp) }
        let real = temp.appendingPathComponent("real/verbinal_analysis")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try Data("x = 1\n".utf8).write(to: real.appendingPathComponent("a.py"))
        let link = temp.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: temp.appendingPathComponent("real"))
        XCTAssertEqual(try AnalysisPackage.paths(in: link.appendingPathComponent("verbinal_analysis")), ["a.py"])
    }

    func testTheStubQuotesItsPathsAsPythonReadsThem() {
        let stub = AnalysisRunRequest.stub(package: ".verbinal/analysis/1.0.0", request: #"Verbinal-Analysis/M "31"/runs/r/request.json"#)
        XCTAssertTrue(stub.contains(#"os.path.expanduser("~/Verbinal-Analysis/M \"31\"/runs/r/request.json")"#), stub)
        XCTAssertEqual(stub.split(separator: "\n").count, 5)
        XCTAssertTrue(stub.contains("os.umask(0o077)\n"), "what it writes is the person's alone: a session's files are public otherwise")
    }
}

/// The person's home on /arc, and the session's watcher answering what
/// lands in its inbox: an upload is what a read then finds.
final class FakeArc: ComputeFiles, @unchecked Sendable {
    struct Answer {
        var status = "ok"
        var stdout = ""
        var stderr = ""
        var truncated = false
        static func printing(_ envelope: String) -> Answer { Answer(stdout: envelope + "\n") }
    }

    /// The analysis request a stub points at, as the package reads it.
    struct Sent {
        let analysis: String
        let version: String
        let result: String
        let workdirFromHome: String
        var command = "run"
        /// Whether the request asks for the environment's check too.
        var check = false
    }

    private let lock = NSLock()
    private var stored: [String: Data] = [:]
    @Guarded var uploadOrder: [String] = []
    @Guarded var answer: (Sent, (String, String) -> Void) -> Answer = { _, _ in Answer() }

    func uploadFile(username: String, remotePath: String, fileURL: URL) async throws {
        let data = try Data(contentsOf: fileURL)
        lock.withLock {
            stored[remotePath] = data
            $uploadOrder.withValue { $0.append(remotePath) }
        }
        if remotePath.hasPrefix(RunCodeContract.inboxDir) { respond(to: data) }
    }

    func ensureFolder(username: String, path: String) async throws {}

    @Guarded private(set) var removed: [String] = []
    func put(_ path: String, _ data: Data) { lock.withLock { stored[path] = data } }

    func removeFolder(username: String, path: String) async throws {
        // As the network does: a cancelled task's request is not sent.
        try Task.checkCancellation()
        lock.withLock {
            $removed.withValue { $0.append(path) }
            stored = stored.filter { !$0.key.hasPrefix(path + "/") }
        }
    }

    func readFile(username: String, path: String, maxBytes: Int) async throws -> Data? {
        lock.withLock { stored[path] }
    }

    func text(_ path: String) -> String? { lock.withLock { stored[path] }.flatMap { String(data: $0, encoding: .utf8) } }

    func json(_ path: String) -> [String: Any]? {
        lock.withLock { stored[path] }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    /// Reads the stub's request path, then the request, and writes the out file.
    private func respond(to data: Data) {
        // The person's files land in the inbox too: only a run's request is answered.
        guard let request = try? JSONDecoder().decode(RunCodeContract.Request.self, from: data) else {
            return XCTFail("what landed in the inbox is not a run's request")
        }
        guard let start = request.code.range(of: "main(os.path.expanduser(\"~/"),
              let end = request.code.range(of: "\")))", range: start.upperBound..<request.code.endIndex) else { return }
        let path = String(request.code[start.upperBound..<end.lowerBound]).replacingOccurrences(of: "\\\"", with: "\"")
        guard let sent = json(path) else { return XCTFail("the request \(path) the stub names was not sent") }
        let workdir = (sent["workdir"] as? String ?? "").replacingOccurrences(of: "~/", with: "")
        let answer = answer(Sent(analysis: sent["analysis"] as? String ?? "", version: sent["version"] as? String ?? "",
                                 result: sent["result"] as? String ?? "", workdirFromHome: workdir,
                                 command: sent["command"] as? String ?? "run", check: sent["check"] as? Bool ?? false)) { path, text in
            self.lock.withLock { self.stored[path] = Data(text.utf8) }
        }
        let out: [String: Any] = ["id": request.id, "status": answer.status, "exit_code": 0, "stdout": answer.stdout,
                                  "stderr": answer.stderr, "truncated": answer.truncated, "duration_ms": 1200]
        guard let file = try? JSONSerialization.data(withJSONObject: out) else { return XCTFail("the answer is not JSON") }
        lock.withLock { stored[RunCodeContract.outPath(id: request.id)] = file }
    }

    /// An envelope that holds to its descriptor, as the package prints it.
    static func envelope(for sent: Sent) -> String {
        let descriptor = AnalysisCatalog.standard[sent.analysis]!
        var values: [String] = []
        var texts: [String] = []
        var series: [String] = []
        var products: [String] = []
        for output in descriptor.outputs {
            switch output.kind {
            case .value(let unit):
                values.append("\"\(output.keys.first)\":{\"value\":1,\"sigma\":0.1\(unit.hasUnit ? ",\"unit\":\"Angstrom\"" : "")}")
            case .text: texts.append("\"\(output.name)\":\"words\"")
            case .series: series.append("\"\(output.name)\":{\"x\":[1,2],\"y\":[3,4]}")
            case .product(let ext): products.append("\"\(output.name)\":\"products/x.\(ext)\"")
            }
        }
        return "{\"analysis\":\"\(sent.analysis)\",\"version\":\"\(sent.version)\",\"status\":\"ok\","
            + "\"values\":{\(values.joined(separator: ","))},\"texts\":{\(texts.joined(separator: ","))},\"series\":{\(series.joined(separator: ","))},"
            + "\"products\":{\(products.joined(separator: ","))},\"env\":{\"python\":\"3.11.15\"},\"timing\":{\"seconds\":1.8}}"
    }
}

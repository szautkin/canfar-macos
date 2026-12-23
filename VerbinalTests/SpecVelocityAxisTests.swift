// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import SwiftUI
import XCTest
import VerbinalKit
@testable import Verbinal

/// Spec Viewer's velocity axis (plan 64): offered from the file's rest, in
/// its convention and frames, named on the axis and the figure, and never
/// let into a run or a mark, which keep the spectrum's own unit.
@MainActor
final class SpecVelocityAxisTests: XCTestCase {
    private let c = PhysicalConstants.codata2018.speedOfLight

    /// A CO 2–1 spectrum as the JCMT file says it: barycentric, toward 16293-2422.
    private func co21(medium: Spectrum1D.Medium = .vacuum, rest: Bool = true) throws -> Spectrum1D {
        let x = Array(stride(from: 230.52, through: 230.56, by: 0.0005))
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: x, flux: x.map { 1 + exp(-pow(($0 - 230.535) / 0.001, 2)) }))
        var o = Spectrum1D.Observation()
        o.object = "16293-2422"
        o.restFrequency = rest ? 230.538e9 : nil
        o.velocityConvention = .radio
        o.sourceFrame = "LSRK"
        o.line = "CO 2 - 1"
        o.rightAscension = 248.095458333333
        o.declination = -24.4765555555556
        o.frameCorrection = .init(frame: "barycentric", velocity: -12673.58)
        return try XCTUnwrap(Spectrum1D(spectralUnit: .gigahertz, fluxUnit: .relative, medium: medium, segments: [segment],
                                        observation: o, provenance: .init(reader: "test", hdu: nil, detail: "")))
    }

    private func model(_ spectra: Spectrum1D...) async throws -> SpecViewerModel {
        let model = SpecViewerModel(identity: { $0.lastPathComponent })
        for (index, spectrum) in spectra.enumerated() {
            model.add(spectrum, id: "s\(index)", name: "s\(index)", from: URL(fileURLWithPath: "/tmp/s\(index).fits"))
        }
        model.selectedID = model.sources.first?.id
        try await model.waitForPlot()
        return model
    }

    private func ready(_ model: SpecViewerModel, in unit: SpectralUnit) async throws {
        try await eventually("the plot is made in the unit") { model.plot?.spectrum.spectralUnit == unit }
        XCTAssertEqual(model.plot?.spectrum.spectralUnit, unit, "the plot is made again in the unit")
    }

    func testTheAxisIsVelocityInItsConventionAndFrame() async throws {
        let model = try await model(try co21())
        let choices = model.velocityChoices
        XCTAssertEqual(choices.map(SpecAxisNames.menuLabel), ["km/s — radio, LSRK", "km/s — radio, barycentric",
                                                             "km/s — optical, LSRK", "km/s — optical, barycentric"])
        let lsrk = try XCTUnwrap(choices.first)
        model.setSpectralUnit(lsrk)
        try await ready(model, in: lsrk)
        let frame = try XCTUnwrap(SpecPlotFrame(data: try XCTUnwrap(model.plot), display: model.display, size: CGSize(width: 600, height: 400)))
        XCTAssertEqual(frame.xTitle, "Velocity, radio, LSRK (km/s)")
        // The line at 230.535 GHz: 3.9 km/s barycentric, and 10.38 more in LSRK — astropy's correction toward the source.
        let peak = try XCTUnwrap(SpectralUnit.convert(230.535, from: .gigahertz, to: lsrk))
        XCTAssertEqual(peak, c * (1 - 230.535 / 230.538) / 1000 + 10.3807, accuracy: 0.001)
    }

    /// A run and a mark keep the spectrum's own unit: a band chosen in km/s
    /// is sent in GHz, and a centre given in km/s with it (the form and the
    /// tools take it in the unit shown, plan 68 D2).
    func testARunAndAMarkKeepTheSpectrumsOwnUnit() async throws {
        let model = try await model(try co21())
        let lsrk = try XCTUnwrap(model.velocityChoices.first)
        model.setSpectralUnit(lsrk)
        let a = try XCTUnwrap(SpectralUnit.convert(230.533, from: .gigahertz, to: lsrk))
        let b = try XCTUnwrap(SpectralUnit.convert(230.537, from: .gigahertz, to: lsrk))
        model.display.band = min(a, b)...max(a, b)
        XCTAssertEqual(model.runSpectralUnit, .gigahertz)
        let band = try XCTUnwrap(model.selectedBand)
        XCTAssertEqual(band.unit, "GHz")
        XCTAssertEqual(band.lower, 230.533, accuracy: 1e-9)
        XCTAssertEqual(band.upper, 230.537, accuracy: 1e-9)

        let marks = SpecMarkActions(marks: MarkStore(persistence: nil), viewer: model)
        let mark = try XCTUnwrap(marks.markBand())
        let kept = try XCTUnwrap(SpectralMarks.span(of: mark, in: .gigahertz))
        XCTAssertEqual(kept.lowerBound, 230.533, accuracy: 1e-9, "the mark keeps GHz, not a velocity of one rest")

        let converted = SpectrumAnalyses.fitLineProfile.spectralValues(["centres": .array([.double(peakVelocity(lsrk))])],
                                                                       from: lsrk, to: .gigahertz)
        guard case .array(let centres)? = converted["centres"], case .double(let centre)? = centres.first else { return XCTFail("\(converted)") }
        XCTAssertEqual(centre, 230.535, accuracy: 1e-9, "a centre given in km/s, as the axis shows, goes in GHz")
    }

    private func peakVelocity(_ unit: SpectralUnit) -> Double { SpectralUnit.convert(230.535, from: .gigahertz, to: unit) ?? .nan }

    /// Why a call was refused as an argument; empty, and failed, when it was not.
    private func refusal(_ result: ToolResult, file: StaticString = #filePath, line: UInt = #line) -> String {
        guard case .failed(.invalidArgument(let why)) = result else {
            XCTFail("not refused as an argument: \(result)", file: file, line: line)
            return ""
        }
        return why
    }

    // MARK: - The form in the unit shown (plan 68 D2, T7)

    /// An app with the CO 2–1 spectrum selected on its first velocity axis (radio, LSRK).
    /// The CO line on its LSRK axis, in the analyses' workspace (plan 69: Remote Analysis's).
    private func onVelocity() async throws -> (state: AppState, lsrk: SpectralUnit) {
        let state = AppState()
        let viewer = state.analysisWorkspace
        _ = viewer.add(try co21(), id: "co", name: "co.fits", from: URL(fileURLWithPath: "/tmp/co21-\(UUID().uuidString).fits"))
        viewer.selectedID = viewer.sources.last?.id
        try await viewer.waitForPlot()
        let lsrk = try XCTUnwrap(viewer.velocityChoices.first)
        viewer.setSpectralUnit(lsrk)
        return (state, lsrk)
    }

    private func windows(_ value: JSONValue?) -> [[Double]] {
        guard case .array(let items)? = value else { return [] }
        return items.compactMap { item in
            guard case .array(let ends) = item else { return nil }
            return ends.compactMap { if case .double(let x) = $0 { x } else { nil } }
        }
    }

    /// A radio astronomer reads a line's window in km/s: Leave out typed so on
    /// the LSRK axis goes to the run in GHz, low first — a frequency falls as
    /// the velocity rises — and the run says GHz.
    func testLeaveOutTypedInKmPerSecondGoesToTheRunInGHzLowFirst() async throws {
        let (state, lsrk) = try await onVelocity()
        let baseline = SpectrumAnalyses.baseline
        let model = state.analyses.inspector
        model.follow(state.analysisWorkspace.shownSpectralUnit)
        model.set(AnalysisParameterField.ranges("-12 – 20"), for: try XCTUnwrap(baseline.parameter("exclude")), in: baseline.id)
        let setup = AnalysisInspector.setup(baseline, state)
        XCTAssertEqual(setup.parametersUnit, "GHz")
        XCTAssertEqual(setup.spectralParametersUnit, "GHz", "the whole spectrum: the run says its windows' unit")
        let sent = try XCTUnwrap(windows(setup.parameters["exclude"]).first)
        XCTAssertEqual(sent[0], try XCTUnwrap(SpectralUnit.convert(20, from: lsrk, to: .gigahertz)), accuracy: 1e-9)
        XCTAssertEqual(sent[1], try XCTUnwrap(SpectralUnit.convert(-12, from: lsrk, to: .gigahertz)), accuracy: 1e-9)
        XCTAssertLessThan(sent[0], sent[1])
    }

    /// The unit shown changes: what was typed follows it, as the band does,
    /// and comes back as it was.
    func testTypedWindowsFollowTheUnitShown() async throws {
        let (_, lsrk) = try await onVelocity()
        let model = AnalysisInspectorModel()
        let exclude = try XCTUnwrap(SpectrumAnalyses.baseline.parameter("exclude"))
        model.follow(.gigahertz)
        model.set(.array([.array([.double(230.533), .double(230.537)])]), for: exclude, in: SpectrumAnalyses.baseline.id)
        let revision = model.suggestionRevision
        model.follow(lsrk)
        let shown = try XCTUnwrap(windows(model.value(of: exclude, in: SpectrumAnalyses.baseline.id)).first)
        XCTAssertEqual(shown[0], try XCTUnwrap(SpectralUnit.convert(230.537, from: .gigahertz, to: lsrk)), accuracy: 1e-9, "low first")
        XCTAssertEqual(shown[1], try XCTUnwrap(SpectralUnit.convert(230.533, from: .gigahertz, to: lsrk)), accuracy: 1e-9)
        XCTAssertGreaterThan(model.suggestionRevision, revision, "the field shows them so")
        model.follow(.gigahertz)
        let back = try XCTUnwrap(windows(model.value(of: exclude, in: SpectrumAnalyses.baseline.id)).first)
        XCTAssertEqual(back[0], 230.533, accuracy: 1e-9)
        XCTAssertEqual(back[1], 230.537, accuracy: 1e-9)
    }

    /// A run kept with its windows in GHz comes back into the form in the
    /// unit shown — before, as kept, GHz read as km/s.
    func testARunLoadedBackShowsItsWindowsInTheUnitShown() async throws {
        let (state, lsrk) = try await onVelocity()
        let baseline = SpectrumAnalyses.baseline
        let source = try XCTUnwrap(state.analysisWorkspace.selected)
        let call = try AnalysisRunner(catalog: .standard, engines: [], newRunID: { "20261114-184828-0fe6" })
            .call(for: AnalysisRequest(analysis: baseline.id, inputs: [.init(identity: source.identity, name: "co.fits")],
                                       parameters: ["exclude": .array([.array([.double(230.533), .double(230.537)])])],
                                       parametersUnit: "GHz"))
        let run = AnalysisRun(call: call, cacheKey: nil, startedAt: Date(), finishedAt: Date(), envelope: FixtureEngine.holding(call))
        XCTAssertEqual(AnalysisRunLoading.load(run, into: state)?.missing, [])
        let exclude = try XCTUnwrap(baseline.parameter("exclude"))
        let shown = try XCTUnwrap(windows(state.analyses.inspector.value(of: exclude, in: baseline.id)).first)
        XCTAssertEqual(shown[0], try XCTUnwrap(SpectralUnit.convert(230.537, from: .gigahertz, to: lsrk)), accuracy: 1e-9)
        XCTAssertEqual(shown[1], try XCTUnwrap(SpectralUnit.convert(230.533, from: .gigahertz, to: lsrk)), accuracy: 1e-9)
        // Run again as loaded: the same windows, in GHz, as the run had them.
        let again = try XCTUnwrap(windows(AnalysisInspector.setup(baseline, state).parameters["exclude"]).first)
        XCTAssertEqual(again[0], 230.533, accuracy: 1e-9)
        XCTAssertEqual(again[1], 230.537, accuracy: 1e-9)
        // As an assistant would make it again: in the unit shown, as a tool takes it.
        let call2 = AnalysisRunLoading.toolCall(run, of: baseline, in: state.analysisWorkspace)
        let toolWindow = try XCTUnwrap(windows(call2.arguments["exclude"]).first)
        XCTAssertEqual(toolWindow[0], shown[0], accuracy: 1e-9)
    }

    /// Leave out is suggested from the spectrum's band marks, in the unit
    /// shown, along the axis — on "This band", only the marks inside it.
    func testLeaveOutIsSuggestedFromTheBandMarksInsideTheBand() async throws {
        let (state, lsrk) = try await onVelocity()
        let viewer = state.analysisWorkspace
        let baseline = SpectrumAnalyses.baseline
        let model = state.analyses.inspector
        let exclude = try XCTUnwrap(baseline.parameter("exclude"))
        let marks = try [(230.533, 230.537, "CO"), (230.548, 230.552, "other")].map { a, b, text in
            try XCTUnwrap(SpectralMarks.band(a...b, unit: .gigahertz, text: text, author: .user, id: text))
        }
        AnalysisInspector.suggest(baseline, viewer, model, marks: marks)
        let both = windows(model.value(of: exclude, in: baseline.id))
        XCTAssertEqual(both.count, 2)
        XCTAssertTrue(model.isSuggested(exclude, in: baseline.id))
        XCTAssertEqual(both[0][0], try XCTUnwrap(SpectralUnit.convert(230.552, from: .gigahertz, to: lsrk)), accuracy: 1e-6, "along the axis")
        XCTAssertEqual(both[1][1], try XCTUnwrap(SpectralUnit.convert(230.533, from: .gigahertz, to: lsrk)), accuracy: 1e-6)

        // On the band around CO only: only its mark.
        let a = try XCTUnwrap(SpectralUnit.convert(230.530, from: .gigahertz, to: lsrk))
        let b = try XCTUnwrap(SpectralUnit.convert(230.540, from: .gigahertz, to: lsrk))
        viewer.display.band = min(a, b)...max(a, b)
        model.setUsesBand(true, in: baseline.id)
        AnalysisInspector.suggest(baseline, viewer, model, marks: marks)
        let inside = windows(model.value(of: exclude, in: baseline.id))
        XCTAssertEqual(inside.count, 1)
        XCTAssertEqual(inside[0][1], try XCTUnwrap(SpectralUnit.convert(230.533, from: .gigahertz, to: lsrk)), accuracy: 1e-6)

        // The person's own windows stay.
        model.set(.array([.array([.double(-1), .double(1)])]), for: exclude, in: baseline.id)
        AnalysisInspector.suggest(baseline, viewer, model, marks: marks)
        XCTAssertEqual(windows(model.value(of: exclude, in: baseline.id)), [[-1, 1]])
    }

    /// No velocity is offered without a rest, or in air; a velocity chosen for
    /// one spectrum does not stay on another it is not of.
    func testAVelocityIsOnlyForTheSpectrumItIsOf() async throws {
        let model = try await model(try co21(), try co21(rest: false))
        let lsrk = try XCTUnwrap(model.velocityChoices.first)
        model.setSpectralUnit(lsrk)
        model.selectedID = model.sources[1].id
        XCTAssertTrue(model.velocityChoices.isEmpty, "no rest, no velocity")
        XCTAssertNil(model.display.spectralUnit, "back to the file's own unit")
        let air = try await self.model(try co21(medium: .air))
        XCTAssertTrue(air.velocityChoices.isEmpty)
    }

    /// The figure says the axis's rest and the line.
    func testAFigureSaysTheVelocitysRestAndTheLine() async throws {
        let model = try await model(try co21())
        let lsrk = try XCTUnwrap(model.velocityChoices.first)
        model.setSpectralUnit(lsrk)
        try await ready(model, in: lsrk)
        let legend = Dictionary(uniqueKeysWithValues: try SpecFigure.make(model: model, region: .whole, marks: [], style: FigureStyle()).legend)
        XCTAssertEqual(legend["Line"], "CO 2 - 1")
        XCTAssertEqual(legend["Velocity"], "radio, LSRK, from 230.538 GHz")
    }

    /// Plan 65: the data written on a velocity axis is a file of its own name
    /// — "km / s" held a slash a path takes for a folder — and opens again on
    /// the same axis.
    func testTheDataWrittenOnAVelocityAxisOpensAgainOnIt() async throws {
        let model = try await model(try co21())
        let lsrk = try XCTUnwrap(model.velocityChoices.first)
        model.setSpectralUnit(lsrk)
        model.show(-10...30)
        let table = try SpecExport.table(.view, model: model, marks: [], format: .ecsv, asFile: false)
        XCTAssertFalse(table.name.contains("/") || table.name.contains(" "), table.name)
        XCTAssertTrue(table.name.hasSuffix("kms"), table.name)
        let read = try XCTUnwrap(SpectrumFile.read(data: Data(table.text.utf8), url: URL(fileURLWithPath: "/tmp/\(table.name).ecsv")).first)
        XCTAssertEqual(read.spectrum.spectralUnit, lsrk)
        XCTAssertEqual(read.spectrum.segments.first?.count, table.points)
        // Seen live: it opened again as an unknown medium, as observed, under its file's name.
        XCTAssertEqual(read.spectrum.medium, .vacuum)
        XCTAssertEqual(read.spectrum.observation.object, "16293-2422")
        XCTAssertEqual(read.spectrum.observation.frameCorrection, .init(frame: "barycentric", velocity: -12673.58),
                       "the frame its wavelengths were already in, which the velocity axis was made from")
    }

    /// Plan 65: a fit read on a velocity axis gives its centre as a velocity,
    /// its FWHM as a velocity width and its line flux as K km/s — what a radio
    /// astronomer reports — beside the values in GHz.
    func testAFitsResultIsSaidInKmPerSecondOnAVelocityAxis() throws {
        let state = AppState()
        let fit = SpectrumAnalyses.fitLineProfile
        let request = AnalysisRequest(analysis: fit.id, inputs: [.init(identity: "co21", name: "co21.fits", choice: nil)],
                                      band: .init(lower: 230.53, upper: 230.54, unit: "GHz"))
        let run = AnalysisRun(call: try state.analyses.runner.call(for: request), cacheKey: nil, startedAt: Date(), finishedAt: Date(),
                              envelope: AnalysisEnvelope(analysis: fit.id, version: fit.version, values: [
                                  "centre_1": .init(value: 230.535, sigma: 0.0001, unit: "GHz"),
                                  "fwhm_1": .init(value: 0.001, sigma: 0.00002, unit: "GHz"),
                                  "amplitude_1": .init(value: 18, sigma: 0.1, unit: "K"),
                                  "flux_1": .init(value: 0.019, sigma: 0.0002, unit: "K GHz"),
                              ]))
        let lsrk = SpectralUnit.velocity(.init(rest: c / 230.538e9, convention: .radio, offset: 10_380.70, frame: "LSRK"))
        let rows = AnalysisResultView.velocityRows(run, fit, velocity: lsrk, fluxUnit: "K")
        let byLabel = Dictionary(uniqueKeysWithValues: rows.map { ($0.label, $0) })
        XCTAssertEqual(byLabel["Centre"]?.unit, "km/s")
        XCTAssertTrue(byLabel["Centre"]?.said.hasPrefix("14.28") == true, "3.90 + 10.38: \(rows)")
        XCTAssertTrue(byLabel["FWHM"]?.said.hasPrefix("1.300") == true, "c·Δν/ν₀: \(rows)")
        XCTAssertEqual(byLabel["Line flux"]?.unit, "K km/s")
        XCTAssertTrue(byLabel["Line flux"]?.said.hasPrefix("24.7") == true, "0.019 K GHz × 1300.4: \(rows)")
        XCTAssertNil(byLabel["Peak above the continuum"], "a flux is no place on the axis")
    }

    /// Plan 66 P1: moments on JCMT 16293-2422's CO 2–1 (CADC), as the recipe
    /// gave them — and specutils too, to 1e-13 — read on the LSRK axis: the
    /// integrated intensity in K km/s, the centroid and dispersion in km/s.
    func testMomentsAreSaidInKmPerSecondOnAVelocityAxis() throws {
        let state = AppState()
        let moments = SpectrumAnalyses.lineMoments
        let request = AnalysisRequest(analysis: moments.id, inputs: [.init(identity: "co21", name: "co21.fits", choice: nil)],
                                      band: .init(lower: 230.530612, upper: 230.555181, unit: "GHz"))
        let run = AnalysisRun(call: try state.analyses.runner.call(for: request), cacheKey: nil, startedAt: Date(), finishedAt: Date(),
                              envelope: AnalysisEnvelope(analysis: moments.id, version: moments.version, values: [
                                  "m0": .init(value: 0.100702406, sigma: 5.875e-05, unit: "K GHz"),
                                  "m1": .init(value: 230.541987459, sigma: 4.18e-06, unit: "GHz"),
                                  "m2": .init(value: 3.049966008e-03, sigma: 6.02e-06, unit: "GHz"),
                                  "fwhm": .init(value: 7.18205e-03, sigma: 1.42e-05, unit: "GHz"),
                                  "peak": .init(value: 20.304, sigma: 0.07, unit: "K"),
                                  "peakAt": .init(value: 230.5407, sigma: nil, unit: "GHz"),
                                  "channels": .init(value: 806, sigma: nil, unit: nil),
                                  "channelsUsed": .init(value: 806, sigma: nil, unit: nil),
                              ]))
        let lsrk = SpectralUnit.velocity(.init(rest: c / 230.538e9, convention: .radio, offset: 10_380.882495846167, frame: "LSRK"))
        let rows = Dictionary(uniqueKeysWithValues: AnalysisResultView.velocityRows(run, moments, velocity: lsrk, fluxUnit: "K")
            .map { ($0.label, $0) })
        XCTAssertEqual(rows["Integrated intensity"]?.unit, "K km/s")
        XCTAssertTrue(rows["Integrated intensity"]?.said.hasPrefix("130.95") == true, "0.1007024 K GHz × c/ν₀: \(rows)")
        XCTAssertEqual(rows["Centroid"]?.unit, "km/s")
        XCTAssertTrue(rows["Centroid"]?.said.hasPrefix("5.1956") == true, "c(1 − ν/ν₀) + 10.381: \(rows)")
        XCTAssertTrue(rows["Dispersion"]?.said.hasPrefix("3.96") == true, "a width: c·Δν/ν₀ = 3.966: \(rows)")
        XCTAssertTrue(rows["Peak at"]?.said.hasPrefix("6.8697") == true, "a place on the axis, c(1 − ν/ν₀) + 10.381: \(rows)")
        XCTAssertNil(rows["Peak"], "a flux is no place on the axis")
        XCTAssertNil(rows["Channels"])
    }

    /// Plan 65: an air spectrum whose file names no rest — ESPaDOnS's — gets a
    /// velocity axis from a line the person marks, by the mark's button or an
    /// assistant's `velocityFrom`; it goes with the spectrum it is of.
    func testAMarkedLineGivesTheAxisItsVelocities() async throws {
        let nm = Array(stride(from: 655.5, through: 657.0, by: 0.01))
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: nm, flux: nm.map { 1 - 0.7 * exp(-pow(($0 - 656.28) / 0.05, 2)) }))
        var o = Spectrum1D.Observation()
        o.object = "Betelgeuse"
        o.frameCorrection = .init(frame: "heliocentric", velocity: -24_324)
        let air = try XCTUnwrap(Spectrum1D(spectralUnit: .nanometres, fluxUnit: .relative, medium: .air, segments: [segment],
                                           observation: o, provenance: .init(reader: "test", hdu: nil, detail: "")))
        let state = AppState()
        let model = state.specViewer
        model.add(air, id: "b", name: "b", from: URL(fileURLWithPath: "/tmp/b.fits"))
        model.add(try co21(), id: "c", name: "c", from: URL(fileURLWithPath: "/tmp/c.fits"))
        model.selectedID = model.sources[0].id
        try await model.waitForPlot()
        XCTAssertTrue(model.velocityChoices.isEmpty, "no rest in the file, and air")

        let mark = try XCTUnwrap(state.specMarks.markLine(at: 656.28, text: "Hα"))
        XCTAssertTrue(model.useVelocity(from: mark))
        let unit = try XCTUnwrap(model.display.spectralUnit)
        XCTAssertEqual(SpecAxisNames.menuLabel(unit), "km/s — optical, heliocentric, from Hα")
        XCTAssertEqual(try XCTUnwrap(SpectralUnit.convert(656.28, from: .nanometres, to: unit)), 0, accuracy: 1e-9)
        XCTAssertTrue(model.velocityChoices.contains(unit))

        model.selectedID = model.sources[1].id
        XCTAssertNil(model.display.velocityLine, "the line is of the other spectrum")
        model.selectedID = model.sources[0].id
        XCTAssertNil(model.display.spectralUnit)

        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == "set_spec_view" })
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
        let set = await tool.invoke(arguments: Data(#"{"velocityFrom":"hα"}"#.utf8), context: context)
        guard case .data = set else { return XCTFail("\(set)") }
        XCTAssertEqual(model.display.spectralUnit?.velocity?.line, "Hα", "an assistant names the line as the person reads it")
        let none = await tool.invoke(arguments: Data(#"{"velocityFrom":"Hβ"}"#.utf8), context: context)
        XCTAssertTrue(refusal(none).contains("No line mark “Hβ”"), refusal(none))

        // Seen live (2026-11-13): with a range in the same call, the range was taken in nm,
        // before the axis became a velocity, and ±150 km/s showed as −130 803…6 239 km/s.
        model.setSpectralUnit(nil)
        let ranged = await tool.invoke(arguments: Data(#"{"velocityFrom":"Hα","range":[-150,150]}"#.utf8), context: context)
        guard case .data = ranged else { return XCTFail("\(ranged)") }
        XCTAssertEqual(model.display.spectralUnit?.velocity?.line, "Hα")
        let shown = try XCTUnwrap(model.display.xRange)
        XCTAssertEqual(shown.lowerBound, -150, accuracy: 1e-6, "the range is on the axis the call asked for")
        XCTAssertEqual(shown.upperBound, 150, accuracy: 1e-6)
        let both = await tool.invoke(arguments: Data(#"{"velocityFrom":"Hα","spectralUnit":"nm"}"#.utf8), context: context)
        XCTAssertTrue(refusal(both).contains("velocityFrom"), refusal(both))
    }

    /// An assistant chooses the axis by its words, and reads which it is.
    func testAnAssistantChoosesTheVelocityAxisByItsWords() async throws {
        let state = AppState()
        state.specViewer.add(try co21(), id: "s", name: "s", from: URL(fileURLWithPath: "/tmp/co21.fits"))
        state.specViewer.selectedID = state.specViewer.sources.first?.id
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == "set_spec_view" })
        let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
        let result = await tool.invoke(arguments: Data(#"{"spectralUnit":"km/s radio barycentric"}"#.utf8), context: context)
        guard case .data(let data) = result else { return XCTFail("\(result)") }
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertEqual(state.specViewer.display.spectralUnit?.velocity?.frame, "barycentric", text)
        XCTAssertTrue(text.contains("\"velocityAxis\""), "the view says which velocity: \(text)")
        let refused = await tool.invoke(arguments: Data(#"{"spectralUnit":"km/s radio LSRD"}"#.utf8), context: context)
        XCTAssertTrue(refusal(refused).contains("LSRD"), refusal(refused))
    }
}

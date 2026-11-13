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
        for _ in 0..<200 where model.plot == nil { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNotNil(model.plot, "the plot is prepared")
        return model
    }

    private func ready(_ model: SpecViewerModel, in unit: SpectralUnit) async throws {
        for _ in 0..<200 where model.plot?.spectrum.spectralUnit != unit { try await Task.sleep(for: .milliseconds(10)) }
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
    /// is sent in GHz, the suggested centres and the form's fields with it.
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

        let converted = CanfarEngine.spectralParameters(["centres": .array([.double(peakVelocity(lsrk))])], of: SpectrumAnalyses.fitLineProfile,
                                                        from: lsrk, to: .gigahertz)
        guard case .array(let centres)? = converted["centres"], case .double(let centre)? = centres.first else { return XCTFail("\(converted)") }
        XCTAssertEqual(centre, 230.535, accuracy: 1e-9, "a centre given in km/s, as the axis shows, goes in GHz")
    }

    private func peakVelocity(_ unit: SpectralUnit) -> Double { SpectralUnit.convert(230.535, from: .gigahertz, to: unit) ?? .nan }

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
        if case .data = refused { XCTFail("a frame not offered is refused") }
    }
}

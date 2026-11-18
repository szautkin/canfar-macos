// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import XCTest
import VerbinalKit
@testable import Verbinal

/// Smoothing for the eye (plan 66 P3): the plot is drawn smoothed, with the
/// smoothed σ; the spectrum, runs, the data exported and `get_spectrum`
/// stay as read; a figure says it is smoothed; the plot on show stays while
/// another smoothing is made.
@MainActor
final class SpecSmoothingTests: XCTestCase {
    private var folder: URL!
    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("spec-smooth-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    /// 5000–6000 Å in Jy, σ 0.05, a spike of 50 at 5500; elsewhere 1 + 0.001 (i mod 7).
    private func file() throws -> URL {
        var text = "wavelength [Angstrom],flux (Jy),err\n"
        for i in 0...1000 { text += "\(5000 + i),\(i == 500 ? 50.0 : 1.0 + 0.001 * Double(i % 7)),0.05\n" }
        let url = folder.appendingPathComponent("spike.csv")
        try Data(text.utf8).write(to: url)
        return url
    }

    private func smoothed(_ model: SpecViewerModel, _ smoothing: SpectrumSmoothing) async throws -> SpecPlotData {
        for _ in 0..<300 {
            if let plot = model.plot, plot.smoothing == smoothing { return plot }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("never drawn \(smoothing.id)")
        throw NotDrawn()
    }

    private struct NotDrawn: Error {}

    private func opened() async throws -> SpecViewerModel {
        let model = SpecViewerModel(recentFiles: RecentFiles(key: "test.smooth.\(UUID().uuidString)"), identity: { $0.path })
        _ = await model.open(try file())
        _ = try await smoothed(model, .none)
        return model
    }

    /// Hanning, by hand: ¼ 1.002 + ½ 50 + ¼ 1.004 at the spike, σ 0.05 √(3/8);
    /// the spectrum underneath as read.
    func testThePlotIsDrawnSmoothedAndTheSpectrumStaysAsRead() async throws {
        let model = try await opened()
        model.setSmoothing(.hanning)
        let plot = try await smoothed(model, .hanning)
        XCTAssertEqual(plot.segments[0].flux.y[500], 0.25 * 1.002 + 0.5 * 50 + 0.25 * 1.004, accuracy: 1e-9, "drawn smoothed")
        XCTAssertEqual(plot.spectrum.segments[0].flux[500], 50, "the spectrum as read")
        let read = try XCTUnwrap(plot.nearest(to: 5500))
        XCTAssertEqual(read.flux, 25.5015, accuracy: 1e-9, "the cursor reads what is drawn")
        XCTAssertEqual(read.sigma ?? 0, 0.05 * (3.0 / 8).squareRoot(), accuracy: 1e-12, "and its σ")
        XCTAssertEqual(model.selected?.spectrum?.segments[0].flux[500], 50)

        model.setSmoothing(.none)
        let back = try await smoothed(model, .none)
        XCTAssertEqual(back.segments[0].flux.y[500], 50, "None: as read")
    }

    /// Another smoothing is made off the main actor; the plot on show stays
    /// till it is drawn, never blanked to "Preparing the plot…".
    func testThePlotOnShowStaysWhileAnotherSmoothingIsMade() async throws {
        let model = try await opened()
        let before = try XCTUnwrap(model.plot)
        model.setSmoothing(.gaussian(fwhm: 10))
        XCTAssertEqual(model.plot?.token, before.token, "still on show")
        _ = try await smoothed(model, .gaussian(fwhm: 10))
        model.setSpectralUnit(.nanometres)
        XCTAssertNil(model.plot, "another unit is another plot: made afresh")
        let inNanometres = try await smoothed(model, .gaussian(fwhm: 10))
        XCTAssertEqual(inNanometres.spectrum.spectralUnit, .nanometres, "smoothed in any unit")
    }

    /// A run, and the data exported, take the spectrum as read; the export
    /// sheet says so, and a figure says it is smoothed.
    func testRunsAndExportsTakeTheSpectrumAsReadAndAFigureSaysItIsSmoothed() async throws {
        let state = AppState()
        let model = state.analysisWorkspace
        let url = try file()
        _ = await model.open(url)
        _ = try await smoothed(model, .none)
        let plain = try SpecFigure.make(model: model, region: .whole, marks: [], style: FigureStyle())
        XCTAssertFalse(plain.legend.contains { $0.0 == "Smoothing" })

        model.setSmoothing(.boxcar(5))
        _ = try await smoothed(model, .boxcar(5))
        let source = try XCTUnwrap(model.selected)
        let input = AnalysisInput(identity: source.identity, name: source.title, checksum: "sha256:x")
        XCTAssertEqual(state.analysisSpectrum(input)?.segments[0].flux[500], 50, "a run takes it as read")
        let table = try SpecExport.table(.whole, model: model, marks: [], format: .csv, asFile: true)
        let back = try XCTUnwrap(SpectrumFile.read(data: Data(table.text.utf8), url: URL(fileURLWithPath: "/tmp/x.csv")).first?.spectrum)
        XCTAssertEqual(back.segments[0].flux.max(), 50, "the data exported as read")
        let figure = try SpecFigure.make(model: model, region: .whole, marks: [], style: FigureStyle())
        XCTAssertTrue(figure.legend.contains { $0 == ("Smoothing", "Boxcar-smoothed, 5 channels") }, "\(figure.legend)")
    }

    /// An assistant smooths as the person does, reads it back, and gets the
    /// values as read; a smoothing not offered is refused, naming those that are.
    func testAnAssistantSmoothsAndReadsTheValuesAsRead() async throws {
        let state = AppState()
        _ = await state.specViewer.open(try file())
        _ = try await smoothed(state.specViewer, .none)
        let shown = try await call(state, "set_spec_view", #"{"smooth":"boxcar5"}"#)
        XCTAssertTrue(shown.ok, shown.text)
        let display = try XCTUnwrap(shown.body["display"] as? [String: Any])
        XCTAssertEqual(display["smoothing"] as? String, "boxcar5")
        XCTAssertEqual(display["smoothed"] as? String, "Boxcar-smoothed, 5 channels")
        XCTAssertEqual(state.specViewer.display.smoothing, .boxcar(5))

        _ = try await smoothed(state.specViewer, .boxcar(5))
        let values = try await call(state, "get_spectrum", #"{"maxPoints":5000}"#)
        XCTAssertTrue(values.ok, values.text)
        let fluxes = ((values.body["segments"] as? [[[String: Any]]]) ?? []).joined().compactMap { $0["flux"] as? Double }
        XCTAssertEqual(fluxes.max(), 50, "as read, never smoothed")

        let refused = try await call(state, "set_spec_view", #"{"smooth":"boxcar4"}"#)
        XCTAssertFalse(refused.ok)
        XCTAssertTrue(refused.text.contains("boxcar5"), refused.text)
    }

    /// set_spec_view answers once what it changed is drawn: a picture taken
    /// straight after shows it (live, 2026-11-14: Gaussian 5 was answered
    /// while Hanning's plot was on show; a unit change, while "Preparing the plot…").
    func testAnAssistantsChangeIsDrawnWhenItIsAnswered() async throws {
        let state = AppState()
        _ = await state.specViewer.open(try file())
        _ = try await smoothed(state.specViewer, .none)
        let smooth = try await call(state, "set_spec_view", #"{"smooth":"gaussian10"}"#)
        XCTAssertTrue(smooth.ok, smooth.text)
        XCTAssertEqual(state.specViewer.plot?.smoothing, .gaussian(fwhm: 10), "drawn when answered")
        let unit = try await call(state, "set_spec_view", #"{"spectralUnit":"nm"}"#)
        XCTAssertTrue(unit.ok, unit.text)
        XCTAssertEqual(state.specViewer.plot?.spectrum.spectralUnit, .nanometres, "a unit too")
        XCTAssertEqual(state.specViewer.plot?.smoothing, .gaussian(fwhm: 10))
    }

    private func call(_ state: AppState, _ name: String, _ json: String) async throws -> (ok: Bool, body: [String: Any], text: String) {
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == name }, name)
        let result = await tool.invoke(arguments: Data(json.utf8), context: context)
        if case .data(let data) = result {
            return (true, (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:], String(decoding: data, as: UTF8.self))
        }
        return (false, [:], "\(result)")
    }
}

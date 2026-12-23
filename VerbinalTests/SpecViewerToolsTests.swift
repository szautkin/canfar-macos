// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Spec Viewer's tools, called as an assistant calls them (plan 55 tier
/// 1.6): what they answer, what they change, and why they refuse.
@MainActor
final class SpecViewerToolsTests: XCTestCase {
    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                        budget: ProposalBudget(limit: 9))
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("spec-tools-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func call(_ state: AppState, _ name: String, _ json: String) async throws -> (ok: Bool, body: [String: Any], text: String) {
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == name }, name)
        let result = await tool.invoke(arguments: Data(json.utf8), context: context)
        if case .data(let data) = result {
            return (true, (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:], String(decoding: data, as: UTF8.self))
        }
        return (false, [:], "\(result)")
    }

    /// A Jy spectrum, 5000–6000 Å, with σ, opened in `state`'s Spec Viewer.
    private func opened() async throws -> AppState {
        var text = "wavelength [Angstrom],flux (Jy),err\n"
        for i in 0...1000 { text += "\(5000 + i),\(1 + 0.01 * Double(i % 5)),0.1\n" }
        let url = folder.appendingPathComponent("star.csv")
        try Data(text.utf8).write(to: url)
        let state = AppState()
        _ = await state.specViewer.open(url)
        return state
    }

    /// Plan 59 3.6 (Q8): live, a valid `panel` with a bad `fluxUnit` failed,
    /// and the panel had changed. Every argument is checked, then all apply —
    /// on Remote Analysis's twin, whose panes they are since plan 69 (D3).
    /// Spec Viewer's own refuses a pane as an argument it does not take, as
    /// the router refuses any, saying where to look — changed by plan 69
    /// phase 7: it named the twin while the one implementation knew the panes.
    func testSetViewAppliesAllOrNothing() async throws {
        let state = try await opened()
        let onViewer = await RoutedCall.call(state, "set_spec_view", #"{"panel":"analyses"}"#)
        XCTAssertFalse(onViewer.ok)
        XCTAssertTrue(onViewer.text.contains(#"unknown argument(s) ["panel"] (list_apps says which tool takes what)"#), onViewer.text)
        _ = await state.analysisWorkspace.open(folder.appendingPathComponent("star.csv"))
        let viewer = state.analysisWorkspace
        XCTAssertEqual(state.remoteAnalysis.detailPane, .spectrum)
        let refused = try await call(state, "set_analysis_view", #"{"panel":"analyses","fluxUnit":"furlongs","range":[5100,5200],"tool":"band"}"#)
        XCTAssertFalse(refused.ok)
        XCTAssertTrue(refused.text.contains("furlongs"), refused.text)
        XCTAssertEqual(state.remoteAnalysis.detailPane, .spectrum, "nothing changed")
        XCTAssertNil(viewer.display.xRange)
        XCTAssertEqual(viewer.plotTool, .move)
        let applied = try await call(state, "set_analysis_view", #"{"panel":"analyses","fluxUnit":"mJy","range":[5100,5200],"tool":"band"}"#)
        XCTAssertTrue(applied.ok, applied.text)
        XCTAssertEqual(state.remoteAnalysis.detailPane, .analyses)
        XCTAssertEqual(viewer.plotTool, .band)
        XCTAssertNotNil(viewer.display.xRange)
    }

    func testARefusedMarkDoesNotChangeTheSpectrumSelected() async throws {
        let state = try await opened()
        let other = folder.appendingPathComponent("other.csv")
        try Data("wavelength [Angstrom],flux (Jy)\n5000,1\n5001,2\n5002,1\n".utf8).write(to: other)
        _ = await state.specViewer.open(other)
        let selected = state.specViewer.selectedID
        let refused = try await call(state, "annotate_spectrum", #"{"x":5100,"colour":"red","source":"star.csv"}"#)
        XCTAssertFalse(refused.ok)
        XCTAssertEqual(state.specViewer.selectedID, selected)
    }

    func testLineListsAreCheckedWithNothingOpenAndEmptyFactsRefused() async throws {
        let state = AppState()
        let refused = try await call(state, "set_spec_view", #"{"redshift":999}"#)
        XCTAssertFalse(refused.ok)
        XCTAssertTrue(refused.text.contains("redshift is from"), refused.text)
        let set = try await call(state, "set_spec_view", #"{"redshift":0.5}"#)
        XCTAssertTrue(set.ok, set.text)
        XCTAssertEqual(state.specViewer.display.redshift, 0.5)
        let withSpectrum = try await opened()
        let facts = try await call(withSpectrum, "set_spectrum_facts", "{}")
        XCTAssertFalse(facts.ok)
        XCTAssertTrue(facts.text.contains("Give at least one"), facts.text)
    }

    /// The viewer's mark filter narrows what a figure draws, not what can be named.
    func testAnExportAroundAMarkTheFilterHidesIsMade() async throws {
        let state = try await opened()
        let model = state.specViewer
        let line = try XCTUnwrap(SpectralMarks.line(at: 5500, unit: .angstroms, text: "x", author: .user, id: "m1"))
        let request = SpecExportRequest(what: .data, region: "mark", mark: "m1", format: "csv")
        let url = try exportSpectrumHeadless(model: model, request: request, marks: [], all: [line])
        try? FileManager.default.removeItem(at: url)
    }

    func testAWideBandsWindowStopsAboveZero() throws {
        let band = try XCTUnwrap(SpectralMarks.band(4000...8000, unit: .angstroms, text: "", author: .user, id: "m1"))
        let around = try XCTUnwrap(SpecExport.around(band, in: .angstroms))
        XCTAssertEqual(around.lowerBound, 600, accuracy: 1e-6)
        XCTAssertEqual(around.upperBound, 12_000, accuracy: 1e-6)
    }

    func testASpectrumSentAgainIsShownAsSentAndAUsedMarkListKeepsTheBand() async throws {
        let model = SpecViewerModel(identity: { $0.path })
        func spectrum(_ flux: Double) throws -> Spectrum1D {
            let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: [5000, 5001, 5002], flux: [flux, flux, flux], uncertainty: nil))
            return try XCTUnwrap(Spectrum1D(spectralUnit: .angstroms, fluxUnit: try XCTUnwrap(FluxUnit.parse("Jy")), segments: [segment],
                                            observation: .init(), provenance: .init(reader: "test", hdu: nil, detail: "")))
        }
        let cube = folder.appendingPathComponent("cube.fits")
        model.add(try spectrum(1), id: "region-m1", name: "one", from: cube)
        model.add(try spectrum(2), id: "region-m1", name: "two", from: cube)
        XCTAssertEqual(model.sources.count, 1)
        XCTAssertEqual(model.selected?.spectrum?.segments.first?.flux.first, 2)
        XCTAssertEqual(model.selected?.choice?.name, "two")

        let marks = MarkStore(persistence: nil)
        let target = try XCTUnwrap(model.markTarget)
        for i in 0..<MarkStore.maxPerTarget {
            try marks.add(try XCTUnwrap(SpectralMarks.line(at: 5000, unit: .angstroms, text: "", author: .user, id: "f\(i)")), to: target)
        }
        model.display.band = 5000...5001
        XCTAssertNil(SpecMarkActions(marks: marks, viewer: model).markBand())
        XCTAssertEqual(model.display.band, 5000...5001)
    }

    func testOneFileAskedForTwiceAtOnceIsOpenOnce() async throws {
        let url = folder.appendingPathComponent("twice.csv")
        try Data("wavelength [Angstrom],flux (Jy)\n5000,1\n5001,2\n5002,1\n".utf8).write(to: url)
        let model = SpecViewerModel(identity: { $0.path })
        let first = Task { _ = await model.openItem(url) }
        let second = Task { _ = await model.openItem(url) }
        await first.value
        await second.value
        XCTAssertEqual(model.sources.count, 1)
    }

    func testMagnitudesTheTableWasReadByCannotBeTakenBack() async throws {
        let url = folder.appendingPathComponent("sed.csv")
        try Data("band,wavelength [um],mag\nJ,1.235,10.0\nH,1.662,9.5\n".utf8).write(to: url)
        let state = AppState()
        _ = await state.specViewer.openItem(url, said: SourceFacts(magnitudes: .ab))
        let refused = try await call(state, "set_spectrum_facts", #"{"magnitudes":"file"}"#)
        XCTAssertFalse(refused.ok)
        XCTAssertEqual(state.specViewer.photometry.first?.facts.magnitudes, .ab)
    }

    func testEveryToolIsThereAndInItsArea() {
        let names = Set(AppState().makeAgentTools().map(\.definition.name))
        for name in ["open_spectrum", "get_spec_view", "set_spec_view", "get_spectrum", "close_spectrum"] {
            XCTAssertTrue(names.contains(name), name)
            XCTAssertEqual(AIGuideCatalog.categoryID(forTool: name), "spectra", name)
        }
        // Remote Analysis's twins, in its own area (plan 69 D3).
        for name in ["get_analysis_view", "set_analysis_view", "get_analysis_image", "set_analysis_source_facts",
                     "get_analysis_spectrum", "annotate_analysis_spectrum", "list_analysis_spectrum_annotations", "export_analysis_spectrum"] {
            XCTAssertTrue(names.contains(name), name)
            XCTAssertEqual(AIGuideCatalog.categoryID(forTool: name), "analysis", name)
        }
    }

    func testOpeningSaysWhyItCannot() async throws {
        let state = AppState()
        let neither = try await call(state, "open_spectrum", "{}")
        XCTAssertFalse(neither.ok)
        XCTAssertTrue(neither.text.contains("Give `path`, `downloaded_observation_id` or `fromViewer`"), neither.text)
        let noProbe = try await call(state, "open_spectrum", #"{"fromViewer":"cube"}"#)
        XCTAssertFalse(noProbe.ok)
        XCTAssertTrue(noProbe.text.contains("Open a cube first"), "no cube open: that, before any probe: \(noProbe.text)")
        let url = folder.appendingPathComponent("outside.csv")
        try Data("wave,flux\n1,2\n2,3\n".utf8).write(to: url)
        let outside = try await call(state, "open_spectrum", #"{"path":"\#(url.path)"}"#)
        XCTAssertFalse(outside.ok)
        XCTAssertTrue(outside.text.contains("outside the app sandbox"), outside.text)

        // Handout 72's report: Verbinal's own copy of a storage file, as a view's `file` gives it,
        // names the tool that opens that file — first, before the long path a log cuts off.
        let copy = folder.appendingPathComponent("copy.csv")
        try Data("wave,flux\n1,2\n2,3\n".utf8).write(to: copy)
        FileOrigins.shared.noteFromStorage(copy, path: "Verbinal-Analysis/P/products/copy.csv")
        let stored = try await call(state, "open_spectrum", #"{"path":"\#(copy.path)"}"#)
        XCTAssertFalse(stored.ok)
        XCTAssertTrue(stored.text.contains(#"open_vospace_file with path “Verbinal-Analysis/P/products/copy.csv” and viewer "spec""#),
                      stored.text)
        XCTAssertTrue(state.specViewer.sources.isEmpty, "nothing was opened")
    }

    func testTheViewSaysWhatWasRead() async throws {
        let state = try await opened()
        let view = try await call(state, "get_spec_view", "{}")
        XCTAssertTrue(view.ok, view.text)
        let sources = try XCTUnwrap(view.body["sources"] as? [[String: Any]])
        XCTAssertEqual(sources.count, 1)
        XCTAssertEqual(sources[0]["spectralUnit"] as? String, "Å")
        XCTAssertEqual(sources[0]["fluxUnit"] as? String, "Jy")
        XCTAssertEqual(sources[0]["points"] as? Int, 1001)
        XCTAssertEqual(sources[0]["hasUncertainty"] as? Bool, true)
        XCTAssertEqual(view.body["state"] as? String, "open")
    }

    func testSteeringTheViewAnswersTheViewItLeft() async throws {
        let state = try await opened()
        let set = try await call(state, "set_spec_view",
                                 #"{"spectralUnit":"nm","range":[520,540],"band":[525,526],"showUncertainty":false}"#)
        XCTAssertTrue(set.ok, set.text)
        let display = try XCTUnwrap(set.body["display"] as? [String: Any])
        XCTAssertEqual(display["spectralUnit"] as? String, "nm")
        XCTAssertEqual(display["range"] as? [Double], [520, 540])
        XCTAssertEqual(display["band"] as? [Double], [525, 526])
        XCTAssertEqual(display["showUncertainty"] as? Bool, false)
        XCTAssertEqual(state.specViewer.display.spectralUnit, .nanometres)

        let wrong = try await call(state, "set_spec_view", #"{"fluxUnit":"parsecs"}"#)
        XCTAssertFalse(wrong.ok)
        XCTAssertTrue(wrong.text.contains("Jy"), "names the units it converts to: \(wrong.text)")
        let noSource = try await call(state, "set_spec_view", #"{"source":"nothing.fits"}"#)
        XCTAssertFalse(noSource.ok)
    }

    func testTheSpectrumComesBinnedAndClosingCloses() async throws {
        let state = try await opened()
        let spectrum = try await call(state, "get_spectrum", #"{"maxPoints":100,"units":"file"}"#)
        XCTAssertTrue(spectrum.ok, spectrum.text)
        let segments = try XCTUnwrap(spectrum.body["segments"] as? [[[String: Any]]])
        XCTAssertLessThanOrEqual(segments[0].count, 101)
        XCTAssertEqual(spectrum.body["binned"] as? Bool, true)
        XCTAssertEqual(spectrum.body["points"] as? Int, 1001)

        let closed = try await call(state, "close_spectrum", "{}")
        XCTAssertTrue(closed.ok, closed.text)
        XCTAssertEqual((closed.body["sources"] as? [Any])?.count, 0)
        XCTAssertTrue(state.specViewer.sources.isEmpty)
    }
}

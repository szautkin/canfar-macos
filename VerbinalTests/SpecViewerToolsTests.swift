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

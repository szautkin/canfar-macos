// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Remote Analysis's twins of Spec Viewer's tools (plan 69 phase 7): each
/// works on Remote Analysis's own workspace — never Spec Viewer's — through
/// the one implementation, and its panes are its own, said beside the view.
@MainActor
final class AnalysisViewTwinsTests: XCTestCase {
    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                        budget: ProposalBudget(limit: 9))
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("analysis-twins-\(UUID().uuidString)")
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

    /// A Jy spectrum, 5000–6000 Å, open in Remote Analysis's workspace only.
    private func opened() async throws -> (state: AppState, url: URL) {
        var text = "wavelength [Angstrom],flux (Jy),err\n"
        for i in 0...1000 { text += "\(5000 + i),\(1 + 0.01 * Double(i % 5)),0.1\n" }
        let url = folder.appendingPathComponent("star.csv")
        try Data(text.utf8).write(to: url)
        let state = AppState()
        _ = await state.analysisWorkspace.open(url)
        XCTAssertEqual(state.analysisWorkspace.sources.count, 1)
        XCTAssertTrue(state.specViewer.sources.isEmpty)
        return (state, url)
    }

    func testTheValuesAndTheMarksAreRemoteAnalysissOwn() async throws {
        let (state, url) = try await opened()
        let source = try XCTUnwrap(state.analysisWorkspace.sources.first)
        let values = try await call(state, "get_analysis_spectrum", #"{"maxPoints":10}"#)
        XCTAssertTrue(values.ok, values.text)
        XCTAssertEqual(values.body["source"] as? String, source.id.uuidString)
        let onViewer = try await call(state, "get_spectrum", "{}")
        XCTAssertFalse(onViewer.ok, "Spec Viewer has nothing open")
        XCTAssertTrue(onViewer.text.contains("Spec Viewer"), onViewer.text)

        let marked = try await call(state, "annotate_analysis_spectrum", #"{"x":5500,"text":"Hα"}"#)
        XCTAssertTrue(marked.ok, marked.text)
        let id = try XCTUnwrap((marked.body["mark"] as? [String: Any])?["id"] as? String)
        let listed = try await call(state, "list_analysis_spectrum_annotations", "{}")
        XCTAssertEqual((listed.body["marks"] as? [[String: Any]])?.map { $0["text"] as? String }, ["Hα"], listed.text)
        let viewerMarks = try await call(state, "list_spectrum_annotations", "{}")
        XCTAssertFalse(viewerMarks.ok, viewerMarks.text)

        // The shared mark tools find it on the screen that shows its file.
        let picked = try await call(state, "select_annotation", #"{"viewer":"spec","id":"\#(id)"}"#)
        XCTAssertTrue(picked.ok, picked.text)
        XCTAssertEqual(state.currentMode, .remoteAnalysis, "brought to the screen that shows it")
        let removed = try await call(state, "remove_annotation", #"{"viewer":"spec","target":"\#(url.path)","id":"\#(id)"}"#)
        XCTAssertTrue(removed.ok, removed.text)
        XCTAssertTrue(state.marks.marks(on: MarkStore.Target(file: url, hdu: nil)).isEmpty)
    }

    /// Handout 72's report: a storage file's copy here has a path of its own each time it is read,
    /// and its marks are kept by its identity — so the mark tools take the identity a view gives
    /// (`vos:`) of a file open, and say when none is.
    func testAMarkIsFoundByTheIdentityItsViewGives() async throws {
        let url = folder.appendingPathComponent("copy.csv")
        try Data("wavelength [Angstrom],flux (Jy)\n5000,1\n5500,2\n6000,1\n".utf8).write(to: url)
        let identity = FileOrigins.storageIdentity("Verbinal-QA/a/copy.csv")
        FileOrigins.shared.noteFromStorage(url, path: "Verbinal-QA/a/copy.csv")
        let state = AppState()
        _ = await state.analysisWorkspace.open(url)
        XCTAssertEqual(state.analysisWorkspace.sources.first?.identity, identity)

        let marked = try await call(state, "annotate_analysis_spectrum", #"{"x":5500,"text":"by identity"}"#)
        let id = try XCTUnwrap((marked.body["mark"] as? [String: Any])?["id"] as? String, marked.text)
        let removed = await RoutedCall.call(state, "remove_annotation", #"{"viewer":"spec","target":"\#(identity)","id":"\#(id)"}"#)
        XCTAssertTrue(removed.ok, removed.text)
        XCTAssertTrue(state.marks.marks(on: MarkStore.Target(file: url, hdu: nil)).isEmpty, "removed by its identity")

        let closed = await RoutedCall.call(state, "remove_annotation", #"{"viewer":"spec","target":"vos:Verbinal-QA/b/other.csv","id":"m1"}"#)
        XCTAssertFalse(closed.ok)
        XCTAssertTrue(closed.text.contains("No file “vos:Verbinal-QA/b/other.csv” is open in Spec Viewer or Remote Analysis"), closed.text)
    }

    /// Its panes are its own, said beside the one view; an argument a set
    /// tool's schema does not have is refused, with nothing changed.
    func testTheViewSaysItsPanesBesideTheOneViewAndRefusesWhatItDoesNotTake() async throws {
        let (state, _) = try await opened()
        let view = try await call(state, "get_analysis_view", "{}")
        XCTAssertTrue(view.ok, view.text)
        XCTAssertEqual(view.body["panel"] as? String, "spectrum")
        XCTAssertEqual(view.body["analysesPart"] as? String, "analysis")
        XCTAssertEqual((view.body["sources"] as? [[String: Any]])?.count, 1, "the one view, beside them")
        XCTAssertNotNil(view.body["display"])
        let spec = try await call(state, "get_spec_view", "{}")
        XCTAssertNil(spec.body["panel"])
        XCTAssertNil(spec.body["analysesPart"])

        let typo = await RoutedCall.call(state, "set_analysis_view", #"{"spectralunit":"nm","panel":"analyses"}"#)
        XCTAssertFalse(typo.ok)
        XCTAssertTrue(typo.text.contains(#"unknown argument(s) ["spectralunit"]"#), typo.text)
        XCTAssertEqual(state.remoteAnalysis.detailPane, .spectrum, "nothing changed")

        let steered = try await call(state, "set_analysis_view", #"{"panel":"analyses","analysesPart":"runs","spectralUnit":"nm"}"#)
        XCTAssertTrue(steered.ok, steered.text)
        XCTAssertEqual(steered.body["panel"] as? String, "analyses")
        XCTAssertEqual(steered.body["analysesPart"] as? String, "runs")
        XCTAssertEqual((steered.body["display"] as? [String: Any])?["spectralUnit"] as? String, "nm")
        XCTAssertEqual(state.remoteAnalysis.detailPane, .analyses)
        XCTAssertEqual(state.analyses.inspector.part, .runs)
        state.analyses.inspector.part = .analysis
    }

    func testTheExportIsRemoteAnalysissSelectedSource() async throws {
        let (state, _) = try await opened()
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == "export_analysis_spectrum" } as? ExportSpectrumTool)
        let plan = try await tool.plan(.init(what: "data", format: "csv"), context: context)
        XCTAssertEqual(plan.kind, "export_analysis_spectrum")
        XCTAssertTrue(plan.summary.contains("Remote Analysis"), plan.summary)
        XCTAssertEqual(ChangeCatalog.kind(ofTool: "export_analysis_spectrum"), ChangeCatalog.kind(ofTool: "export_spectrum"),
                       "the person's setting for exports covers both")

        let appliers = state.makeRemoteAnalysisAppliers(activity: AgentActivityStore(fileName: "test-activity-\(UUID().uuidString).json"))
        let applier = try XCTUnwrap(appliers.first { $0.kind == plan.kind } as? any ResultReportingApplier)
        let proposal = PendingProposal(toolName: plan.kind, kind: plan.kind, summary: plan.summary, payload: plan.payload,
                                       origin: .external(clientID: "t"))
        let written = try JSONDecoder().decode(AutoAppliedAck.Extra.self, from: try await applier.applyReturningResult(proposal))
        let file = try XCTUnwrap(written.file)
        defer { try? FileManager.default.removeItem(atPath: file) }
        XCTAssertTrue(file.hasSuffix(".csv"), file)
        let text = try String(contentsOfFile: file, encoding: .utf8)
        XCTAssertEqual(text.split(separator: "\n").count, 1 + 1001, "Remote Analysis's spectrum, all of it")
    }
}

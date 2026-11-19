// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// One rule names a source, in every tool (plan 59 0.2, Q3): live,
/// `spec_normalize_continuum` refused `source: "2"`, an index other tools
/// took, and a title two epochs share picked the first without a word. One
/// table of keys, run against every tool that takes a source.
@MainActor
final class SourceKeyToolsTests: XCTestCase {
    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                        budget: ProposalBudget(limit: 99))
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("source-keys-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func file(_ path: String, _ text: String) throws -> URL {
        let url = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }

    private static let spectrumText = "wavelength [Angstrom],flux [Jy],err\n6550,1,0.1\n6560,2,0.1\n6570,1,0.1\n6580,1,0.1\n"

    /// vega.csv (spectrum 0), two star.csv in two folders (1 and 2), and photometry sed.csv.
    private typealias IDs = (vega: UUID, starA: UUID, starB: UUID, sed: UUID)

    /// The same files open in Spec Viewer and in Remote Analysis's workspace
    /// (plan 69): each tool names a source of its own screen, by the one rule.
    private func opened() async throws -> (AppState, viewer: IDs, analysis: IDs) {
        let state = AppState()
        return (state, try await open(in: state.specViewer), try await open(in: state.analysisWorkspace))
    }

    private func open(in viewer: SpecViewerModel) async throws -> IDs {
        for path in ["x/vega.csv", "y/star.csv", "z/star.csv"] {
            _ = await viewer.openItem(try file(path, Self.spectrumText))
        }
        _ = await viewer.openItem(try file("sed.csv", "band,wavelength [um],flux [mJy]\nJ,1.235,20.1\nW1,3.4,12.5\n"))
        XCTAssertEqual(viewer.sources.count, 3)
        XCTAssertEqual(viewer.photometry.count, 1)
        return (viewer.sources[0].id, viewer.sources[1].id, viewer.sources[2].id, viewer.photometry[0].id)
    }

    private func call(_ state: AppState, _ name: String, _ args: [String: JSONValue]) async throws -> (ok: Bool, body: [String: Any], text: String) {
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == name }, name)
        let result = await tool.invoke(arguments: try JSONEncoder().encode(args), context: context)
        if case .data(let data) = result {
            return (true, (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:], String(decoding: data, as: UTF8.self))
        }
        return (false, [:], "\(result)")
    }

    /// Each key, and the source it names; nil: refused.
    private func table(_ ids: IDs, in workspace: SpecViewerModel) -> [(String, UUID?)] {
        let starA = workspace.sources.first { $0.id == ids.starA }!
        return [
            ("0", ids.vega), ("2", ids.starB),
            ("VEGA.CSV", ids.vega), ("Vega.csv", ids.vega),
            (String(ids.starB.uuidString.prefix(8)).lowercased(), ids.starB),
            (ids.starA.uuidString, ids.starA),
            (starA.identity, ids.starA),
            ("star.csv", nil),
            ("nothing", nil),
        ]
    }

    func testEveryToolThatTakesASourceNamesItByOneRule() async throws {
        let (state, ids, inAnalysis) = try await opened()
        for (key, expected) in table(ids, in: state.specViewer) {
            // set_spec_view selects it.
            let set = try await call(state, "set_spec_view", ["source": .string(key)])
            XCTAssertEqual(set.ok, expected != nil, "set_spec_view “\(key)”: \(set.text)")
            if let expected { XCTAssertEqual(set.body["selected"] as? String, expected.uuidString, "set_spec_view “\(key)”") }

            let values = try await call(state, "get_spectrum", ["source": .string(key)])
            XCTAssertEqual(values.ok, expected != nil, "get_spectrum “\(key)”: \(values.text)")
            if let expected { XCTAssertEqual(values.body["source"] as? String, expected.uuidString, "get_spectrum “\(key)”") }

            let marks = try await call(state, "list_spectrum_annotations", ["source": .string(key)])
            XCTAssertEqual(marks.ok, expected != nil, "list_spectrum_annotations “\(key)”: \(marks.text)")
            if let expected {
                let path = state.specViewer.sources.first { $0.id == expected }?.url.path
                XCTAssertEqual(marks.body["file"] as? String, path, "list_spectrum_annotations “\(key)”")
            }

            let said = try await call(state, "set_spectrum_facts", ["source": .string(key), "medium": .string("air")])
            XCTAssertEqual(said.ok, expected != nil, "set_spectrum_facts “\(key)”: \(said.text)")
            if let expected {
                XCTAssertEqual(state.specViewer.sources.filter { $0.facts.medium == .air }.map(\.id), [expected], "set_spectrum_facts “\(key)”")
                _ = try await call(state, "set_spectrum_facts", ["source": .string(expected.uuidString), "medium": .string("file")])
            }
        }
        // Remote Analysis's tools, of its own sources, by the same rule (plan 69 D3).
        for (key, expected) in table(inAnalysis, in: state.analysisWorkspace) {
            let set = try await call(state, "set_analysis_view", ["source": .string(key)])
            XCTAssertEqual(set.ok, expected != nil, "set_analysis_view “\(key)”: \(set.text)")
            if let expected { XCTAssertEqual(set.body["selected"] as? String, expected.uuidString, "set_analysis_view “\(key)”") }

            let values = try await call(state, "get_analysis_spectrum", ["source": .string(key)])
            XCTAssertEqual(values.ok, expected != nil, "get_analysis_spectrum “\(key)”: \(values.text)")
            if let expected { XCTAssertEqual(values.body["source"] as? String, expected.uuidString, "get_analysis_spectrum “\(key)”") }

            let marks = try await call(state, "list_analysis_spectrum_annotations", ["source": .string(key)])
            XCTAssertEqual(marks.ok, expected != nil, "list_analysis_spectrum_annotations “\(key)”: \(marks.text)")
            if let expected {
                let path = state.analysisWorkspace.sources.first { $0.id == expected }?.url.path
                XCTAssertEqual(marks.body["file"] as? String, path, "list_analysis_spectrum_annotations “\(key)”")
            }

            let checked = try await call(state, "check_analysis", ["analysis": .string("spec_normalize_continuum"), "source": .string(key)])
            XCTAssertEqual(checked.ok, expected != nil, "check_analysis “\(key)”: \(checked.text)")
            if let expected {
                XCTAssertEqual((checked.body["sources"] as? [[String: Any]])?.first?["id"] as? String, expected.uuidString, "check_analysis “\(key)”")
            }

            let said = try await call(state, "set_analysis_source_facts", ["source": .string(key), "medium": .string("air")])
            XCTAssertEqual(said.ok, expected != nil, "set_analysis_source_facts “\(key)”: \(said.text)")
            if let expected {
                XCTAssertEqual(state.analysisWorkspace.sources.filter { $0.facts.medium == .air }.map(\.id), [expected],
                               "set_analysis_source_facts “\(key)”")
                _ = try await call(state, "set_analysis_source_facts", ["source": .string(expected.uuidString), "medium": .string("file")])
            }

            for descriptor in [SpectrumAnalyses.normalizeContinuum, SpectrumAnalyses.fitLineProfile] {
                do {
                    let chosen = try state.analysisSources(descriptor, ["source": .string(key)])
                    XCTAssertEqual(chosen.map(\.id), expected.map { [$0] }, "\(descriptor.id) “\(key)”")
                } catch {
                    XCTAssertNil(expected, "\(descriptor.id) “\(key)”: \(error)")
                }
            }
            do {
                let chosen = try state.analysisSources(SpectrumAnalyses.stackEpochs, ["sources": .array([.string(key), .string("1")])])
                XCTAssertEqual(chosen.map(\.id), expected.map { [$0, inAnalysis.starA] }, "spec_stack_epochs “\(key)”")
            } catch {
                XCTAssertNil(expected, "spec_stack_epochs “\(key)”: \(error)")
            }
        }
    }

    func testAKeyTwoSourcesShareIsRefusedNamingBoth() async throws {
        let (state, ids, inAnalysis) = try await opened()
        let set = try await call(state, "set_spec_view", ["source": .string("STAR.csv")])
        XCTAssertFalse(set.ok)
        for id in [ids.starA, ids.starB] {
            XCTAssertTrue(set.text.contains(String(id.uuidString.prefix(8))), "names each: \(set.text)")
        }
        // Asked of Remote Analysis, it says Remote Analysis (QA, 2026-11-18: it said Spec Viewer).
        let onAnalysis = try await call(state, "set_analysis_view", ["source": .string("STAR.csv")])
        XCTAssertFalse(onAnalysis.ok)
        XCTAssertTrue(onAnalysis.text.contains("sources open in Remote Analysis"), onAnalysis.text)
        XCTAssertFalse(onAnalysis.text.contains("Spec Viewer"), onAnalysis.text)
        XCTAssertThrowsError(try state.analysisSources(SpectrumAnalyses.normalizeContinuum, ["source": .string("star.csv")])) {
            XCTAssertTrue("\($0)".contains(String(inAnalysis.starB.uuidString.prefix(8))), "\($0)")
        }
    }

    func testAKeyOfAnotherKindIsRefusedSayingWhatItIs() async throws {
        let (state, ids, _) = try await opened()
        let selected = try await call(state, "set_spec_view", ["source": .string("sed")])
        XCTAssertEqual(selected.body["selected"] as? String, ids.sed.uuidString, "set_spec_view selects any kind")
        let values = try await call(state, "get_spectrum", ["source": .string("sed")])
        XCTAssertFalse(values.ok)
        XCTAssertTrue(values.text.contains("photometry"), values.text)
        XCTAssertThrowsError(try state.analysisSources(SpectrumAnalyses.normalizeContinuum, ["source": .string("sed")])) {
            XCTAssertTrue("\($0)".contains("photometry"), "\($0)")
        }
        let closed = try await call(state, "close_spectrum", ["source": .string("sed.CSV")])
        XCTAssertTrue(closed.ok, closed.text)
        XCTAssertTrue(state.specViewer.photometry.isEmpty)
    }
}

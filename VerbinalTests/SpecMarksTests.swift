// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Marks on a spectrum (plan 55 tier 1.4): kept as wavelengths, so they
/// stay on their feature in any unit; placed and changed by an assistant
/// with the same tools as the image marks.
@MainActor
final class SpecMarksTests: XCTestCase {
    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                        budget: ProposalBudget(limit: 9))
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("spec-marks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    func testAMarkStaysOnItsFeatureInAnyUnit() throws {
        let line = try XCTUnwrap(SpectralMarks.line(at: 6562.8, unit: .angstroms, text: "Hα", author: .user, id: "m1"))
        XCTAssertEqual(line.anchor.space, .spectral)
        XCTAssertEqual(line.anchor.x, 6.5628e-7, accuracy: 1e-18)
        XCTAssertEqual(SpectralMarks.span(of: line, in: .nanometres)?.lowerBound ?? 0, 656.28, accuracy: 1e-9)
        let band = try XCTUnwrap(SpectralMarks.band(230.5...230.6, unit: .gigahertz, text: "CO", author: .agent, id: "m2"))
        let span = try XCTUnwrap(SpectralMarks.span(of: band, in: .gigahertz))
        XCTAssertEqual(span.lowerBound, 230.5, accuracy: 1e-6)
        XCTAssertEqual(span.upperBound, 230.6, accuracy: 1e-6)
        XCTAssertNil(line.problem, "a line needs no size and no words")
        XCTAssertEqual(MarkSummary.place(line.anchor), "λ 6562.8 Å")
        XCTAssertFalse(Mark.Anchor(space: .spectral, x: -1, y: 0).isValid, "no place on a spectrum")
    }

    private func call(_ state: AppState, _ name: String, _ json: String) async throws -> (ok: Bool, body: [String: Any], text: String) {
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == name }, name)
        let result = await tool.invoke(arguments: Data(json.utf8), context: context)
        if case .data(let data) = result {
            return (true, (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:], String(decoding: data, as: UTF8.self))
        }
        return (false, [:], "\(result)")
    }

    func testAnAssistantMarksListsRenamesAndRemoves() async throws {
        var text = "wavelength [Angstrom],flux (Jy)\n"
        for i in 0...1000 { text += "\(5000 + i),1\n" }
        let url = folder.appendingPathComponent("marks.csv")
        try Data(text.utf8).write(to: url)
        let state = AppState()
        _ = await state.specViewer.open(url)

        let line = try await call(state, "annotate_spectrum", #"{"x":5500,"text":"a line"}"#)
        XCTAssertTrue(line.ok, line.text)
        let band = try await call(state, "annotate_spectrum", #"{"kind":"band","x":560,"to":540,"unit":"nm"}"#)
        XCTAssertTrue(band.ok, band.text)
        XCTAssertEqual((band.body["mark"] as? [String: Any])?["at"] as? [Double], [5400, 5600], "in the unit shown")
        let noTo = try await call(state, "annotate_spectrum", #"{"kind":"band","x":5400}"#)
        XCTAssertFalse(noTo.ok)

        state.specViewer.setSpectralUnit(.nanometres)
        let listed = try await call(state, "list_spectrum_annotations", "{}")
        let marks = try XCTUnwrap(listed.body["marks"] as? [[String: Any]])
        XCTAssertEqual(marks.count, 2)
        XCTAssertEqual(marks[0]["at"] as? [Double], [540, 560], "in order along the axis: the band starts first")
        XCTAssertEqual((marks[1]["at"] as? [Double])?.first ?? 0, 550, accuracy: 1e-9)
        XCTAssertEqual(marks[0]["author"] as? String, "agent")

        let id = try XCTUnwrap(marks[0]["id"] as? String)
        let renamed = try await call(state, "update_annotation", #"{"id":"\#(id)","text":"Hβ?","viewer":"spec"}"#)
        XCTAssertTrue(renamed.ok, renamed.text)
        let moved = try await call(state, "update_annotation", #"{"id":"\#(id)","x":5,"y":1,"viewer":"spec"}"#)
        XCTAssertFalse(moved.ok)
        XCTAssertTrue(moved.text.contains("annotate_spectrum"), moved.text)
        let removed = try await call(state, "remove_annotation", #"{"id":"\#(id)","viewer":"spec"}"#)
        XCTAssertTrue(removed.ok, removed.text)
        let target = try XCTUnwrap(state.specViewer.markTarget)
        XCTAssertEqual(state.marks.marks(on: target).count, 1)
        try? state.marks.remove(state.marks.marks(on: target)[0].id, from: target)
    }

    func testAnImageTakesNoBandOrLine() async throws {
        let state = AppState()
        let refused = try await call(state, "annotate_fits", #"{"kind":"band","x":1,"y":1,"radius":2}"#)
        XCTAssertFalse(refused.ok)
        XCTAssertTrue(refused.text.contains("annotate_spectrum"), refused.text)
    }
}

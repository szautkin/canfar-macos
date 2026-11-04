// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Finding marks on spectra and working the plot (plan 55 tier 1.4, the
/// person's review of 2026-11-04): looked for by words, place, kind and
/// whose; stepped through along the axis; labels kept apart; the overview's
/// window dragged, resized and drawn; ⌘Z; and the same through the tools.
@MainActor
final class SpecMarkFindingTests: XCTestCase {
    private func spectrum(_ x: [Double]) -> Spectrum1D? {
        Spectrum1D.Segment.make(spectral: x, flux: Array(repeating: 1, count: x.count)).flatMap {
            Spectrum1D(spectralUnit: .angstroms, fluxUnit: .relative, segments: [$0], provenance: .init(reader: "test", hdu: nil, detail: ""))
        }
    }

    private func line(_ angstroms: Double, _ text: String, _ id: String, author: Mark.Author = .user) -> Mark {
        SpectralMarks.line(at: angstroms, unit: .angstroms, text: text, author: author, id: id)!
    }

    // MARK: - Looking for marks

    func testWordsFindAMarkHoweverTheyAreWritten() {
        let alpha = line(6562.8, "Hα", "a")
        let oxygen = line(5006.8, "[O III]", "o")
        let sodium = line(5889.95, "Na D2", "n", author: .agent)
        let marks = [alpha, oxygen, sodium]
        func found(_ text: String, kind: SpecMarkFilter.Kind = .all, author: SpecMarkFilter.Author = .anyone) -> [String] {
            var filter = SpecMarkFilter()
            filter.text = text
            filter.kind = kind
            filter.author = author
            return SpecMarkList(marks: marks, filter: filter, unit: .nanometres).shown.map(\.id)
        }
        XCTAssertEqual(found("Hα"), ["a"])
        XCTAssertEqual(found("ha"), ["a"], "a Greek letter by its name, or its start")
        XCTAssertEqual(found("H alpha"), ["a"])
        XCTAssertEqual(found("halpha"), ["a"])
        XCTAssertEqual(found("OIII"), ["o"], "brackets and spaces left out")
        XCTAssertEqual(found("o iii"), ["o"])
        XCTAssertEqual(found("656"), ["a"], "its place in the unit shown")
        XCTAssertEqual(found("line"), ["o", "n", "a"], "its kind; in order along the axis")
        XCTAssertEqual(found("", author: .assistant), ["n"])
        XCTAssertEqual(found("", author: .mine), ["o", "a"])
        XCTAssertEqual(found("", kind: .bands), [])
        XCTAssertEqual(found("zz"), [])
        var none = SpecMarkFilter()
        none.text = "  "
        XCTAssertFalse(none.isActive, "blank words look for nothing")
        let list = SpecMarkList(marks: marks, filter: { var f = SpecMarkFilter(); f.text = "Na"; return f }(), unit: .nanometres)
        XCTAssertEqual(list.dimmed, ["a", "o"], "the rest drawn faint")
    }

    func testTheImageViewersFilterReadsTheSameWay() {
        let alpha = Mark(id: "s", kind: .callout, anchor: .init(space: .imagePixel, x: 1, y: 1), extent: nil, text: "Hα knot",
                         author: .user, style: nil, createdAt: Date())
        XCTAssertEqual(MarkSummary.filtered([alpha], by: "halpha").map(\.id), ["s"])
        XCTAssertEqual(MarkSummary.filtered([alpha], by: "knot ha").map(\.id), ["s"], "every word, in any order")
        XCTAssertEqual(MarkSummary.filtered([alpha], by: "pixel 1").map(\.id), ["s"])
    }

    func testMarksGoInOrderAlongTheAxisShownAndAreSteppedRound() {
        let marks = [line(6562.8, "Hα", "a"), line(4861.3, "Hβ", "b"), line(5006.8, "[O III]", "o")]
        XCTAssertEqual(SpectralMarks.sorted(marks, in: .angstroms).map(\.id), ["b", "o", "a"])
        XCTAssertEqual(SpectralMarks.sorted(marks, in: .gigahertz).map(\.id), ["a", "o", "b"], "frequency runs the other way")
        let ordered = SpectralMarks.sorted(marks, in: .angstroms)
        XCTAssertEqual(SpectralMarks.step(ordered, from: nil, forward: true)?.id, "b")
        XCTAssertEqual(SpectralMarks.step(ordered, from: nil, forward: false)?.id, "a")
        XCTAssertEqual(SpectralMarks.step(ordered, from: "o", forward: true)?.id, "a")
        XCTAssertEqual(SpectralMarks.step(ordered, from: "a", forward: true)?.id, "b", "round at the end")
        XCTAssertEqual(SpectralMarks.step(ordered, from: "b", forward: false)?.id, "a")
        XCTAssertNil(SpectralMarks.step([], from: nil, forward: true))
        XCTAssertEqual(SpectralMarks.detail(marks[0], in: .nanometres), "line · 656.28 nm")
        let band = SpectralMarks.band(6550...6575, unit: .angstroms, text: "", author: .user, id: "w")!
        XCTAssertEqual(SpectralMarks.place(of: band, in: .nanometres), "655–657.5 nm")
    }

    // MARK: - The plot and the overview

    func testLabelsCloseTogetherGoInRowsAndThePickedOneFirst() {
        let labels: [MarkLabelLayout.Label] = [.init(x: 100, width: 40), .init(x: 110, width: 40), .init(x: 300, width: 40)]
        XCTAssertEqual(MarkLabelLayout.rows(labels, rows: 3), [0, 1, 0], "two lines 10 points apart: one under the other")
        let crowded = (0..<4).map { MarkLabelLayout.Label(x: 100 + CGFloat($0), width: 40) }
        XCTAssertEqual(MarkLabelLayout.rows(crowded, rows: 3), [0, 1, 2, nil], "no room left: the line alone")
        var picked = crowded
        picked[3].first = true
        XCTAssertEqual(MarkLabelLayout.rows(picked, rows: 3)[3], 0, "the mark picked out is always named")
    }

    func testTheOverviewsWindowIsMovedResizedAndDrawn() {
        let brush = OverviewBrush(full: 0...1000, width: 500)
        let shown = 200.0...400.0   // 100–200 points
        XCTAssertEqual(brush.grip(at: 150, shown: shown), .window(offset: 100))
        XCTAssertEqual(brush.grip(at: 101, shown: shown), .low)
        XCTAssertEqual(brush.grip(at: 199, shown: shown), .high)
        XCTAssertEqual(brush.grip(at: 400, shown: shown), .new(from: 800))
        XCTAssertEqual(brush.grip(at: 400, shown: nil), .new(from: 800), "all in view: a drag draws a window")

        XCTAssertEqual(brush.range(.window(offset: 100), to: 250, shown: shown), 400...600, "moved, its size kept")
        XCTAssertEqual(brush.range(.window(offset: 100), to: 499, shown: shown), 800...1000, "held inside the spectrum")
        XCTAssertEqual(brush.range(.low, to: 50, shown: shown), 100...400)
        XCTAssertEqual(brush.range(.high, to: 50, shown: shown), 200...206, "an edge never crosses the other")
        XCTAssertEqual(brush.range(.new(from: 800), to: 300, shown: nil), 600...800)
        XCTAssertNil(brush.range(.new(from: 800), to: 401, shown: nil), "a press, not a drag")
        XCTAssertEqual(brush.click(at: 400, shown: shown), 700...900, "a click centres the window")
        XCTAssertNil(brush.click(at: 400, shown: nil))
        let narrow = 500.0...504.0
        XCTAssertEqual(brush.grip(at: 251, shown: narrow), .window(offset: 2), "a narrow window is moved, not resized")
    }

    func testZoomButtonsWorkAroundTheMiddle() throws {
        let model = SpecViewerModel(identity: { $0.path })
        let spectrum = try XCTUnwrap(spectrum(Array(stride(from: 1000.0, through: 2000, by: 1))))
        model.add(spectrum, id: "s", name: "s", from: URL(fileURLWithPath: "/tmp/zoom.csv"))
        XCTAssertFalse(model.canZoomOut)
        model.zoomIn()
        let range = try XCTUnwrap(model.display.xRange)
        XCTAssertEqual((range.lowerBound + range.upperBound) / 2, 1500, accuracy: 1e-9)
        XCTAssertEqual(range.upperBound - range.lowerBound, 1000 / 1.5, accuracy: 1e-9)
        XCTAssertTrue(model.canZoomOut)
        model.zoomOut()
        XCTAssertNil(model.display.xRange, "out to all of it")
    }

    // MARK: - ⌘Z

    func testTheSourcesChangesAreTakenBackAndDoneAgain() throws {
        let store = MarkStore(persistence: nil)
        let model = SpecViewerModel(identity: { $0.path })
        let spectrum = try XCTUnwrap(spectrum([5000, 6000, 7000]))
        model.add(spectrum, id: "s", name: "s", from: URL(fileURLWithPath: "/tmp/undo.csv"))
        let undo = UndoManager()
        undo.groupsByEvent = false
        let actions = SpecMarkActions(marks: store, viewer: model, undo: undo)
        func once(_ change: () -> Void) { undo.beginUndoGrouping(); change(); undo.endUndoGrouping() }
        let target = try XCTUnwrap(actions.target)

        var made: Mark?
        once { made = actions.markLine(at: 6562.8) }
        let mark = try XCTUnwrap(made)
        XCTAssertEqual(actions.selected, mark.id)
        XCTAssertEqual(undo.undoActionName, String(localized: "Add Mark"))
        undo.undo()
        XCTAssertTrue(store.marks(on: target).isEmpty)
        XCTAssertEqual(undo.redoActionName, String(localized: "Add Mark"))
        undo.redo()
        XCTAssertEqual(store.marks(on: target).map(\.id), [mark.id])

        once { actions.rename(mark.id, "  Hα ") }
        XCTAssertEqual(store.marks(on: target).first?.text, "Hα")
        undo.undo()
        XCTAssertEqual(store.marks(on: target).first?.text, "")
        undo.redo()
        XCTAssertEqual(store.marks(on: target).first?.text, "Hα")

        once { actions.remove(mark.id) }
        XCTAssertTrue(store.marks(on: target).isEmpty)
        XCTAssertEqual(undo.undoActionName, String(localized: "Remove Mark"))
        undo.undo()
        XCTAssertEqual(store.marks(on: target).first?.text, "Hα", "back as it was")
    }

    // MARK: - The same through the tools

    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                        budget: ProposalBudget(limit: 9))

    private func call(_ state: AppState, _ name: String, _ json: String) async throws -> (ok: Bool, body: [String: Any], text: String) {
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == name }, name)
        let result = await tool.invoke(arguments: Data(json.utf8), context: context)
        if case .data(let data) = result {
            return (true, (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:], String(decoding: data, as: UTF8.self))
        }
        return (false, [:], "\(result)")
    }

    func testAnAssistantLooksForMarksAndStepsThroughThem() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("spec-find-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var text = "wavelength [Angstrom],flux (Jy)\n"
        for i in 0...3000 { text += "\(4000 + i),1\n" }
        let first = folder.appendingPathComponent("one.csv"), second = folder.appendingPathComponent("two.csv")
        try Data(text.utf8).write(to: first)
        try Data(text.utf8).write(to: second)
        let state = AppState()
        _ = await state.specViewer.open(second)
        _ = try await call(state, "annotate_spectrum", #"{"x":6562.8,"text":"Hα"}"#)
        _ = await state.specViewer.open(first)
        for (x, name) in [(6562.8, "Hα"), (4861.3, "Hβ"), (5006.8, "[O III]")] {
            let made = try await call(state, "annotate_spectrum", #"{"x":\#(x),"text":"\#(name)"}"#)
            XCTAssertTrue(made.ok, made.text)
        }
        defer {
            for url in [first, second] {
                let target = MarkStore.Target(file: url, hdu: nil)
                for mark in state.marks.marks(on: target) { try? state.marks.remove(mark.id, from: target) }
            }
        }

        let found = try await call(state, "list_spectrum_annotations", #"{"query":"h","allSources":true}"#)
        XCTAssertTrue(found.ok, found.text)
        XCTAssertEqual(found.body["total"] as? Int, 3)
        XCTAssertEqual((found.body["marks"] as? [[String: Any]])?.compactMap { $0["text"] as? String }, ["Hβ", "Hα"])
        let elsewhere = try XCTUnwrap(found.body["elsewhere"] as? [[String: Any]])
        XCTAssertEqual(elsewhere.first?["title"] as? String, "two.csv")

        let filtered = try await call(state, "set_spec_view", #"{"markFilter":{"text":"alpha"},"tool":"line","zoom":"in"}"#)
        XCTAssertTrue(filtered.ok, filtered.text)
        let display = try XCTUnwrap(filtered.body["display"] as? [String: Any])
        XCTAssertEqual(display["tool"] as? String, "line")
        XCTAssertEqual((display["markFilter"] as? [String: Any])?["active"] as? Bool, true)
        XCTAssertNotNil(display["range"] as? [Double], "zoomed in")
        XCTAssertEqual((filtered.body["marks"] as? [String: Any])?["shown"] as? Int, 1)

        let stepped = try await call(state, "set_spec_view", #"{"stepMark":"next"}"#)
        XCTAssertTrue(stepped.ok, stepped.text)
        let picked = try XCTUnwrap((stepped.body["marks"] as? [String: Any])?["selected"] as? String)
        XCTAssertEqual(state.marks.marks(on: try XCTUnwrap(state.specViewer.markTarget)).first { $0.id == picked }?.text, "Hα")

        _ = try await call(state, "set_spec_view", #"{"markFilter":{"text":"zz"}}"#)
        let none = try await call(state, "set_spec_view", #"{"stepMark":"next"}"#)
        XCTAssertFalse(none.ok, "nothing to step to says so")
        let cleared = try await call(state, "set_spec_view", #"{"clearMarkFilter":true,"tool":"move"}"#)
        XCTAssertEqual((cleared.body["marks"] as? [String: Any])?["shown"] as? Int, 3)
        let bad = try await call(state, "set_spec_view", #"{"tool":"lasso"}"#)
        XCTAssertFalse(bad.ok)
    }
}

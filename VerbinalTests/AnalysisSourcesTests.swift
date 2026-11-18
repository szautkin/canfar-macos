// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// An analysis's sources (plan 55 2.10): the spectrum selected for one of
/// one spectrum; else those named, or those open of its kind — and the
/// Inspector's ticks, the first ones until the person ticks others.
@MainActor
final class AnalysisSourcesTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("analysis-sources-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func file(_ name: String, _ text: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func descriptor(_ kind: AnalysisDescriptor.DataKind, count: ClosedRange<Int>) -> AnalysisDescriptor {
        AnalysisDescriptor(id: kind == .photometry ? "sed_test" : "spec_test", version: "1.0.0", title: "Test", summary: "A test.",
                           method: "none", area: kind == .photometry ? .sed : .spectrum,
                           engine: .canfar(needs: [], runs: .session, calls: "test"), inputs: .init(kind, count: count),
                           outputs: [.init("n", "N", .value(.none))], usualSeconds: 1...2)
    }

    func testSourcesAreThoseNamedElseThoseOpenOfTheKind() async throws {
        let state = AppState()
        let viewer = state.analysisWorkspace
        let several = descriptor(.spectrum, count: 2...5)
        XCTAssertThrowsError(try state.analysisSources(descriptor(.photometry, count: 1...1), [:])) { error in
            XCTAssertTrue("\(error)".contains("takes 1 photometry table"), "\(error)")
        }
        for name in ["a", "b", "c"] {
            _ = await viewer.openItem(try file("\(name).csv", "wavelength [Angstrom],flux\n6550,1\n6560,2\n6570,1\n"))
        }
        _ = await viewer.openItem(try file("sed.csv", "band,wavelength [um],flux [mJy]\nJ,1.235,20.1\nW1,3.4,12.5\n"))
        XCTAssertEqual(try state.analysisSources(several, [:]).map(\.url.lastPathComponent), ["a.csv", "b.csv", "c.csv"])
        XCTAssertEqual(try state.analysisSources(several, ["sources": .array([.string("c.csv"), .string("a.csv")])])
            .map(\.url.lastPathComponent), ["c.csv", "a.csv"], "by file name or title, in the order named")
        XCTAssertThrowsError(try state.analysisSources(several, ["sources": .array([.string("a.csv")])]), "one is too few")
        XCTAssertThrowsError(try state.analysisSources(several, ["sources": .array([.string("sed.csv"), .string("a.csv")])]),
                             "photometry is not a spectrum")
        XCTAssertEqual(try state.analysisSources(descriptor(.photometry, count: 1...1), [:]).map(\.title), ["sed"])
        for id in viewer.sources.map(\.id) + viewer.photometry.map(\.id) { viewer.close(id) }
    }

    func testTheInspectorTicksTheFirstOnesUntilThePersonTicksOthers() {
        let model = AnalysisInspectorModel()
        let open = [UUID(), UUID(), UUID(), UUID()]
        XCTAssertEqual(model.sources(of: "spec_test", among: open, upTo: 3), Array(open.prefix(3)))
        model.tick(open[1], false, in: "spec_test", among: open, upTo: 3)
        model.tick(open[3], true, in: "spec_test", among: open, upTo: 3)
        XCTAssertEqual(model.sources(of: "spec_test", among: open, upTo: 3), [open[0], open[2], open[3]], "in the list's order")
        XCTAssertEqual(model.sources(of: "spec_test", among: Array(open.prefix(2)), upTo: 3), [open[0]], "a closed one is gone")
    }
}

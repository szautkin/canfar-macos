// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// Spec Viewer's sources (plan 55 tier 1.1): opening, a second look at the
/// same file, a file that is no spectrum, and closing.
@MainActor
final class SpecViewerModelTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("spec-viewer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func file(_ name: String, _ text: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func model() -> SpecViewerModel {
        SpecViewerModel(recentFiles: RecentFiles(key: "test.spec.\(UUID().uuidString)"), identity: { $0.path })
    }

    func testOpeningAFileShowsItsSpectrum() async throws {
        let url = try file("halpha.csv", "wavelength [Angstrom],flux (Jy)\n6560,1.0\n6562,0.5\n6564,1.0\n")
        let model = model()
        let opened = await model.open(url)
        let source = try XCTUnwrap(opened)
        XCTAssertEqual(model.sources.count, 1)
        XCTAssertEqual(model.selected?.id, source.id)
        XCTAssertEqual(model.document.state, .open)
        XCTAssertEqual(source.spectrum?.pointCount, 3)
        XCTAssertEqual(source.identity, url.path)
    }

    func testOpeningItAgainSelectsItRatherThanAddingIt() async throws {
        let a = try file("a.csv", "wave,flux\n5000,1\n5001,2\n")
        let b = try file("b.csv", "wave,flux\n6000,1\n6001,2\n")
        let model = model()
        let opened = await model.open(a)
        let first = try XCTUnwrap(opened)
        _ = await model.open(b)
        XCTAssertEqual(model.selected?.url, b)
        let again = await model.open(a)
        XCTAssertEqual(model.sources.count, 2)
        XCTAssertEqual(again?.id, first.id)
        XCTAssertEqual(model.selected?.id, first.id)
    }

    func testAFileWithNoSpectrumSaysSoAndLeavesTheRest() async throws {
        let good = try file("good.csv", "wave,flux\n5000,1\n5001,2\n")
        let bad = try file("notes.txt", "these are words, not numbers\n")
        let model = model()
        _ = await model.open(good)
        let none = await model.open(bad)
        XCTAssertNil(none)
        XCTAssertEqual(model.sources.count, 1, "what was open stays open")
        XCTAssertEqual(model.document.state.problem?.message.contains("notes.txt"), true)
    }

    func testChoosingAndClosing() async throws {
        let url = try file("one.csv", "wave,flux\n5000,1\n5001,2\n")
        let model = model()
        let opened = await model.open(url)
        let source = try XCTUnwrap(opened)
        model.choose("no such choice", of: source.id)
        XCTAssertEqual(model.sources.first?.chosen, source.chosen, "an unknown choice changes nothing")
        model.close(source.id)
        XCTAssertTrue(model.sources.isEmpty)
        XCTAssertNil(model.selected)
        XCTAssertEqual(model.document.state, .empty)
    }
}

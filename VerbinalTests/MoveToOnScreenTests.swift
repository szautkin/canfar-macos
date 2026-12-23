// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// Plan 46 M2, on screen: Move To… left of Remove File…, on while signed in
/// to CANFAR; and its sheet saying where each file goes and what the button
/// does — read as the person sees it, as an assistant reads it.
@MainActor
final class MoveToOnScreenTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        try await super.setUp()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("move-to-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        if let folder { try? FileManager.default.removeItem(at: folder) }
        super.tearDown()
    }

    private func record(cutout: Bool = false) throws -> DownloadedObservation {
        let file = folder.appendingPathComponent(cutout ? "745234p.cutout-qa46.fits" : "745234p.fits.fz")
        try Data("SIMPLE".utf8).write(to: file)
        var record = DownloadedObservation(publisherID: "ivo://cadc.nrc.ca/CFHT?745234/745234p", collection: "CFHT",
                                           observationID: "745234", targetName: "D2", instrument: "MegaPrime",
                                           filter: "r", ra: "", dec: "", startDate: "", calLevel: "2", localPath: file.path)
        record.fileSize = 6
        return record
    }

    private func show(_ view: some View, width: CGFloat, height: CGFloat) -> NSWindow {
        ShownWindow.open(view.frame(width: width, height: height).uiWindowPlace(.main),
                         size: CGSize(width: width, height: height))
    }

    /// The window's elements once `name` is among them and `also` holds.
    private func elements(of window: NSWindow, showing name: String,
                          also: ([UIElement]) -> Bool = { _ in true }) async throws -> [UIElement] {
        let source = AXElementSource(screenName: { _, _, _ in "research" })
        await source.ready()
        return try await ShownWindow.settled(window, by: source, name) { all in
            all.contains { $0.name == name } && also(all)
        }.1
    }

    func testMoveToSitsLeftOfRemoveFileWhileSignedIn() async throws {
        try await AXReadable.require()
        let state = AppState()
        state.researchModel.transfer.storage = ResearchFileTransferTests.FakeStorage()
        let window = show(ObservationDetailView(observation: try record(), model: state.researchModel), width: 1000, height: 700)
        defer { ShownWindow.close(window) }
        var all = try await elements(of: window, showing: "Move To…")
        let move = try XCTUnwrap(all.first { $0.name == "Move To…" }, "\(all.compactMap(\.name))")
        let remove = try XCTUnwrap(all.first { $0.name == "Remove File…" })
        XCTAssertLessThan(move.frame.minX, remove.frame.minX, "left of Remove File…")
        XCTAssertTrue(move.enabled)
        XCTAssertEqual(move.id, "research.moveTo")

        state.researchModel.transfer.storage = nil
        all = try await elements(of: window, showing: "Move To…") { all in
            all.contains { $0.name == "Move To…" && !$0.enabled }
        }
        let off = try XCTUnwrap(all.first { $0.name == "Move To…" })
        XCTAssertFalse(off.enabled, "signed out: off")
    }

    func testTheSheetSaysWhereEachFileGoesAndWhatTheButtonDoes() async throws {
        try await AXReadable.require()
        let state = AppState()
        let research = state.researchModel
        research.transfer.storage = ResearchFileTransferTests.FakeStorage()
        let sheet = MoveToModel(record: try record(cutout: true), transfer: research.transfer, store: research.observationStore)
        let window = show(MoveToSheet(model: sheet) {}, width: 600, height: 520)
        defer { ShownWindow.close(window) }
        var all = try await elements(of: window, showing: "Copy to Storage")
        var names = all.compactMap(\.name)
        for name in ["Move To", "To Your Storage", "745234p.cutout-qa46.fits", "Copy to Storage",
                     "Copy — keep it on this Mac too", "Move — remove it from this Mac once it is in your storage"] {
            XCTAssertTrue(names.contains(name), "\(name): \(names)")
        }
        XCTAssertTrue(names.contains { $0.hasSuffix(" to your storage") }, "the summary: \(names)")
        XCTAssertTrue(all.contains { $0.id == "research.moveTo.run" && $0.enabled })

        sheet.plan.keepCopy = false
        all = try await elements(of: window, showing: "Move to Storage")
        names = all.compactMap(\.name)
        XCTAssertTrue(names.contains("Move to Storage"), "\(names)")
        XCTAssertTrue(names.contains("The copy on this Mac is removed once the one in your storage is there."), "\(names)")
    }

    // MARK: - M3: the record's buttons over all of its files

    /// A cutout with its weight map, one kept in storage too.
    private func twoFiles() throws -> DownloadedObservation {
        let weight = folder.appendingPathComponent("745234p.cutout-qa46.weight.fits")
        try Data("SIMPLE".utf8).write(to: weight)
        var main = try record(cutout: true)
        main.storagePath = "Verbinal-Results/research/745234p.cutout-qa46.fits"
        return main.keeping(KeptFile(name: weight.lastPathComponent, localPath: weight.path, size: 6, downloadedAt: Date()))
    }

    func testRevealInFinderShowsEveryFileOnThisMac() throws {
        let urls = AppState().researchModel.revealURLs(try twoFiles())
        XCTAssertEqual(urls.map(\.lastPathComponent), ["745234p.cutout-qa46.fits", "745234p.cutout-qa46.weight.fits"])
    }

    func testRemoveFilesAsksWhichAndSaysWhatIsLost() async throws {
        try await AXReadable.require()
        let state = AppState()
        let record = try twoFiles()
        let detail = show(ObservationDetailView(observation: record, model: state.researchModel), width: 1000, height: 700)
        defer { ShownWindow.close(detail) }
        let names = try await elements(of: detail, showing: "Remove Files…").compactMap(\.name)
        XCTAssertTrue(names.contains("Remove Files…"), "several files: \(names)")

        let window = show(RemoveFilesSheet(observation: record, model: state.researchModel) {}, width: 520, height: 300)
        defer { ShownWindow.close(window) }
        let all = try await elements(of: window, showing: "Remove File")
        let read = all.compactMap(\.name)
        for name in ["Remove Files from This Mac", "745234p.cutout-qa46.fits, A copy stays in your storage",
                     "745234p.cutout-qa46.weight.fits, Its only copy: removing it loses it", "Remove File"] {
            XCTAssertTrue(read.contains(name), "\(name): \(read)")
        }
        // "Remove File", one: its only copy starts unchecked.
    }

    // MARK: - M4: storage's room

    func testOpeningMoveToAsksStorageForItsRoom() async throws {
        try await AXReadable.require()
        let state = AppState()
        let research = state.researchModel
        research.transfer.storage = ResearchFileTransferTests.FakeStorage()
        research.storageFree = { 3 }
        let sheet = research.openMoveTo(try record())
        try await eventually("storage's room") { sheet.plan.free != nil }
        XCTAssertEqual(sheet.plan.free, 3, "asked when it opens")
        XCTAssertFalse(sheet.plan.canRun, "6 bytes do not fit in 3")

        let window = show(MoveToSheet(model: sheet) {}, width: 600, height: 520)
        defer { ShownWindow.close(window) }
        let all = try await elements(of: window, showing: "There is not enough room in your storage for it.")
        let names = all.compactMap(\.name)
        XCTAssertTrue(names.contains("There is not enough room in your storage for it."), "\(names)")
        XCTAssertTrue(names.contains { $0.contains(" free") }, "the room it has: \(names)")
        XCTAssertEqual(all.first { $0.id == "research.moveTo.run" }?.enabled, false, "the button is off")
    }
}

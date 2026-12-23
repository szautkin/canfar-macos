// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// What an analysis or project tool refuses, and what a project's files and
/// merge keep.
@MainActor
final class AnalysisProjectFindingsTests: XCTestCase {
    private var folder: URL!
    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("analysis-findings-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func spectrumFile() throws -> URL {
        let url = folder.appendingPathComponent("lines.csv")
        var text = "wavelength [Angstrom],flux\n"
        for step in 0...40 { text += "\(6540 + step),1\n" }
        try Data(text.utf8).write(to: url)
        return url
    }

    private func refused(_ expression: () throws -> Void, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try expression(), file: file, line: line) { error in
            guard case ToolFailureReason.invalidArgument = error else { return XCTFail("\(error)", file: file, line: line) }
        }
    }

    func testABandOrSourcesThatAreNotAsSaidAreRefusedAndNullIsNotGiven() async throws {
        let state = AppState()
        let opened = await state.analysisWorkspace.open(try spectrumFile())
        _ = try XCTUnwrap(opened)
        let normalize = SpectrumAnalyses.normalizeContinuum
        XCTAssertNil(try state.analysisSetup(normalize, ["band": .null, "source": .null]).band)
        let band = { (a: Double, b: Double) -> [String: JSONValue] in ["band": .array([.double(a), .double(b)])] }
        refused { _ = try state.analysisSetup(normalize, band(6550, 6550)) }
        refused { _ = try state.analysisSetup(normalize, band(.nan, 6550)) }
        refused { _ = try state.analysisSetup(normalize, band(6550, .infinity)) }
        for bad: [String: JSONValue] in [["sources": .array([])], ["sources": .array([.int(1)])], ["sources": .string("lines.csv")],
                                         ["source": .int(1)]] {
            refused { _ = try state.analysisSources(normalize, bad) }
        }
    }

    func testACheckWithNoProjectOpenIsNotReady() async throws {
        let state = AppState()
        let opened = await state.analysisWorkspace.open(try spectrumFile())
        _ = try XCTUnwrap(opened)
        let checked = try await state.checkAnalysis(["analysis": .string(SpectrumAnalyses.normalizeContinuum.id)])
        XCTAssertEqual(checked.problems, [])
        XCTAssertEqual(checked.availability, "blocked")
        XCTAssertEqual(checked.blockedBy, "noProject")
    }

    func testATitleTakenIsRefusedBeforeThePersonIsAsked() async throws {
        let tool = CreateSpecProjectTool(places: { SpecProjectTools.Places(preferred: .mac, storageNote: nil) },
                                         titleTaken: { title, _ in title == "Taken" ? "There is one" : nil })
        do {
            _ = try await tool.plan(.init(name: " Taken ", place: nil), context: context)
            XCTFail("a proposal that could only fail")
        } catch let ToolFailureReason.invalidArgument(why) {
            XCTAssertEqual(why, "There is one")
        }
    }

    func testAProjectNamedExactlyIsNeverTakenWithOneThatReadsLikeIt() async throws {
        let entries = ["NGC 6720 North", "NGC_6720_North"].map { SpecProjectStore.Entry(name: $0, place: .mac) }
        XCTAssertEqual(SpecProjectTools.matching("NGC 6720 North", in: entries).map(\.name), ["NGC 6720 North"])
        XCTAssertEqual(SpecProjectTools.matching("ngc_6720_north", in: entries).map(\.name), ["NGC_6720_North"])
        XCTAssertEqual(SpecProjectTools.matching("NGC 6720 North", in: [entries[1]]).map(\.name), ["NGC_6720_North"])

        // It goes to storage under its kept name, which is taken there.
        let places = SpecProjectTools.Places(preferred: .storage, storageNote: nil,
                                             entries: [entries[0], .init(name: "NGC_6720_North", place: .storage)])
        do {
            _ = try await CopySpecProjectToStorageTool(places: { places }).plan(.init(name: "NGC 6720 North"), context: context)
            XCTFail("storage has that name")
        } catch let ToolFailureReason.invalidArgument(why) {
            XCTAssertTrue(why.contains("NGC_6720_North"), why)
        }
    }

    func testAnEmptyOrClimbingProjectNameRemovesNothing() async throws {
        let root = folder.appendingPathComponent("projects")
        let place = MacProjectPlace(root: root)
        try await place.write(Data("{}".utf8), "Kept")
        for name in ["", ".", "..", "Kept/.."] {
            do {
                try await place.remove(name)
                XCTFail("removed “\(name)”")
            } catch {}
        }
        do {
            _ = try await place.readFile("../Kept/project.json", of: "Kept")
            XCTFail("read outside the project's folder")
        } catch {}
        let kept = try await place.read("Kept")
        XCTAssertNotNil(kept)
        let none = try await place.readFile("runs/none/run.json", of: "Kept")
        XCTAssertNil(none)
    }

    func testAnItemWithNoIdKeepsItsPlaceWhenASourceIsAddedBeforeIt() throws {
        var base = SpecProject(title: "M", created: Date(timeIntervalSince1970: 1_700_000_000))
        let one: JSONValue = .object(["app": .string("other"), "note": .string("one")])
        let two: JSONValue = .object(["app": .string("other"), "note": .string("two")])
        base.kept.items = [one, two]
        var mine = base
        mine.sources = [.init(id: "s1", identity: "vos:a.fits", name: "a.fits", choice: "")]
        var theirs = base
        theirs.kept.items = [two]
        let merged = try SpecProjectFile.merge(base: base, mine: mine, theirs: theirs)
        XCTAssertEqual(merged.kept.items, [two], "the one they removed, and only it")
        XCTAssertEqual(merged.sources.map(\.id), ["s1"])
    }

    func testAKindThisVerbinalDoesNotKnowIsKeptAndTheProjectOpens() throws {
        let data = Data(#"{"format":2,"rev":1,"id":"p","title":"M","created":"2026-01-01T00:00:00Z","items":[{"app":"spec","id":"c","kind":"cube","identity":"vos:c","name":"c"}]}"#.utf8)
        let file = try SpecProjectFile(data: data)
        XCTAssertEqual(file.project.sources, [])
        XCTAssertEqual(file.project.kept.items.count, 1)
        XCTAssertThrowsError(try SpecProjectFile(data: Data(#"{"format":3}"#.utf8))) { error in
            XCTAssertEqual(error as? SpecProjectFile.Newer, .init(format: 3), "said, whatever else it holds")
        }
        XCTAssertThrowsError(try SpecProjectFile(data: Data(#"{"format":0,"rev":1,"name":"M","created":"2026-01-01T00:00:00Z"}"#.utf8)))
    }

    func testOnlyOldStorageCopiesAreSwept() throws {
        let old = folder.appendingPathComponent(StorageCopies.prefix + "old")
        let fresh = folder.appendingPathComponent(StorageCopies.prefix + "fresh")
        let other = folder.appendingPathComponent("other")
        for made in [old, fresh, other] { try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true) }
        let past = Date(timeIntervalSinceNow: -30 * 86400)
        for url in [old, other] { try FileManager.default.setAttributes([.modificationDate: past], ofItemAtPath: url.path) }
        StorageCopies.sweep(folder, before: Date(timeIntervalSinceNow: -7 * 86400))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["other", StorageCopies.prefix + "fresh"])
    }
}

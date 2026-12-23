// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import os
import XCTest
import VerbinalKit
@testable import Verbinal

/// File ▸ Export All… writes everything that is the person's (the person,
/// QA 83; plan 85 D6): it wrote Research and Search only.
@MainActor
final class ExportAllTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("export-all-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
        try super.tearDownWithError()
    }

    /// Every collection of the person's work the sync knows is in Export All, but the results (files,
    /// in Downloads and in their storage already): a collection added later fails here until it is.
    func testEveryCollectionOfYourWorkIsInExportAll() throws {
        for id in StorageKindCatalog.work where id != "results" {
            let module = try XCTUnwrap(ExportAll.module(of: id), "\(id) is not in Export All")
            XCTAssertTrue(ExportAll.ids.contains(module), "\(id)")
        }
        XCTAssertNil(ExportAll.module(of: "results"))
        let covered = Set(StorageKindCatalog.work.compactMap(ExportAll.module(of:)))
        XCTAssertEqual(Set(ExportAll.ids).subtracting(covered), ["projects"], "only the projects are kept apart from the sync")
        XCTAssertEqual(AppState().exportModules(ExportAll.ids).map(\.module.moduleID), ExportAll.ids, "each one built")
    }

    /// The sheet offers every module, each chosen, its count read as it opens.
    func testTheSheetOffersEveryModuleChosen() {
        let rows = ExportDialogView.selections(AppState().exportModules(ExportAll.ids))
        XCTAssertEqual(rows.map(\.moduleID), ExportAll.ids)
        XCTAssertTrue(rows.allSatisfy(\.isEnabled))
        XCTAssertEqual(rows.filter { $0.count == nil }.map(\.moduleID), ["research", "search"], "known at once")
    }

    private struct Note: Codable, Equatable, Sendable {
        var id: String
        var text: String
        var at: Date
    }

    private func notes(_ records: [Note]) -> CollectionKind<RecordCollection<Note>> {
        CollectionKind(id: "workflows", defaultFolder: ".verbinal/workflows", collection: RecordCollection(
            records: { records }, key: { $0.id }, changedAt: { $0.at }, keep: { _ in }, remove: { _ in },
            title: { "the note \($0.text)" }))
    }

    /// A collection writes each item as the sync writes it, in `items/`, and lists them by what each is.
    func testACollectionWritesItsItemsAsTheSyncDoes() async throws {
        let records = [Note(id: "b", text: "Second", at: Date(timeIntervalSince1970: 1_800_000_100)),
                       Note(id: "a", text: "First", at: Date(timeIntervalSince1970: 1_800_000_000))]
        let kind = notes(records)
        let output = try await WorkCollectionExporter(kind: kind).export(options: ExportOptions())
        let items = await kind.collection.items()
        XCTAssertEqual(output.itemCounts["items"], 2)
        for item in items {
            XCTAssertEqual(output.jsonFiles["items/\(item.fileName)"], item.encoded(), "as the sync writes \(item.key)")
        }
        let list = try XCTUnwrap(output.markdownFiles["workflows.md"])
        XCTAssertTrue(list.contains("- the note First\n- the note Second\n"), list)
        let empty = await WorkCollectionExporter(kind: notes([])).countLabel()
        XCTAssertEqual(empty, "0 items")

        let written = await ExportService().exportAll(to: folder, modules: [WorkCollectionExporter(kind: kind)])
        let bundle = try XCTUnwrap(written)
        for item in items {
            XCTAssertTrue(FileManager.default.fileExists(atPath: bundle.appendingPathComponent("workflows/items/\(item.fileName)").path))
        }
        let manifest = try JSONDecoder.iso.decode(ExportManifest.self, from: Data(contentsOf: bundle.appendingPathComponent("manifest.json")))
        XCTAssertEqual(manifest.modules.first?.files, ["workflows/items/", "workflows/workflows.md"], "its items as one folder")
    }

    /// A project on this Mac goes whole — its file, its runs, their products; one in storage, its file as
    /// this Mac last read it, said so.
    func testProjectsOnThisMacGoWholeAndThoseInStorageAsLastRead() async throws {
        let mac = folder.appendingPathComponent("mac")
        // What this Mac keeps of a project in storage, as it was last read.
        let cache = DiskPersistence<SpecProjectStore.DeviceState>(
            subdirectory: "test-export-\(UUID().uuidString)", fileName: "spec_projects.json",
            logger: Logger(subsystem: "tests", category: "export"))
        let cacheFolder = try XCTUnwrap(cache.fileURL).deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: cacheFolder) }
        let away = SpecProject(title: "M57 kinematics", created: Date(timeIntervalSince1970: 1_800_000_000))
        let awayData = try SpecProjectFile(project: away, rev: 3, device: nil).data()
        var kept = SpecProjectStore.DeviceState()
        kept.cached[SpecProjectPlace.storage.rawValue + "/M57"] = .init(data: awayData)
        XCTAssertTrue(cache.write(kept))
        let store = SpecProjectStore(mac: MacProjectPlace(root: mac), persistence: cache)
        let project = SpecProject(title: "NGC 7027 ionisation", created: Date(timeIntervalSince1970: 1_800_000_000))
        try await store.macPlace.write(try SpecProjectFile(project: project, rev: 1, device: nil).data(), "NGC_7027")
        try await store.macPlace.writeFile(Data("{}".utf8), "runs/r1/run.json", of: "NGC_7027")
        try await store.macPlace.writeFile(Data("wavelength,model\n".utf8), "runs/r1/fit.csv", of: "NGC_7027")

        let exporter = SpecProjectsExporter(store: store)
        let label = await exporter.countLabel()
        XCTAssertEqual(label, "2 projects")
        let written = await ExportService().exportAll(to: folder.appendingPathComponent("out"), modules: [exporter])
        let bundle = try XCTUnwrap(written)
        let copied = bundle.appendingPathComponent("projects/mac/NGC_7027")
        for path in ["project.json", "runs/r1/run.json", "runs/r1/fit.csv"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: copied.appendingPathComponent(path).path), path)
        }
        let list = try String(contentsOf: bundle.appendingPathComponent("projects/projects.md"), encoding: .utf8)
        XCTAssertTrue(list.contains("**NGC 7027 ionisation** — 0 sources, 0 runs; on this Mac"), list)
        XCTAssertTrue(list.contains("**M57 kinematics** — 0 sources, 0 runs; in your CANFAR storage"), list)
        XCTAssertEqual(try Data(contentsOf: bundle.appendingPathComponent("projects/storage/M57/project.json")), awayData)
        let readme = try String(contentsOf: bundle.appendingPathComponent("README.md"), encoding: .utf8)
        XCTAssertTrue(readme.contains("2 projects"), readme)
        XCTAssertTrue(readme.contains("as this Mac last read it"), readme)
    }

    // MARK: - For an assistant

    func testTheToolChoosesModulesAsTheSheetDoes() throws {
        XCTAssertEqual(try ExportResearchBundleTool.modules(nil), ["research"], "as before")
        XCTAssertEqual(try ExportResearchBundleTool.modules([]), ["research"])
        XCTAssertEqual(try ExportResearchBundleTool.modules(["all"]), ExportAll.ids)
        XCTAssertEqual(try ExportResearchBundleTool.modules(["workflows", "research"]), ["research", "workflows"], "in Export All's order")
        XCTAssertThrowsError(try ExportResearchBundleTool.modules(["research", "nope"])) { error in
            guard case ToolFailureReason.invalidArgument(let why)? = error as? ToolFailureReason else { return XCTFail("\(error)") }
            XCTAssertTrue(why.contains("nope") && why.contains("portalDefaults"), why)
        }
    }

    /// A proposal made before `modules` was there still exports Research.
    func testAProposalFromBeforeExportsResearch() throws {
        let old = Data(#"{"includeFileCopies":false,"uploadToVOSpace":true}"#.utf8)
        let payload = try JSONDecoder().decode(ExportResearchBundleTool.Payload.self, from: old)
        XCTAssertNil(payload.modules)
        XCTAssertTrue(payload.uploadToVOSpace)
    }
}

private extension JSONDecoder {
    static var iso: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

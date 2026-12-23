// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import XCTest
import VerbinalKit
@testable import Verbinal

/// Delete Project… (plan 67 phase 2b, D2): the project's own things go —
/// its file and its runs, wherever it is kept — and never the files it
/// refers to; never offline; and a save never brings back a project
/// deleted on another device.
@MainActor
final class SpecProjectDeleteTests: XCTestCase {
    typealias FakeStorage = SpecProjectTests.FakeStorage
    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("spec-delete-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func store() -> SpecProjectStore {
        SpecProjectStore(mac: MacProjectPlace(root: folder.appendingPathComponent("mac")), persistence: nil)
    }

    private func spectrumFile(_ name: String) throws -> URL {
        return try SpecFixtures.writeThreePoints(name, in: folder)
    }

    /// A run the project keeps — one that failed, so it needs no result —
    /// and a product in its folder.
    private func keepARun(_ store: SpecProjectStore) async throws {
        let request = AnalysisRequest(analysis: SpectrumAnalyses.fitLineProfile.id,
                                      inputs: [.init(identity: "x", name: "a.csv", checksum: "sha256:a")],
                                      band: .init(lower: 6550, upper: 6650, unit: "Angstrom"))
        await store.keep(failed: SpecProject.Run(failed: request, version: "1", engine: .canfar,
                                                 failure: .failed(code: "fitDiverged", text: "It did not converge.", details: nil),
                                                 id: "20261114-100000-0001", at: Date()))
        try await store.writeFile(Data("wavelength,model\n".utf8), "runs/20261114-100000-0001/fit.csv")
    }

    /// On this Mac: its folder goes, runs and all; the file it refers to
    /// stays; what goes is said first, by count.
    func testDeletingAProjectRemovesItsOwnThingsAndNeverTheFilesItRefersTo() async throws {
        let a = try spectrumFile("a.csv")
        let store = store()
        let model = SpecViewerModel(identity: { FileIdentity.key($0) })
        let tile = RemoteAnalysisModel(workspace: model, projects: store)
        let session = tile.session
        _ = await model.open(a)
        try await session.createProject(named: "Gone soon", in: .mac, adding: true)
        try await keepARun(store)
        let entry = try XCTUnwrap(store.open?.entry)

        let deletion = try await store.deletion(of: entry)
        XCTAssertEqual(deletion.title, "Gone soon")
        XCTAssertEqual(deletion.runs, 1)
        XCTAssertEqual(deletion.references, 1)
        XCTAssertEqual(deletion.places, [entry])

        try await session.deleteProject(entry)
        XCTAssertNil(store.open, "closed with it")
        XCTAssertTrue(model.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("mac/Gone_soon").path), "its folder, runs and all")
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.path), "the file it refers to stays")
        XCTAssertFalse(store.entries.contains(entry))
    }

    /// In storage: its folder goes there, with the copy of it on this Mac;
    /// with storage out of reach nothing goes and nothing waits to.
    func testAStorageProjectGoesThereWithItsMacCopyAndNeverOffline() async throws {
        let remote = FakeStorage()
        let store = store()
        let model = SpecViewerModel(identity: { FileIdentity.key($0) })
        let tile = RemoteAnalysisModel(workspace: model, projects: store)
        let session = tile.session
        _ = await model.open(try spectrumFile("a.csv"))
        try await session.createProject(named: "Both_places", in: .mac, adding: true)
        store.signedIn(remote: remote, hasStorage: { true })
        await store.refresh()
        try await session.copyProjectToStorage("Both_places")
        try await keepARun(store)
        let stored = SpecProjectStore.Entry(name: "Both_places", place: .storage)
        XCTAssertEqual(store.open?.entry, stored)
        let deletion = try await store.deletion(of: stored)
        XCTAssertEqual(deletion.places, [stored, .init(name: "Both_places", place: .mac)], "the copy on this Mac named too")

        await remote.setDown(true)
        do {
            try await session.deleteProject(stored)
            XCTFail("storage cannot be reached: nothing is deleted, nothing waits")
        } catch {
            XCTAssertEqual(Problem(error).kind, .offline, Problem(error).message)
        }
        let still = await remote.file(StorageProjectPlace.path("Both_places"))
        XCTAssertNotNil(still)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("mac/Both_places").path))

        await remote.setDown(false)
        try await session.deleteProject(stored)
        let left = await remote.paths().filter { $0.hasPrefix("Verbinal-Analysis/Both_places") }
        XCTAssertEqual(left, [], "its folder in storage, runs and all")
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("mac/Both_places").path), "and its copy here")
        XCTAssertNil(store.device.cached[stored.id], "this Mac's cached copy too")
        XCTAssertNil(store.open)
    }

    /// Deleted on another device: a save from this one finds storage's file
    /// gone and never writes it back, and says so.
    func testASaveNeverBringsBackAProjectDeletedElsewhere() async throws {
        let remote = FakeStorage()
        let store = store()
        store.signedIn(remote: remote, hasStorage: { true })
        let model = SpecViewerModel(identity: { FileIdentity.key($0) })
        let tile = RemoteAnalysisModel(workspace: model, projects: store)
        let session = tile.session
        _ = await model.open(try spectrumFile("a.csv"))
        try await session.createProject(named: "Elsewhere", in: .storage, adding: true)
        await remote.remove(prefix: "Verbinal-Analysis/Elsewhere")

        model.display.redshift = 0.1
        try await eventually("the save says it failed") { if case .failed = store.status { true } else { false } }
        let back = await remote.file(StorageProjectPlace.path("Elsewhere"))
        XCTAssertNil(back, "never written back")
        guard case .failed(let why) = store.status else { return XCTFail("not said: \(store.status)") }
        XCTAssertTrue(why.contains("deleted"), why)
    }

    // MARK: - Starting another project (QA 81)

    /// How long edits settle before a save, here: short, so that it is soon over.
    private static let saveDelay: Duration = .milliseconds(50)

    private func sources(of name: String, in remote: FakeStorage) async throws -> [String] {
        let stored = await remote.file(StorageProjectPlace.path(name))
        let data = try XCTUnwrap(stored, "\(name) in storage")
        return try SpecProjectFile(data: data).project.sources.map(\.name)
    }

    /// A storage project made empty while another was open: closing what was
    /// open settled into a save of the project still open — making one in
    /// storage takes seconds, longer than a save waits — and wrote it with
    /// nothing in it. 16293-2422 lost its eight sources so.
    func testStartingAnEmptyProjectNeverEmptiesTheOneOpen() async throws {
        let remote = FakeStorage()
        let store = store()
        store.signedIn(remote: remote, hasStorage: { true })
        let model = SpecViewerModel(identity: { FileIdentity.key($0) })
        let session = RemoteAnalysisModel(workspace: model, projects: store).session
        _ = await model.open(try spectrumFile("a.csv"))
        _ = await model.open(try spectrumFile("b.csv"))
        session.saveDelay = Self.saveDelay
        try await session.createProject(named: "Kept", in: .storage, adding: true)
        let before = try await sources(of: "Kept", in: remote)
        XCTAssertEqual(before.sorted(), ["a.csv", "b.csv"])

        // Making the new one is held in storage for longer than a save waits.
        await remote.holdWrites()
        let making = Task { try await session.createProject(named: "Fresh", in: .storage, adding: false) }
        try await eventually("the new project's write is under way") { await remote.writesHeld > 0 }
        try await Task.sleep(for: Self.saveDelay * 4)
        await remote.releaseWrites()
        try await making.value
        // Nothing to wait for: a save that should not be made has had ten times its wait.
        try await Task.sleep(for: Self.saveDelay * 10)
        let after = try await sources(of: "Kept", in: remote)
        XCTAssertEqual(after.sorted(), before.sorted(), "the project that was open keeps its sources")
        XCTAssertEqual(store.open?.entry.name, "Fresh")
        let fresh = try await sources(of: "Fresh", in: remote)
        XCTAssertEqual(fresh, [], "the new one starts empty")
    }

    /// Made empty, and storage did not take it: what was open is closed, as
    /// asked, and never saved as the empty screen.
    func testAProjectNotMadeLeavesTheOneOpenAsItWas() async throws {
        let remote = FakeStorage()
        let store = store()
        store.signedIn(remote: remote, hasStorage: { true })
        let model = SpecViewerModel(identity: { FileIdentity.key($0) })
        let session = RemoteAnalysisModel(workspace: model, projects: store).session
        _ = await model.open(try spectrumFile("a.csv"))
        session.saveDelay = Self.saveDelay
        try await session.createProject(named: "Kept", in: .storage, adding: true)
        let before = try await sources(of: "Kept", in: remote)

        // Storage goes down while the new one's write is on its way.
        await remote.holdWrites()
        let failing = Task { try await session.createProject(named: "Never", in: .storage, adding: false) }
        try await eventually("the new project's write is under way") { await remote.writesHeld > 0 }
        await remote.setDown(true)
        await remote.releaseWrites()
        do {
            try await failing.value
            XCTFail("storage was down")
        } catch {
            XCTAssertEqual(Problem(error).kind, .offline, Problem(error).message)
        }
        await remote.setDown(false)
        try await Task.sleep(for: Self.saveDelay * 10)
        let after = try await sources(of: "Kept", in: remote)
        XCTAssertEqual(after, before, "never saved as the empty screen")
        XCTAssertNil(store.open, "what was open is closed, as asked")
    }

    // MARK: - A file: Delete…, through its owner (D2)

    /// Delete… on a file only this Mac has: it names the other projects
    /// that refer to it, and Move to Trash sends it there and out of this
    /// project; the other project keeps its entry, the file not found.
    func testDeletingAFileNamesTheOtherProjectsAndTrashesOnlyWhatOnlyThisMacHas() async throws {
        let a = try spectrumFile("a.csv")
        let store = store()
        let model = SpecViewerModel(identity: { FileIdentity.key($0) })
        let tile = RemoteAnalysisModel(workspace: model, projects: store)
        let session = tile.session
        var trashed: [URL] = []
        session.trashFile = { url in trashed.append(url); try FileManager.default.removeItem(at: url) }
        _ = await model.open(a)
        try await session.createProject(named: "First holder", in: .mac, adding: true)
        session.closeProject()
        let opened = await model.open(a)
        let id = try XCTUnwrap(opened?.id)
        try await session.createProject(named: "Second holder", in: .mac, adding: true)

        await session.askToDeleteFile(id)
        let asked = try XCTUnwrap(session.fileDeletionAsked)
        XCTAssertEqual(asked.name, "a.csv")
        XCTAssertEqual(asked.owner, .mac(a))
        XCTAssertEqual(asked.otherProjects, ["First holder"], "the other projects that refer to it, by title")

        try await session.trash(asked)
        XCTAssertEqual(trashed, [a])
        XCTAssertTrue(model.isEmpty, "out of this project")
        XCTAssertEqual(session.projectSnapshot(of: try XCTUnwrap(store.open?.project)).sources, [])
        session.closeProject()
        let missing = try await session.openProject(.init(name: "First_holder", place: .mac)) { source in
            let url = URL(fileURLWithPath: source.identity)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        XCTAssertEqual(missing.map(\.name), ["a.csv"], "the other project keeps its entry, shown as not here")
    }

    /// A file Research keeps, or one from the person's storage, is deleted
    /// by Research or Storage, by their own rules: never sent to the Trash
    /// from here.
    func testAResearchOrStorageFileIsTheirsToDelete() async throws {
        for (identity, owner) in [("caom:REC-1/a.csv", SpecProjectSession.FileOwner.research(recordKey: "REC-1")),
                                  ("vos:spectra/a.csv", .storage(path: "spectra/a.csv"))] {
            let a = try spectrumFile("a.csv")
            let model = SpecViewerModel(identity: { _ in identity })
            let tile = RemoteAnalysisModel(workspace: model, projects: store())
            let session = tile.session
            var trashed = false
            session.trashFile = { _ in trashed = true }
            let opened = await model.open(a)
            try await session.createProject(named: "Owner \(UUID().uuidString.prefix(4))", in: .mac, adding: true)
            await session.askToDeleteFile(try XCTUnwrap(opened?.id))
            let asked = try XCTUnwrap(session.fileDeletionAsked)
            XCTAssertEqual(asked.owner, owner)
            try await session.trash(asked)
            XCTAssertFalse(trashed, "\(identity): its owner deletes it")
            XCTAssertFalse(model.isEmpty)
            session.closeProject()
        }
    }

    // MARK: - For assistants

    /// delete_project is a removal by where the project is kept, waiting
    /// unless the person allows that kind; never "what an assistant made":
    /// a project an assistant made can hold the person's runs.
    func testAnAssistantsDeleteIsARemovalByPlaceAndSaysWhatGoes() async throws {
        let state = AppState()
        let name = "Del_\(UUID().uuidString.prefix(6))"
        _ = await state.analysisWorkspace.open(try spectrumFile("a.csv"))
        try await state.projectSession.createProject(named: name, in: .mac, adding: true)
        defer {
            state.projectSession.closeProject()
            try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name))
        }
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == "delete_project" } as? DeleteProjectTool)
        XCTAssertEqual(DeleteProjectTool.verbClass, .destructive)

        do {
            _ = try await tool.plan(.init(name: "no such project", place: nil), context: context)
            XCTFail("no such project")
        } catch ToolFailureReason.unknownTarget {}
        let plan = try await tool.plan(.init(name: name, place: "mac"), context: context)
        XCTAssertEqual(plan.summary, "Delete the project “\(name)” and its 0 runs from this Mac; the 1 file it refers to stays")
        let proposal = PendingProposal(toolName: "delete_project", kind: plan.kind, summary: plan.summary, payload: plan.payload,
                                       origin: .external(clientID: "t"))
        XCTAssertEqual(ChangeCatalog.kind(of: proposal), .removeFilesOnMac)
        XCTAssertTrue(ChangeCatalog.kindByCall.contains("delete_project"))

        let applier = try XCTUnwrap(state.makeRemoteAnalysisAppliers(activity: AgentActivityStore(fileName: "test-activity-\(UUID().uuidString).json"))
            .first { $0.kind == "delete_project" } as? any ResultReportingApplier)
        _ = try await applier.applyReturningResult(proposal)
        XCTAssertNil(state.projectSession.projects.open, "the open one closed first")
        XCTAssertFalse(FileManager.default.fileExists(atPath: MacProjectPlace.standard.root.appendingPathComponent(name).path))
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import XCTest
import VerbinalKit
@testable import Verbinal

/// A project's own list (plan 67 phase 2, 4b): what goes in only when the
/// person or the assistant's call says so; taken out without its file, and
/// put back as it was; its title and notes its own, its folder as made; a
/// member not found here, found again as the same entry.
@MainActor
final class SpecProjectMembershipTests: XCTestCase {
    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("spec-members-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func store() -> SpecProjectStore {
        SpecProjectStore(mac: MacProjectPlace(root: folder.appendingPathComponent("mac")), persistence: nil)
    }

    /// Remote Analysis over a workspace of its own, its projects in `store`.
    private func remote(_ store: SpecProjectStore) -> RemoteAnalysisModel {
        RemoteAnalysisModel(workspace: SpecViewerModel(identity: { FileIdentity.key($0) }), projects: store)
    }

    private func spectrumFile(_ name: String, in sub: String? = nil) throws -> URL {
        var place = folder!
        if let sub {
            place = place.appendingPathComponent(sub)
            try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        }
        let url = place.appendingPathComponent(name)
        try Data("wavelength [Angstrom],flux\n6500,1\n6600,2\n6700,1\n".utf8).write(to: url)
        return url
    }

    /// The project's entries as the viewer would save them now.
    private func members(_ session: SpecProjectSession) throws -> [SpecProject.Source] {
        session.projectSnapshot(of: try XCTUnwrap(session.projects.open?.project)).sources
    }

    private func call(_ state: AppState, _ name: String, _ json: String) async throws -> (ok: Bool, body: [String: Any], text: String) {
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == name }, name)
        let result = await tool.invoke(arguments: Data(json.utf8), context: context)
        if case .data(let data) = result {
            return (true, (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:], String(decoding: data, as: UTF8.self))
        }
        return (false, [:], "\(result)")
    }

    // MARK: - The layout and the list (4b)

    /// Plan 67 4b: a project open shows the main layout, even with nothing
    /// in it yet; the start screen is for no project and nothing open.
    func testAProjectOpenShowsTheLayoutEvenEmpty() async throws {
        let tile = remote(store())
        let session = tile.session
        let model = tile.session.workspace
        XCTAssertFalse(session.showsLayout, "no project, nothing open: the start screen")
        try await session.createProject(named: "Empty", in: .mac, adding: false)
        XCTAssertTrue(model.isEmpty)
        XCTAssertTrue(session.showsLayout, "its layout, to add to")
        XCTAssertEqual(tile.detailPane, .project, "an empty project shows itself in the side pane")
        session.closeProject()
        XCTAssertFalse(session.showsLayout)
    }

    /// "Remove from Project" takes the reference out and never the file;
    /// Undo puts the same entry back — its id, the spectrum chosen and what
    /// was said of it — not a new one.
    func testRemovingFromAProjectKeepsTheFileAndUndoPutsTheSameEntryBack() async throws {
        let a = try spectrumFile("a.csv"), b = try spectrumFile("b.csv")
        let tile = remote(store())
        let session = tile.session
        let model = tile.session.workspace
        _ = await model.open(a)
        let openedB = await model.open(b)
        let bID = try XCTUnwrap(openedB?.id)
        model.setFacts(SourceFacts(medium: .air), of: bID)
        try await session.createProject(named: "Two stars", in: .mac, adding: true)
        let entryB = try XCTUnwrap(try members(session).first { $0.name == "b.csv" })

        let removed = try XCTUnwrap(session.removeFromProject(bID))
        XCTAssertTrue(FileManager.default.fileExists(atPath: b.path), "the file stays")
        XCTAssertEqual(model.sources.map { $0.url.lastPathComponent }, ["a.csv"])
        XCTAssertEqual(try members(session).map(\.name), ["a.csv"], "out of the project")

        await session.restore(removed)
        let back = try members(session).first { $0.name == "b.csv" }
        XCTAssertEqual(back?.id, entryB.id, "the same entry, not a new one")
        XCTAssertEqual(back?.facts, SourceFacts(medium: .air), "what was said of it, back with it")
        XCTAssertEqual(model.selected?.url.lastPathComponent, "b.csv", "shown again")
        XCTAssertEqual(model.selected?.id, bID, "under the id the tools knew it by (QA 79, 79-P-6)")
        XCTAssertTrue(session.showsLayout)
    }

    /// 4b decision 1: a new project starts empty. What is open goes in only
    /// when the person says so; their files stay where they are either way.
    /// A question to add a file, asked in one project, goes when another is
    /// made with what is open: answered there, the file went into a project
    /// it was not asked for (plan 95 O3's gap check, which draws no question).
    func testAQuestionToAddGoesWhenAnotherProjectIsMade() async throws {
        let store = store()
        let session = remote(store).session
        try await session.createProject(named: "First", in: .mac, adding: false)
        session.askToAdd("a.csv") { }
        try await session.createProject(named: "Second", in: .mac, adding: true)
        XCTAssertNil(session.pendingAdd, "the question asked in First goes with it")
        session.askToAdd("b.csv") { }
        try await session.createProject(named: "Third", in: .mac, adding: false)
        XCTAssertNil(session.pendingAdd, "and the one asked in Second")
    }

    func testANewProjectTakesWhatIsOpenOnlyWhenThePersonSaysSo() async throws {
        let a = try spectrumFile("a.csv")
        let store = store()
        let tile = remote(store)
        let session = tile.session
        let model = tile.session.workspace
        _ = await model.open(a)
        try await session.createProject(named: "Empty start", in: .mac, adding: false)
        XCTAssertTrue(model.isEmpty, "the quick look closed: it starts empty")
        XCTAssertEqual(store.open?.project.sources, [])
        XCTAssertEqual(try members(session), [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.path), "its file where it was")

        session.closeProject()
        _ = await model.open(a)
        try await session.createProject(named: "With a", in: .mac, adding: true)
        XCTAssertEqual(store.open?.project.sources.map(\.name), ["a.csv"], "added, as the person said")
        XCTAssertEqual(tile.detailPane, .spectrum, "a project with something in it shows it")
    }

    /// Changed by plan 69 (the person, 2026-11-17). Before, opened from
    /// another screen while a project was open, the person was asked first.
    /// Now Spec Viewer is a viewer, in no project: a file opens there at once,
    /// to be looked at, and the project keeps what it had; Add to Project adds
    /// it — the file, what was said of it — and one in already is refused so.
    func testOpeningFromAnotherScreenOpensInSpecViewerAndAddToProjectAddsIt() async throws {
        let state = AppState()
        let viewer = state.specViewer
        let session = state.projectSession
        let a = try spectrumFile("a.csv"), b = try spectrumFile("b.csv")
        _ = await state.analysisWorkspace.open(a)
        try await session.createProject(named: "Adds \(UUID().uuidString.prefix(6))", in: .mac, adding: true)
        defer { session.closeProject() }
        await state.openInSpecViewer(b).value
        XCTAssertNil(session.pendingAdd, "never asked")
        XCTAssertEqual(viewer.sources.map { $0.url.lastPathComponent }, ["b.csv"], "opened at once, to look at")
        XCTAssertEqual(state.currentMode, .specViewer)
        XCTAssertEqual(try members(session).map(\.name), ["a.csv"], "the project as it was")

        let source = try XCTUnwrap(viewer.selected)
        viewer.setFacts(SpecSourceFactsSection.facts(source.facts, .medium, .said("vacuum")), of: source.id)
        let file = try XCTUnwrap(viewer.sourceFile(source.id))
        try await state.addToProject(file, by: .person)
        XCTAssertEqual(try members(session).map(\.name), ["a.csv", "b.csv"], "added, as the person said")
        XCTAssertEqual(state.analysisWorkspace.sources.first { $0.url.lastPathComponent == "b.csv" }?.facts.medium, .vacuum,
                       "what was said of it goes with it")
        do {
            try await state.addToProject(file, by: .person)
            XCTFail("in already")
        } catch {
            XCTAssertTrue(error.message.contains("already"), error.message)
        }
    }

    // MARK: - Its title and notes (D1, D6)

    /// The title and notes are the project's own: a new title is refused
    /// when another project has it (D6), its folder stays as made (D1), and
    /// a viewer change saved after never takes either back.
    func testATitleAndNotesAreTheProjectsOwnAndItsFolderStays() async throws {
        let store = store()
        let tile = remote(store)
        let session = tile.session
        let model = tile.session.workspace
        try await session.createProject(named: "First", in: .mac, adding: false)
        session.closeProject()
        try await session.createProject(named: "Second", in: .mac, adding: false)

        // A viewer change waiting to be saved while the title changes.
        model.display.redshift = 0.2
        try await session.retitleProject("Second, CO 2–1")
        XCTAssertEqual(store.open?.project.title, "Second, CO 2–1")
        XCTAssertEqual(store.open?.entry.name, "Second", "D1: the folder stays as made")
        do {
            try await session.retitleProject("first")
            XCTFail("D6: one title, one project")
        } catch {
            XCTAssertTrue(Problem(error).message.contains("Name it “first "), Problem(error).message)
        }
        XCTAssertEqual(store.open?.project.title, "Second, CO 2–1", "unchanged")
        try await session.retitleProject("second, co 2–1")
        await session.setProjectNotes("Observed in 2024, CO 2–1.")

        var saved = await store.file(of: .init(name: "Second", place: .mac))
        for _ in 0..<60 where saved?.project.view.redshift != 0.2 {
            try await Task.sleep(for: .milliseconds(50))
            saved = await store.file(of: .init(name: "Second", place: .mac))
        }
        XCTAssertEqual(saved?.project.view.redshift, 0.2, "the viewer's change, saved")
        XCTAssertEqual(saved?.project.title, "second, co 2–1", "its own title in another case is its own; never taken back")
        XCTAssertEqual(saved?.project.notes, "Observed in 2024, CO 2–1.")

        // A save waiting while the project changes under it — as another Mac's title merged in leaves it:
        // the waiting save starts from the project as it is then, not as it was when it began to wait.
        model.display.redshift = 0.3
        var merged = try XCTUnwrap(store.open?.project)
        merged.title = "Merged from the laptop"
        await store.save(merged)
        for _ in 0..<60 where saved?.project.view.redshift != 0.3 {
            try await Task.sleep(for: .milliseconds(50))
            saved = await store.file(of: .init(name: "Second", place: .mac))
        }
        XCTAssertEqual(saved?.project.view.redshift, 0.3)
        XCTAssertEqual(saved?.project.title, "Merged from the laptop", "never taken back by a save that waited")

        await store.refresh()
        XCTAssertEqual(store.title(of: .init(name: "First", place: .mac)), "First", "Open Project names projects by their titles")
        session.closeProject()
        XCTAssertEqual(store.title(of: .init(name: "Second", place: .mac)), "Merged from the laptop")
    }

    // MARK: - A member not here

    /// A member this Mac could not find is located as the same entry: its
    /// id, what was said of it; no longer missing.
    func testAMemberNotFoundIsLocatedAsTheSameEntry() async throws {
        let a = try spectrumFile("a.csv"), b = try spectrumFile("b.csv")
        let store = store()
        let tile = remote(store)
        let session = tile.session
        let model = tile.session.workspace
        _ = await model.open(a)
        let openedB = await model.open(b)
        model.setFacts(SourceFacts(medium: .air), of: try XCTUnwrap(openedB?.id))
        try await session.createProject(named: "Moved", in: .mac, adding: true)
        let entryB = try XCTUnwrap(try members(session).first { $0.name == "b.csv" })
        session.closeProject()

        let moved = try spectrumFile("b.csv", in: "elsewhere")
        try FileManager.default.removeItem(at: b)
        _ = try await session.openProject(.init(name: "Moved", place: .mac)) { source in
            let url = URL(fileURLWithPath: source.identity)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        let missing = try XCTUnwrap(session.projectMissing.first)
        XCTAssertEqual(missing.id, entryB.id)

        let unreadable = folder.appendingPathComponent("nothing.csv")
        try Data("not a table".utf8).write(to: unreadable)
        let refused = await session.locate(missing, at: unreadable)
        XCTAssertFalse(refused)
        XCTAssertEqual(session.projectMissing.map(\.id), [entryB.id], "still missing")

        let found = await session.locate(missing, at: moved)
        XCTAssertTrue(found)
        XCTAssertEqual(session.projectMissing, [])
        let back = try XCTUnwrap(try members(session).first { $0.name == "b.csv" })
        XCTAssertEqual(back.id, entryB.id, "the same entry")
        XCTAssertEqual(back.facts, SourceFacts(medium: .air))
        XCTAssertEqual(try members(session).count, 2)
    }

    // MARK: - Assistants

    /// Changed by plan 69 (the person, 2026-11-17). Before, `open_spectrum`
    /// with a project open was refused unless its call added the file. Now it
    /// opens in Spec Viewer, to look at, and the project keeps what it had;
    /// `add_to_project` with `source` adds it, as Spec Viewer's Add to Project
    /// does — with what was said of it (phase 7: it was `open_spectrum`'s
    /// `addToProject`) — and the bar says who did; the open-by-viewer route
    /// only opens.
    func testAnAssistantAddsToAnOpenProjectOnlyAsItsCallSays() async throws {
        let state = AppState()
        let spectrum = try FITSTestFixtures.writeSpectrumTable()
        defer { try? FileManager.default.removeItem(at: spectrum) }
        var record = DownloadedObservation(publisherID: "ivo://cadc.nrc.ca/HST?ofhjnq010/ofhjnq010-\(UUID().uuidString.prefix(6))",
                                           collection: "HST", observationID: "ofhjnq010", targetName: "TOI-1235",
                                           instrument: "STIS", filter: "G140L", ra: "", dec: "", startDate: "", calLevel: "2",
                                           localPath: spectrum.path)
        record.files = [KeptFile(name: spectrum.lastPathComponent, localPath: spectrum.path, bookmarkData: nil, size: nil, downloadedAt: Date())]
        let kept = state.researchModel.observationStore.save(record)
        defer { state.researchModel.observationStore.remove(kept) }
        let model = state.specViewer
        let session = state.projectSession
        try await session.createProject(named: "Assistant adds \(UUID().uuidString.prefix(6))", in: .mac, adding: false)
        defer { session.closeProject() }

        let args = #""downloaded_observation_id":"\#(kept.publisherID)","file":"\#(spectrum.lastPathComponent)""#
        let looked = try await call(state, "open_spectrum", "{\(args)}")
        XCTAssertTrue(looked.ok, looked.text)
        XCTAssertEqual(model.sources.count, 1, "opened in Spec Viewer, to look at")
        XCTAssertEqual(try members(session), [], "nothing goes in unasked")
        // open_spectrum's `addToProject` is gone (phase 7): the router refuses it, naming it, never quietly ignored.
        let stale = await RoutedCall.call(state, "open_spectrum", #"{\#(args),"addToProject":true}"#)
        XCTAssertFalse(stale.ok)
        XCTAssertTrue(stale.text.contains(#"unknown argument(s) ["addToProject"]"#), stale.text)
        XCTAssertEqual(try members(session), [])

        let said = try await call(state, "set_spectrum_facts", #"{"source":"\#(spectrum.lastPathComponent)","medium":"air"}"#)
        XCTAssertTrue(said.ok, said.text)
        let added = try await call(state, "add_to_project", #"{"source":"\#(spectrum.lastPathComponent)"}"#)
        XCTAssertTrue(added.ok, added.text)
        XCTAssertEqual(try members(session).map(\.name), [spectrum.lastPathComponent])
        XCTAssertEqual(session.assistantNote?.name, spectrum.lastPathComponent, "the bar says so")
        let inProject = try XCTUnwrap(state.analysisWorkspace.sources.first)
        XCTAssertEqual(session.assistantNote?.what, .added(inProject.id))
        XCTAssertEqual(inProject.facts.medium, .air, "with what was said of it in Spec Viewer")
        let twice = try await call(state, "add_to_project", #"{"source":"\#(spectrum.lastPathComponent)"}"#)
        XCTAssertFalse(twice.ok)
        XCTAssertTrue(twice.text.contains("already"), twice.text)

        let other = try spectrumFile("c.csv")
        _ = try await state.openForAgent(other, in: .spec)
        XCTAssertTrue(model.isOpen(other), "opened in Spec Viewer")
        XCTAssertEqual(try members(session).count, 1, "and only there")
    }

    /// An assistant's new project starts empty unless its call adds what is
    /// open, and its proposal says which.
    func testAnAssistantsNewProjectTakesWhatIsOpenOnlyAsItsCallSays() async throws {
        let places = SpecProjectTools.Places(preferred: .mac, storageNote: nil)
        let tool = CreateSpecProjectTool { places }
        let empty = try await tool.plan(.init(name: "Bare", place: "mac"), context: context)
        XCTAssertTrue(empty.summary.contains("empty"), empty.summary)
        XCTAssertNil(try JSONDecoder().decode(SpecProjectTools.CreateRequest.self, from: empty.payload).addOpen)
        let adding = try await tool.plan(.init(name: "Full", place: "mac", addOpen: true), context: context)
        // A project is Remote Analysis's since plan 69: what is open there.
        XCTAssertTrue(adding.summary.contains("with what is open in Remote Analysis"), adding.summary)
        XCTAssertEqual(try JSONDecoder().decode(SpecProjectTools.CreateRequest.self, from: adding.payload).addOpen, true)
    }
}

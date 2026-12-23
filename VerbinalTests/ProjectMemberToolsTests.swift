// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import XCTest
import VerbinalKit
@testable import Verbinal

/// A project's list and words for assistants (plan 67, D4; the person,
/// 2026-11-13: "add mcp tools"): what the person's Add Source, Remove from
/// Project, Locate… and Project tab do, each by a tool.
@MainActor
final class ProjectMemberToolsTests: XCTestCase {
    private let context = AIToolContext.test()
    private var folder: URL?
    private var names: [String] = []

    override func setUpWithError() throws {
        let made = FileManager.default.temporaryDirectory.appendingPathComponent("member-tools-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        folder = made
    }

    override func tearDownWithError() throws {
        if let folder { try? FileManager.default.removeItem(at: folder) }
        for name in names { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
        try super.tearDownWithError()
    }

    private func inFolder(_ name: String) throws -> URL {
        try XCTUnwrap(folder).appendingPathComponent(name)
    }

    private func spectrumFile(_ name: String) throws -> URL {
        let url = try inFolder(name)
        try Data("wavelength [Angstrom],flux\n6500,1\n6600,2\n6700,1\n".utf8).write(to: url)
        return url
    }

    private func project(_ state: AppState, _ title: String? = nil, adding: Bool = false) async throws -> String {
        let name = title ?? "Tools_\(UUID().uuidString.prefix(6))"
        names.append(SpecProjectStore.keptName(name))
        try await state.projectSession.createProject(named: name, in: .mac, adding: adding)
        return name
    }

    private func call(_ state: AppState, _ name: String, _ json: String) async throws -> (ok: Bool, body: [String: Any], text: String) {
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == name }, name)
        let result = await tool.invoke(arguments: Data(json.utf8), context: context)
        if case .data(let data) = result {
            return (true, (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:], String(decoding: data, as: UTF8.self))
        }
        return (false, [:], "\(result)")
    }

    private func members(_ state: AppState) throws -> [String] {
        state.projectSession.projectSnapshot(of: try XCTUnwrap(state.projectSession.projects.open?.project)).sources.map(\.name)
    }

    /// A Research record of a FITS spectrum, as the tools find files.
    private func record(_ state: AppState) throws -> (id: String, file: URL) {
        let spectrum = try FITSTestFixtures.writeSpectrumTable()
        addTeardownBlock { try? FileManager.default.removeItem(at: spectrum) }
        var record = DownloadedObservation(publisherID: "ivo://cadc.nrc.ca/HST?ofhjnq010/ofhjnq010-\(UUID().uuidString.prefix(6))",
                                           collection: "HST", observationID: "ofhjnq010", targetName: "TOI-1235",
                                           instrument: "STIS", filter: "G140L", ra: "", dec: "", startDate: "", calLevel: "2",
                                           localPath: spectrum.path)
        record.files = [KeptFile(name: spectrum.lastPathComponent, localPath: spectrum.path, bookmarkData: nil, size: nil, downloadedAt: Date())]
        let kept = state.researchModel.observationStore.save(record)
        addTeardownBlock { @MainActor in state.researchModel.observationStore.remove(kept) }
        return (kept.publisherID, spectrum)
    }

    // MARK: - New Project with It

    func testANewProjectWithAFileOpensItAndAsksAndAnUnreadableOneDoesNot() async throws {
        let state = AppState()
        defer { state.projectSession.closeProject() }
        let bad = try inFolder("nothing.csv")
        try Data("not a spectrum".utf8).write(to: bad)
        do {
            try await state.startProject(with: SpecSourceFile(url: bad))
            XCTFail("an unreadable file must be refused")
        } catch {}
        XCTAssertFalse(state.remoteAnalysis.newProjectPresented)

        let good = try spectrumFile("good.csv")
        try await state.startProject(with: SpecSourceFile(url: good))
        XCTAssertTrue(state.remoteAnalysis.newProjectPresented)
        XCTAssertEqual(state.analysisWorkspace.openFiles.map(\.url.lastPathComponent), ["good.csv"])
    }

    // MARK: - The tools there are (D4)

    func testTheProjectToolsHaveTheirGenericNames() {
        let names = Set(AppState().makeAgentTools().map(\.definition.name))
        for name in ["list_projects", "create_project", "open_project", "close_project", "update_project", "add_to_project",
                     "remove_from_project", "copy_project_to_storage", "remove_project_from_mac"] {
            XCTAssertTrue(names.contains(name), name)
        }
        XCTAssertTrue(names.filter { $0.hasSuffix("_spec_project") || $0 == "list_spec_projects" }.isEmpty, "D4: the six *_spec_project tools go")
    }

    /// Handout 72 B4, on `e09220a5`: `product` or `file` alone heard "give one of…", the count of ways
    /// being asked first; each now hears what it goes with. Two ways at once, or none, still hear the one-of.
    func testEachArgumentWithoutTheOneItGoesWithSaysWhichBeforeTheWays() throws {
        func refusal(_ json: String) throws -> String {
            let args = try JSONDecoder().decode(ProjectMemberTools.AddArgs.self, from: Data(json.utf8))
            return AppState.addRefusal(args).map { "\($0)" } ?? "none"
        }
        XCTAssertTrue(try refusal(#"{"product":"table"}"#).contains("`product` is a run's: give `run` with it"))
        XCTAssertTrue(try refusal(#"{"product":"table","path":"/tmp/a.csv"}"#).contains("`product` is a run's"))
        XCTAssertTrue(try refusal(#"{"file":"a.fits"}"#).contains(AppState.fileNeedsRecord))
        XCTAssertTrue(try refusal(#"{"run":"r","path":"/tmp/a.csv"}"#).contains("Give one of"))
        XCTAssertTrue(try refusal("{}").contains("Give one of"))
        XCTAssertTrue(try refusal(#"{"source":"a","missing":"b"}"#).contains("`missing` is found by"))
        XCTAssertEqual(try refusal(#"{"run":"r","product":"table"}"#), "none")
        XCTAssertEqual(try refusal(#"{"downloaded_observation_id":"x","file":"a.fits"}"#), "none")
    }

    // MARK: - Add and remove, as the person's list does

    /// add_to_project puts a file in, as Add Source does, and the bar says
    /// who; remove_from_project takes it out, never its file, and the bar's
    /// Put It Back brings the same entry back.
    func testAnAssistantAddsAndRemovesAndTheBarSaysEach() async throws {
        let state = AppState()
        let (id, file) = try record(state)
        let model = state.analysisWorkspace
        let none = try await call(state, "add_to_project", #"{"downloaded_observation_id":"\#(id)"}"#)
        XCTAssertFalse(none.ok, "no project open")
        XCTAssertTrue(none.text.contains("open_project"), none.text)

        _ = try await project(state)
        defer { state.projectSession.closeProject() }
        let added = try await call(state, "add_to_project", #"{"downloaded_observation_id":"\#(id)"}"#)
        XCTAssertTrue(added.ok, added.text)
        XCTAssertEqual(try members(state), [file.lastPathComponent])
        XCTAssertEqual((added.body["open"] as? [String: Any])?["sources"] as? [String], [file.lastPathComponent])
        XCTAssertEqual(state.projectSession.assistantNote?.what, .added(try XCTUnwrap(model.sources.first?.id)), "the bar says so")
        let again = try await call(state, "add_to_project", #"{"downloaded_observation_id":"\#(id)"}"#)
        XCTAssertFalse(again.ok, "in it already")

        let entry = try XCTUnwrap(state.projectSession.projectSnapshot(of: try XCTUnwrap(state.projectSession.projects.open?.project)).sources.first)
        let removed = try await call(state, "remove_from_project", #"{"source":"\#(file.lastPathComponent)"}"#)
        XCTAssertTrue(removed.ok, removed.text)
        XCTAssertEqual(try members(state), [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "the file stays")
        guard case .removed(let taken)? = state.projectSession.assistantNote?.what else { return XCTFail("the bar does not say it was removed") }
        await state.projectSession.restore(taken)
        XCTAssertEqual(state.projectSession.projectSnapshot(of: try XCTUnwrap(state.projectSession.projects.open?.project)).sources.first?.id, entry.id,
                       "Put It Back: the same entry")
        let unknown = try await call(state, "remove_from_project", #"{"source":"nothing.fits"}"#)
        XCTAssertFalse(unknown.ok)
    }

    /// The person, 2026-11-28: a project's sources filled the list one by one,
    /// the selection following each file read. Opening lists them all at
    /// once, each until its file is read, and the selection is set once: the
    /// first file read stands in until the project's own selection is read.
    func testOpeningAProjectListsItsSourcesFirstAndHoldsItsSelection() async throws {
        let state = AppState()
        let model = state.analysisWorkspace
        for name in ["a.csv", "b.csv", "c.csv"] {
            let file = try spectrumFile(name)
            _ = await model.open(file)
        }
        model.selectedID = model.sources.first { $0.url.lastPathComponent == "b.csv" }?.id
        let name = try await project(state, adding: true)
        defer { state.projectSession.closeProject() }
        let saved = state.projectSession.projectSnapshot(of: try XCTUnwrap(state.projectSession.projects.open?.project))
        XCTAssertEqual(saved.sources.map(\.name), ["a.csv", "b.csv", "c.csv"])
        XCTAssertEqual(saved.view.selected, saved.sources[1].id, "the project keeps b selected")
        state.projectSession.closeProject()

        let entry = try XCTUnwrap(state.projectSession.projects.entries.first { $0.name == SpecProjectStore.keptName(name) })
        var listed: [[String]] = []
        var selected: [String?] = []
        _ = try await state.projectSession.openProject(entry) { source in
            listed.append(state.projectSession.projectOpening.map(\.name))
            selected.append(model.sources.first { $0.id == model.selectedID }?.url.lastPathComponent)
            return URL(fileURLWithPath: source.identity)
        }
        XCTAssertEqual(listed, [["a.csv", "b.csv", "c.csv"], ["b.csv", "c.csv"], ["c.csv"]], "listed at once, each until read")
        XCTAssertEqual(selected, [nil, "a.csv", "b.csv"], "a stands in until b, the project's, is read; c never takes it")
        XCTAssertEqual(state.projectSession.projectOpening, [])
        XCTAssertEqual(model.sources.first { $0.id == model.selectedID }?.url.lastPathComponent, "b.csv")
        let open = try await call(state, "list_projects", "{}")
        XCTAssertEqual((open.body["open"] as? [String: Any])?["opening"] as? [String], [], "an assistant is told none is opening")
    }

    /// add_to_project with `missing` is the person's Locate…: the same entry,
    /// found where it is now; remove_from_project takes a missing one out.
    func testAnAssistantLocatesOrRemovesAMemberNotOnThisMac() async throws {
        let state = AppState()
        let model = state.analysisWorkspace
        let a = try spectrumFile("a.csv"), b = try spectrumFile("b.csv")
        _ = await model.open(a)
        _ = await model.open(b)
        let name = try await project(state, adding: true)
        defer { state.projectSession.closeProject() }
        let entryB = try XCTUnwrap(state.projectSession.projectSnapshot(of: try XCTUnwrap(state.projectSession.projects.open?.project)).sources.first { $0.name == "b.csv" })
        state.projectSession.closeProject()
        try FileManager.default.removeItem(at: b)
        let entry = try XCTUnwrap(state.projectSession.projects.entries.first { $0.name == SpecProjectStore.keptName(name) })
        _ = try await state.projectSession.openProject(entry) { source in
            let url = URL(fileURLWithPath: source.identity)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        let listed = try await call(state, "list_projects", "{}")
        XCTAssertEqual((listed.body["open"] as? [String: Any])?["missing"] as? [String], ["b.csv"])

        let (id, file) = try record(state)
        let located = try await call(state, "add_to_project", #"{"downloaded_observation_id":"\#(id)","missing":"b.csv"}"#)
        XCTAssertTrue(located.ok, located.text)
        XCTAssertEqual(state.projectSession.projectMissing, [])
        let back = state.projectSession.projectSnapshot(of: try XCTUnwrap(state.projectSession.projects.open?.project)).sources.first { $0.name == file.lastPathComponent }
        XCTAssertEqual(back?.id, entryB.id, "the same entry, found where it is now")

        state.projectSession.projectMissing = [entryB]
        let out = try await call(state, "remove_from_project", #"{"source":"b.csv"}"#)
        XCTAssertTrue(out.ok, out.text)
        XCTAssertEqual(state.projectSession.projectMissing, [])
    }

    /// Changed by plan 69 (the person, 2026-11-17: Spec Viewer is a viewer,
    /// in no project). Before, close_spectrum in a project was refused, as it
    /// would take a member out unsaid. Now it closes Spec Viewer's source, and
    /// the project keeps its member: remove_from_project takes one out.
    func testClosingASpectrumInSpecViewerLeavesTheProjectAsItIs() async throws {
        let state = AppState()
        let file = try spectrumFile("a.csv")
        _ = await state.specViewer.open(file)
        _ = await state.analysisWorkspace.open(file)
        _ = try await project(state, adding: true)
        defer { state.projectSession.closeProject() }
        let closed = try await call(state, "close_spectrum", #"{"source":"a.csv"}"#)
        XCTAssertTrue(closed.ok, closed.text)
        XCTAssertTrue(state.specViewer.isEmpty, "closed where it was looked at")
        XCTAssertEqual(try members(state), ["a.csv"], "the project keeps it")
    }

    // MARK: - Its title and notes

    /// update_project is a proposal of the notes kind: a title another
    /// project has is refused, the folder stays, and it is applied only to
    /// the project it was asked of.
    func testAnAssistantsTitleAndNotesAreProposedAndApplyToTheProjectAsked() async throws {
        let state = AppState()
        let taken = try await project(state)
        state.projectSession.closeProject()
        let name = try await project(state)
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == "update_project" } as? UpdateProjectTool)
        XCTAssertEqual(ChangeCatalog.kind(ofTool: "update_project"), .notesAndSaved)

        do {
            _ = try await tool.plan(.init(title: taken.lowercased()), context: context)
            XCTFail("D6: a title another project has")
        } catch let ToolFailureReason.invalidArgument(why) {
            XCTAssertTrue(why.contains("Name it"), why)
        }
        let plan = try await tool.plan(.init(title: "\(name) CO", notes: "Observed in 2024."), context: context)
        XCTAssertEqual(plan.summary, "Rename the project “\(name)” to “\(name) CO”, and change its notes")
        let applier = try XCTUnwrap(state.makeRemoteAnalysisAppliers(activity: AgentActivityStore(fileName: temporaryStoreName("activity")))
            .first { $0.kind == "update_project" } as? any ResultReportingApplier)
        let proposal = PendingProposal(toolName: "update_project", kind: plan.kind, summary: plan.summary, payload: plan.payload,
                                       origin: .external(clientID: "t"))
        _ = try await applier.applyReturningResult(proposal)
        XCTAssertEqual(state.projectSession.projects.open?.project.title, "\(name) CO")
        XCTAssertEqual(state.projectSession.projects.open?.project.notes, "Observed in 2024.")
        XCTAssertEqual(state.projectSession.projects.open?.entry.name, name, "D1: its folder stays")
        let listed = try await call(state, "list_projects", "{}")
        let open = try XCTUnwrap(listed.body["open"] as? [String: Any])
        XCTAssertEqual(open["title"] as? String, "\(name) CO")
        XCTAssertEqual(open["notes"] as? String, "Observed in 2024.")
        XCTAssertNotNil(open["created"] as? String)
        XCTAssertEqual(open["runs"] as? Int, 0)

        // Asked of one, applied after another was opened: nothing changes.
        let later = try await tool.plan(.init(notes: "For the first."), context: context)
        state.projectSession.closeProject()
        _ = try await project(state)
        let other = PendingProposal(toolName: "update_project", kind: later.kind, summary: later.summary, payload: later.payload,
                                    origin: .external(clientID: "t"))
        do {
            _ = try await applier.applyReturningResult(other)
            XCTFail("another project is open")
        } catch {
            XCTAssertTrue(errorWords(error).contains("is no longer the one open"), errorWords(error))
        }
        XCTAssertEqual(state.projectSession.projects.open?.project.notes, "")
        state.projectSession.closeProject()
    }

    /// set_spec_view's panel "project": the Project tab, while one is open.
    func testTheProjectTabIsAPanelWhileAProjectIsOpen() async throws {
        let state = AppState()
        let refused = try await call(state, "set_analysis_view", #"{"panel":"project"}"#)
        XCTAssertFalse(refused.ok)
        _ = try await project(state)
        defer { state.projectSession.closeProject() }
        state.remoteAnalysis.detailPane = .spectrum
        let shown = try await call(state, "set_analysis_view", #"{"panel":"project"}"#)
        XCTAssertTrue(shown.ok, shown.text)
        XCTAssertEqual(state.remoteAnalysis.detailPane, .project)
    }
}

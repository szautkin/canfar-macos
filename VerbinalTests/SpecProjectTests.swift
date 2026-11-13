// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Spec Viewer's projects (plan 55 tier 1.3): in the person's storage, or on
/// this Mac when they are signed out or have none; saved by revision and
/// merged with another device's; kept here when storage cannot be reached.
@MainActor
final class SpecProjectTests: XCTestCase {
    /// The person's storage, in memory; `down` makes it unreachable.
    actor FakeStorage: StorageRemote {
        var files: [String: Data] = [:]
        var down = false
        func setDown(_ value: Bool) { down = value }
        func put(_ data: Data, _ path: String) { files[path] = data }
        func file(_ path: String) -> Data? { files[path] }

        func list(_ folder: String) async throws -> [StorageItem]? {
            if down { throw URLError(.notConnectedToInternet) }
            let prefix = folder.isEmpty ? "" : folder + "/"
            let below = files.keys.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
            guard !below.isEmpty else { return nil }
            let names = Set(below.map { String($0.split(separator: "/").first ?? "") })
            return names.sorted().map { name in StorageItem(name: name, size: nil, modified: nil, isFolder: below.contains { $0.hasPrefix(name + "/") }) }
        }
        func read(_ path: String) async throws -> Data {
            if down { throw URLError(.notConnectedToInternet) }
            guard let data = files[path] else { throw NetworkError.httpError(404, "") }
            return data
        }
        func write(_ data: Data, to path: String) async throws {
            if down { throw URLError(.notConnectedToInternet) }
            files[path] = data
        }
        func isPublic(_ folder: String) async throws -> Bool { false }
        func hasHome() async throws -> Bool { true }
    }

    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("spec-projects-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    /// `project.json` as storage has it.
    private func stored(_ remote: FakeStorage, _ path: String) async throws -> SpecProjectFile {
        let data = await remote.file(path)
        return try SpecProjectFile(data: try XCTUnwrap(data))
    }

    private func store() -> SpecProjectStore {
        SpecProjectStore(mac: MacProjectPlace(root: folder.appendingPathComponent("mac")), persistence: nil)
    }

    private func project(_ name: String, sources: [String] = ["a"]) -> SpecProject {
        SpecProject(name: name, created: Date(timeIntervalSince1970: 1_800_000_000),
                    sources: sources.map { .init(id: $0, identity: "vos:spectra/\($0).fits", name: "\($0).fits", choice: "hdu1") })
    }

    // MARK: - The file and its merge

    func testTheFileSaysItsRevisionAndReadsBack() throws {
        var p = project("HD 12345 RV")
        p.view.redshift = 0.0234
        p.view.lineLists = ["nebular"]
        let file = SpecProjectFile(project: p, rev: 3, device: SyncDevice(id: "mac-1", name: "Office"))
        let back = try SpecProjectFile(data: try file.data())
        XCTAssertEqual(back, file)
        let text = String(decoding: try file.data(), as: UTF8.self)
        XCTAssertTrue(text.contains("\"rev\" : 3"), "a person and an assistant can read it: \(text.prefix(200))")
    }

    func testTwoMacsAddingASpectrumEachKeepBoth() throws {
        let base = project("P", sources: ["a"])
        var mine = base, theirs = base
        mine.sources.append(.init(id: "b", identity: "vos:b.fits", name: "b.fits", choice: "hdu1"))
        mine.view.redshift = 0.1
        theirs.sources.append(.init(id: "c", identity: "vos:c.fits", name: "c.fits", choice: "hdu1"))
        theirs.view.lineLists = ["stellar"]
        let merged = try SpecProjectFile.merge(base: base, mine: mine, theirs: theirs)
        XCTAssertEqual(merged.sources.map(\.id), ["a", "b", "c"], "both kept, this Mac's first")
        XCTAssertEqual(merged.view.redshift, 0.1, "a field one side changed takes that side's")
        XCTAssertEqual(merged.view.lineLists, ["stellar"])

        var mineAgain = base, theirsAgain = base
        mineAgain.view.redshift = 0.2
        theirsAgain.view.redshift = 0.3
        XCTAssertEqual(try SpecProjectFile.merge(base: base, mine: mineAgain, theirs: theirsAgain).view.redshift, 0.3,
                       "both changed it: storage's, the first to reach it")
        var removed = base
        removed.sources = []
        XCTAssertTrue(try SpecProjectFile.merge(base: base, mine: removed, theirs: base).sources.isEmpty, "a removal stands")
    }

    // MARK: - Where projects go

    func testWithoutStorageProjectsAreKeptOnThisMacAndItIsSaid() async throws {
        let store = store()
        XCTAssertEqual(store.storage, .signedOut)
        XCTAssertEqual(store.defaultPlace, .mac)
        XCTAssertNotNil(store.storageUnavailable)
        do {
            try await store.create(project("P"), in: .storage)
            XCTFail("no storage to keep it in")
        } catch {}

        var answer: Bool? = nil
        store.signedIn(remote: FakeStorage(), hasStorage: { answer })
        XCTAssertEqual(store.storage, .checking)
        XCTAssertEqual(store.defaultPlace, .mac, "until the storage is known")
        answer = false
        store.refreshStorage()
        XCTAssertEqual(store.storage, .none)
        XCTAssertTrue(store.storageUnavailable?.contains(String(localized: "no CANFAR storage")) == true || store.storageUnavailable != nil)
        answer = true
        store.refreshStorage()
        XCTAssertEqual(store.storage, .available)
        XCTAssertEqual(store.defaultPlace, .storage, "CANFAR storage first")
        XCTAssertNil(store.storageUnavailable)
        store.signedOut()
        XCTAssertEqual(store.storage, .signedOut)

        try await store.create(project("On the Mac"), in: .mac)
        XCTAssertEqual(store.open?.entry, .init(name: "On_the_Mac", place: .mac), "kept as storage takes a name, here too")
        XCTAssertEqual(store.open?.project.name, "On_the_Mac")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("mac/On_the_Mac/project.json").path))
        XCTAssertEqual(store.entries.map(\.name), ["On_the_Mac"])
        XCTAssertEqual(SpecProjectStore.keptName("a/b"), "a_b")
        XCTAssertNotNil(SpecProjectStore.problem(with: "[ ]"), "nothing left to name it by")
        XCTAssertNotNil(SpecProjectStore.problem(with: "  "))
        do {
            try await store.create(project("On the Mac"), in: .mac)
            XCTFail("one of that name there already")
        } catch {}
    }

    /// What the sync says of the account's storage, as it learns it.
    @Observable @MainActor final class StorageAnswer { var value: Bool? }

    func testProjectsInStorageAreListedOnceTheAccountsStorageIsKnown() async throws {
        // Found live: after a relaunch Open Project listed this Mac's alone —
        // the list was read while the storage was being checked.
        let remote = FakeStorage()
        await remote.put(try SpecProjectFile(project: project("Kept_there"), rev: 1, device: SyncDevice(id: "s", name: "Other")).data(),
                         StorageProjectPlace.path("Kept_there"))
        let answer = StorageAnswer()
        let store = store()
        store.signedIn(remote: remote, hasStorage: { answer.value })
        await store.refresh()
        XCTAssertEqual(store.storage, .checking)
        XCTAssertFalse(store.entries.contains { $0.place == .storage })
        XCTAssertTrue(store.listIsLoading)
        XCTAssertEqual(store.listNote, String(localized: "Checking your CANFAR storage: its projects show here when it answers"),
                       "said where the person chooses, so this Mac's alone do not read as all there are")

        answer.value = true
        for _ in 0..<40 where !store.entries.contains(where: { $0.place == .storage }) { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertEqual(store.storage, .available)
        XCTAssertEqual(store.entries, [.init(name: "Kept_there", place: .storage)], "listed when the answer came")
        XCTAssertNil(store.listNote)
        XCTAssertFalse(store.listIsLoading)

        await remote.setDown(true)
        await store.refresh()
        XCTAssertEqual(store.listNote, String(localized: "Your CANFAR storage cannot be reached: its projects as this Mac last saw them"))
        XCTAssertFalse(store.listIsLoading)
        await remote.setDown(false)
        await store.refresh()
        XCTAssertNil(store.listNote)

        store.signedOut()
        answer.value = false
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(store.storage, .signedOut, "a watch from before signing out does nothing")
    }

    func testAStorageProjectSavesByRevisionAndMergesAnotherMacs() async throws {
        let remote = FakeStorage()
        let store = store()
        store.signedIn(remote: remote, hasStorage: { true })
        try await store.create(project("RV", sources: ["a"]), in: .storage)
        let path = StorageProjectPlace.path("RV")
        XCTAssertEqual(path, "Verbinal-Analysis/RV/project.json")
        let first = try await stored(remote, path)
        XCTAssertEqual(first.rev, 1)

        // Another Mac adds a spectrum: revision 2 in storage.
        var theirs = project("RV", sources: ["a", "c"])
        theirs.view.lineLists = ["nebular"]
        await remote.put(try SpecProjectFile(project: theirs, rev: 2, device: SyncDevice(id: "other", name: "Laptop")).data(), path)
        // This Mac adds another, from revision 1.
        var mine = try XCTUnwrap(store.open?.project)
        mine.sources.append(.init(id: "b", identity: "vos:b.fits", name: "b.fits", choice: "hdu1"))
        await store.save(mine)
        let saved = try await stored(remote, path)
        XCTAssertEqual(saved.rev, 3, "one on from the newest")
        XCTAssertEqual(saved.project.sources.map(\.id), ["a", "b", "c"], "neither Mac's spectrum is lost")
        XCTAssertEqual(saved.project.view.lineLists, ["nebular"])
        XCTAssertEqual(store.open?.rev, 3)
        if case .saved = store.status {} else { XCTFail("\(store.status)") }

        // Offline: kept here, said, and sent with the next save.
        await remote.setDown(true)
        var offline = try XCTUnwrap(store.open?.project)
        offline.view.redshift = 0.5
        await store.save(offline)
        if case .waiting = store.status {} else { XCTFail("\(store.status)") }
        XCTAssertEqual(store.device.cached["storage/RV"]?.unsent, true)
        let unsent = try await stored(remote, path)
        XCTAssertEqual(unsent.project.view.redshift, 0, "not sent")
        let reopened = try await store.open(.init(name: "RV", place: .storage))
        XCTAssertEqual(reopened.view.redshift, 0.5, "opened offline from this Mac's copy")
        await remote.setDown(false)
        await store.save(reopened)
        let sent = try await stored(remote, path)
        XCTAssertEqual(sent.project.view.redshift, 0.5, "sent when back")
        XCTAssertEqual(store.device.cached["storage/RV"]?.unsent, false)
    }

    // MARK: - The viewer and its project

    private func spectrumFile(_ name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data("wavelength [Angstrom],flux\n6500,1\n6600,2\n6700,1\n".utf8).write(to: url)
        return url
    }

    func testTheViewerMakesAProjectSavesItAndOpensItAgain() async throws {
        let a = try spectrumFile("a.csv"), b = try spectrumFile("b.csv")
        let store = store()
        let model = SpecViewerModel(identity: { FileIdentity.key($0) }, projects: store)
        _ = await model.open(a)
        _ = await model.open(b)
        model.display.lineLists = ["nebular"]
        try await model.createProject(named: "Two stars", in: .mac)
        XCTAssertEqual(store.open?.project.sources.map(\.name), ["a.csv", "b.csv"])
        XCTAssertEqual(store.open?.rev, 1)

        model.display.redshift = 0.01
        model.display.xRange = 6550...6650   // a zoom: not what a project keeps
        for _ in 0..<60 where store.open?.rev == 1 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(store.open?.rev, 2, "saved once the edits settled")
        XCTAssertEqual(store.open?.project.view.redshift, 0.01)

        // b.csv is gone from this Mac: kept in the project, said.
        try FileManager.default.removeItem(at: b)
        XCTAssertEqual(store.open?.entry.name, "Two_stars", "kept as storage takes a name")
        model.closeProject()
        XCTAssertTrue(model.sources.isEmpty)
        let missing = try await model.openProject(.init(name: "Two_stars", place: .mac)) { source in
            let url = URL(fileURLWithPath: source.identity)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        XCTAssertEqual(missing.map(\.name), ["b.csv"])
        XCTAssertEqual(model.sources.map { $0.url.lastPathComponent }, ["a.csv"])
        XCTAssertEqual(model.display.redshift, 0.01)
        XCTAssertEqual(model.display.lineLists, ["nebular"])
        XCTAssertEqual(model.projectSnapshot(name: "Two stars", created: Date()).sources.map(\.name), ["a.csv", "b.csv"],
                       "the missing one stays in it")
    }

    /// What the person said of a source is kept with the project and comes
    /// back with it as theirs (plan 59 M4); a project saved before it opens.
    func testWhatThePersonSaidOfASourceIsKeptWithTheProject() async throws {
        let before = #"{"rev": 4, "name": "Old", "created": "2026-10-01T10:00:00Z", "sources": [{"id": "s1", "identity": "vos:a.fits", "name": "a.fits", "choice": "hdu1"}], "view": {"redshift": 0, "lineLists": []}, "runs": []}"#
        let old = try SpecProjectFile(data: Data(before.utf8))
        XCTAssertNil(old.project.sources.first?.facts, "a project saved before plan 59 opens, nothing said")

        let a = try spectrumFile("a.csv")
        let store = store()
        let model = SpecViewerModel(identity: { FileIdentity.key($0) }, projects: store)
        _ = await model.open(a)
        let id = try XCTUnwrap(model.sources.first?.id)
        model.setFacts(SourceFacts(medium: .vacuum, frame: .heliocentric), of: id)
        try await model.createProject(named: "Said", in: .mac)
        XCTAssertEqual(store.open?.project.sources.first?.facts, SourceFacts(medium: .vacuum, frame: .heliocentric))
        let text = String(decoding: try SpecProjectFile(project: try XCTUnwrap(store.open?.project), rev: 1, device: nil).data(), as: UTF8.self)
        XCTAssertTrue(text.contains("\"medium\" : \"vacuum\""), text)

        model.closeProject()
        _ = try await model.openProject(.init(name: "Said", place: .mac)) { URL(fileURLWithPath: $0.identity) }
        XCTAssertEqual(model.sources.first?.facts, SourceFacts(medium: .vacuum, frame: .heliocentric))
        XCTAssertEqual(model.sources.first?.shownFacts.map(\.origin), [.said, .said], "shown as the person's")
        XCTAssertEqual(model.sources.first?.spectrum?.medium, .vacuum, "laid over what is drawn and sent")
    }

    // MARK: - For assistants

    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))

    private func call(_ state: AppState, _ name: String, _ json: String) async throws -> (ok: Bool, body: [String: Any], text: String) {
        let tool = try XCTUnwrap(state.makeAgentTools().first { $0.definition.name == name }, name)
        let result = await tool.invoke(arguments: Data(json.utf8), context: context)
        if case .data(let data) = result {
            return (true, (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:], String(decoding: data, as: UTF8.self))
        }
        return (false, [:], "\(result)")
    }

    private func proposal(_ plan: ProposalPlan) -> PendingProposal {
        PendingProposal(toolName: "create_spec_project", kind: plan.kind, summary: plan.summary, payload: plan.payload,
                        origin: .external(clientID: "t"))
    }

    func testAnAssistantMakesAProjectWhereThePersonCanKeepIt() async throws {
        let state = AppState()
        let tool = CreateSpecProjectTool { await SpecProjectTools.places(await MainActor.run { state.specViewer.projects }) }
        let listed = try await call(state, "list_spec_projects", "{}")
        XCTAssertTrue(listed.ok, listed.text)
        XCTAssertEqual(listed.body["storage"] as? String, "signedOut")
        XCTAssertNotNil(listed.body["storageNote"] as? String, "why it is kept on this Mac, said")

        // Signed out: storage refused with why; no place, this Mac — a file on it.
        do {
            _ = try await tool.plan(.init(name: "P", place: "storage"), context: context)
            XCTFail("no storage to keep it in")
        } catch let ToolFailureReason.invalidArgument(why) {
            XCTAssertTrue(why.contains("mac"), why)
        }
        do {
            _ = try await tool.plan(.init(name: "[ ]", place: nil), context: context)
            XCTFail("nothing left to name it by")
        } catch ToolFailureReason.invalidArgument {}
        let onMac = try await tool.plan(.init(name: " Here ", place: nil), context: context)
        XCTAssertEqual(try JSONDecoder().decode(SpecProjectTools.CreateRequest.self, from: onMac.payload), .init(name: "Here", place: .mac))
        XCTAssertEqual(ChangeCatalog.kind(of: proposal(onMac)), .filesOnMac)
        XCTAssertTrue(onMac.summary.hasPrefix("Create "), "its change reads “created …”: \(onMac.summary)")

        // Signed in with storage: there first, and its kind is adding to storage.
        let remote = FakeStorage()
        state.specViewer.projects.signedIn(remote: remote, hasStorage: { true })
        let inStorage = try await tool.plan(.init(name: "RV \(UUID().uuidString.prefix(6))", place: nil), context: context)
        let request = try JSONDecoder().decode(SpecProjectTools.CreateRequest.self, from: inStorage.payload)
        XCTAssertEqual(request.place, .storage)
        XCTAssertEqual(ChangeCatalog.kind(of: proposal(inStorage)), .addToStorage)
        XCTAssertNotNil(ChangeCatalog.toolRule("create_spec_project", permissions: ChangePermissions()))

        // Applied: written where the person approved, and said.
        _ = await state.specViewer.open(try spectrumFile("a.csv"))
        let applier = try XCTUnwrap(state.makeSpecViewerAppliers(activity: AgentActivityStore(fileName: "test-activity-\(UUID().uuidString).json"))
            .first { $0.kind == "create_spec_project" } as? any ResultReportingApplier)
        let extra = try JSONDecoder().decode(AutoAppliedAck.Extra.self, from: try await applier.applyReturningResult(proposal(inStorage)))
        let path = StorageProjectPlace.path(request.name)
        XCTAssertEqual(extra.note, "Written to your CANFAR storage at \(path)")
        XCTAssertNil(extra.file, "not a file on this Mac")
        let written = try await stored(remote, path)
        XCTAssertEqual(written.project.sources.map(\.name), ["a.csv"])

        let open = try await call(state, "list_spec_projects", "{}")
        let shown = try XCTUnwrap(open.body["open"] as? [String: Any], open.text)
        XCTAssertEqual(shown["name"] as? String, request.name)
        XCTAssertEqual(shown["location"] as? String, path)
        XCTAssertEqual(shown["sources"] as? [String], ["a.csv"])
    }

    func testAnAssistantOpensAndClosesAProjectAsThePersonsMenuDoes() async throws {
        let state = AppState()
        let name = "Aa two \(UUID().uuidString.prefix(6))", kept = SpecProjectStore.keptName(name)
        _ = await state.specViewer.open(try spectrumFile("a.csv"))
        try await state.specViewer.createProject(named: name, in: .mac)
        let closed = try await call(state, "close_spec_project", "{}")
        XCTAssertTrue(closed.ok, closed.text)
        XCTAssertTrue(closed.body["open"] == nil, closed.text)
        XCTAssertTrue(state.specViewer.sources.isEmpty, "its spectra closed with it")
        let again = try await call(state, "close_spec_project", "{}")
        XCTAssertFalse(again.ok, "nothing open to close")

        let missing = try await call(state, "open_spec_project", #"{"name":"no such project"}"#)
        XCTAssertFalse(missing.ok)
        XCTAssertTrue(missing.text.contains(kept), "the ones there are, named: \(missing.text)")

        let opened = try await call(state, "open_spec_project", #"{"name":"\#(name.lowercased())"}"#)
        XCTAssertTrue(opened.ok, opened.text)
        let shown = try XCTUnwrap(opened.body["open"] as? [String: Any], opened.text)
        XCTAssertEqual(shown["name"] as? String, kept, "asked for as named, found as kept")
        XCTAssertEqual(shown["place"] as? String, "mac")
        XCTAssertEqual(shown["sources"] as? [String], ["a.csv"])
        XCTAssertEqual(state.currentMode, .specViewer, "shown where the person can see it")
        state.specViewer.closeProject()
    }

    // MARK: - From this Mac to storage

    func testAProjectMadeSignedOutIsCopiedToStorageAndItsMacCopyRemovedOnlyThen() async throws {
        let remote = FakeStorage()
        let store = store()
        let model = SpecViewerModel(identity: { FileIdentity.key($0) }, projects: store)
        _ = await model.open(try spectrumFile("a.csv"))
        try await model.createProject(named: "Signed_out", in: .mac)
        XCTAssertFalse(store.canCopyToStorage, "no storage yet")
        do {
            try await store.removeFromMac("Signed_out")
            XCTFail("its only copy")
        } catch {}

        store.signedIn(remote: remote, hasStorage: { true })
        await store.refresh()
        XCTAssertTrue(store.canCopyToStorage)
        model.display.redshift = 0.02   // shown, not saved yet: the copy is as shown
        try await model.copyProjectToStorage("Signed_out")
        XCTAssertEqual(store.open?.entry, .init(name: "Signed_out", place: .storage), "opened from storage")
        let copied = try await stored(remote, StorageProjectPlace.path("Signed_out"))
        XCTAssertEqual(copied.project.view.redshift, 0.02)
        XCTAssertEqual(copied.project.sources.map(\.name), ["a.csv"])
        XCTAssertEqual(store.macCopyOfOpen, .init(name: "Signed_out", place: .mac), "the Mac's copy stays, offered for removal")
        XCTAssertFalse(store.canCopyToStorage)
        do {
            try await model.copyProjectToStorage("Signed_out")
            XCTFail("storage has it already")
        } catch {}

        try await store.removeFromMac("Signed_out")
        XCTAssertNil(store.macCopyOfOpen)
        XCTAssertEqual(store.entries, [.init(name: "Signed_out", place: .storage)])
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("mac/Signed_out").path))
    }

    func testAProjectNamedBeforeNamesWereKeptAsStorageTakesThemGoesThereUnderItsKeptName() async throws {
        // As "NGC 6720 North" was, on this Mac: storage answered its name 500.
        let mac = MacProjectPlace(root: folder.appendingPathComponent("mac"))
        try await mac.write(try SpecProjectFile(project: project("NGC 6720 North"), rev: 3, device: SyncDevice(id: "old", name: "Old Mac")).data(), "NGC 6720 North")
        let remote = FakeStorage()
        let store = store()
        store.signedIn(remote: remote, hasStorage: { true })
        await store.refresh()
        _ = try await store.open(.init(name: "NGC 6720 North", place: .mac))
        XCTAssertTrue(store.canCopyToStorage)

        try await store.copyToStorage("NGC 6720 North")
        let copied = try await stored(remote, StorageProjectPlace.path("NGC_6720_North"))
        XCTAssertEqual(copied.project.name, "NGC_6720_North")
        XCTAssertEqual(copied.project.sources.map(\.name), ["a.fits"])
        XCTAssertEqual(store.open?.entry, .init(name: "NGC_6720_North", place: .storage), "opened from storage, as kept")
        XCTAssertEqual(store.macCopyOfOpen, .init(name: "NGC 6720 North", place: .mac), "its copy on this Mac, found by its kept name")
        XCTAssertFalse(store.canCopyToStorage)

        try await store.removeFromMac("NGC 6720 North")
        XCTAssertNil(store.macCopyOfOpen)
        XCTAssertEqual(store.entries, [.init(name: "NGC_6720_North", place: .storage)])
    }

    func testAProjectMadeApartUnderANameLikeAnothersIsNeverTakenForItsCopy() async throws {
        // As found live: "NGC 6720 North", with its runs, on this Mac; a new
        // "NGC_6720_North" in storage was offered as its copy, to remove.
        var old = project("NGC 6720 North")
        old.created = Date(timeIntervalSince1970: 1_790_000_000)
        let mac = MacProjectPlace(root: folder.appendingPathComponent("mac"))
        try await mac.write(try SpecProjectFile(project: old, rev: 4, device: SyncDevice(id: "m", name: "Mac")).data(), "NGC 6720 North")
        let remote = FakeStorage()
        var apart = project("NGC_6720_North")
        apart.created = Date(timeIntervalSince1970: 1_800_000_000)
        await remote.put(try SpecProjectFile(project: apart, rev: 1, device: SyncDevice(id: "s", name: "Other")).data(),
                         StorageProjectPlace.path("NGC_6720_North"))
        let store = store()
        store.signedIn(remote: remote, hasStorage: { true })
        await store.refresh()

        try await store.open(.init(name: "NGC_6720_North", place: .storage))
        XCTAssertNil(store.macCopyOfOpen, "made apart: not its copy, whatever the name")
        do {
            try await store.removeFromMac("NGC 6720 North")
            XCTFail("not a copy of the one in storage")
        } catch {
            XCTAssertTrue(Problem(error).message.contains("Nothing was removed"), Problem(error).message)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("mac/NGC 6720 North/project.json").path))
        store.close()

        // One name, one project: a new one takes a name in neither place.
        do {
            try await store.create(project("NGC 6720 North"), in: .storage)
            XCTFail("storage has “NGC_6720_North”")
        } catch {
            XCTAssertTrue(Problem(error).message.contains("one name, one project"), Problem(error).message)
        }
        do {
            try await store.create(project("ngc_6720_north"), in: .mac)
            XCTFail("in storage already, in any case")
        } catch {}
        let model = SpecViewerModel(identity: { FileIdentity.key($0) }, projects: store)
        let opened = await model.open(try spectrumFile("ring.csv"))
        let source = try XCTUnwrap(opened)
        let made = try await model.projectForRun(of: source)
        XCTAssertEqual(made?.name, "ring", "named after its file")
        model.projects.close()
        XCTAssertEqual(SpecViewerModel.runProjectName("NGC 6720 North", taken: store.entries.map { SpecProjectStore.keptName($0.name) }),
                       "NGC_6720_North_2", "taken in either place")
    }

    /// Seen live, 2026-11-10: a run's project went to this Mac because the
    /// storage's answer was still to come, while the run itself worked on
    /// CANFAR. It waits for the answer a little, and goes to storage.
    func testARunsProjectWaitsForTheStorageAnswerAndGoesThere() async throws {
        let answer = StorageAnswer()
        let store = store()
        store.signedIn(remote: FakeStorage(), hasStorage: { answer.value })
        let model = SpecViewerModel(identity: { FileIdentity.key($0) }, projects: store)
        let opened = await model.open(try spectrumFile("epoch.csv"))
        let source = try XCTUnwrap(opened)
        XCTAssertEqual(store.storage, .checking)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            answer.value = true
        }
        let made = try await model.projectForRun(of: source)
        XCTAssertEqual(made?.place, .storage, "storage first, once it answered")
        store.close()

        // No answer within the wait: this Mac, as before, said by its badge.
        let silent = self.store()
        silent.signedIn(remote: FakeStorage(), hasStorage: { nil })
        let started = ContinuousClock.now
        await silent.storageAnswer(within: .milliseconds(400))
        XCTAssertGreaterThanOrEqual(ContinuousClock.now - started, .milliseconds(400))
        XCTAssertEqual(silent.defaultPlace, .mac)
    }

    func testAnAssistantsCopyAddsToStorageAndItsRemovalWaitsAsARemoval() async throws {
        let state = AppState()
        let remote = FakeStorage()
        let places: @Sendable () async -> SpecProjectTools.Places = {
            await SpecProjectTools.places(await MainActor.run { state.specViewer.projects })
        }
        let copy = CopySpecProjectToStorageTool(places: places), remove = RemoveSpecProjectFromMacTool(places: places)
        let name = "Copied \(UUID().uuidString.prefix(6))", kept = SpecProjectStore.keptName(name)
        try await state.specViewer.createProject(named: name, in: .mac)
        do {
            _ = try await copy.plan(.init(name: name), context: context)
            XCTFail("signed out: no storage")
        } catch ToolFailureReason.invalidArgument {}
        do {
            _ = try await remove.plan(.init(name: name), context: context)
            XCTFail("its only copy")
        } catch ToolFailureReason.invalidArgument {}

        state.specViewer.projects.signedIn(remote: remote, hasStorage: { true })
        let plan = try await copy.plan(.init(name: name.uppercased()), context: context)
        XCTAssertEqual(try JSONDecoder().decode(SpecProjectTools.NameRequest.self, from: plan.payload).name, kept, "named as it is kept")
        XCTAssertEqual(ChangeCatalog.kind(ofTool: "copy_spec_project_to_storage"), .addToStorage)
        XCTAssertEqual(ChangeCatalog.kind(ofTool: "remove_spec_project_from_mac"), .removeFilesOnMac)
        XCTAssertTrue(ChangeKind.removeFilesOnMac.isDestructive, "it waits unless the person allows removals")

        let appliers = state.makeSpecViewerAppliers(activity: AgentActivityStore(fileName: "test-activity-\(UUID().uuidString).json"))
        func apply(_ plan: ProposalPlan) async throws -> AutoAppliedAck.Extra {
            let applier = try XCTUnwrap(appliers.first { $0.kind == plan.kind } as? any ResultReportingApplier, plan.kind)
            let proposal = PendingProposal(toolName: plan.kind, kind: plan.kind, summary: plan.summary, payload: plan.payload,
                                           origin: .external(clientID: "t"))
            return try JSONDecoder().decode(AutoAppliedAck.Extra.self, from: try await applier.applyReturningResult(proposal))
        }
        let copied = try await apply(plan)
        XCTAssertTrue(copied.note?.contains(StorageProjectPlace.path(kept)) == true, copied.note ?? "")
        let written = await remote.file(StorageProjectPlace.path(kept))
        XCTAssertNotNil(written)
        let removal = try await remove.plan(.init(name: name), context: context)
        _ = try await apply(removal)
        let left = await SpecProjectTools.places(state.specViewer.projects)
        XCTAssertFalse(left.has(kept, .mac))
        XCTAssertTrue(left.has(kept, .storage))
        state.specViewer.closeProject()
    }
}

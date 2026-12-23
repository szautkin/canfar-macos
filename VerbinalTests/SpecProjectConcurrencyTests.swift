// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// What happens to a project while something else is still on its way: two
/// saves, a second open, another account, another device at the same revision.
@MainActor
final class SpecProjectConcurrencyTests: XCTestCase {
    typealias FakeStorage = SpecProjectTests.FakeStorage

    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("spec-concurrency-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func store(_ remote: FakeStorage? = nil, account: String? = nil) -> SpecProjectStore {
        let store = SpecProjectStore(mac: MacProjectPlace(root: folder.appendingPathComponent("mac")), persistence: nil)
        if let remote { store.signedIn(remote: remote, account: account, hasStorage: { true }) }
        return store
    }

    private func project(_ name: String) -> SpecProject {
        SpecProject(title: name, created: Date(timeIntervalSince1970: 1_800_000_000))
    }

    private func stored(_ remote: FakeStorage, _ name: String) async throws -> SpecProjectFile {
        let data = await remote.file(StorageProjectPlace.path(name))
        return try SpecProjectFile(data: try XCTUnwrap(data))
    }

    private func spectrum(_ name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data("wavelength [Angstrom],flux\n6500,1\n6600,2\n6700,1\n".utf8).write(to: url)
        return url
    }

    private func session(_ store: SpecProjectStore) -> SpecProjectSession {
        RemoteAnalysisModel(workspace: SpecViewerModel(identity: { FileIdentity.key($0) }), projects: store).session
    }

    /// The write itself, not only the save asked for: before it, a second save's edits go with the first's.
    private func untilAWriteIsUnderWay(_ remote: FakeStorage) async {
        while await remote.writesHeld == 0 { await Task.yield() }
    }

    // MARK: - The store

    func testTwoSavesAtOnceWriteOneAfterTheOtherAndKeepBoth() async throws {
        let remote = FakeStorage()
        let store = store(remote)
        try await store.create(project("P"), in: .storage)
        await remote.holdWrites()
        var titled = try XCTUnwrap(store.open?.project)
        titled.title = "Renamed"
        let first = Task { await store.save(titled) }
        await untilAWriteIsUnderWay(remote)
        var noted = try XCTUnwrap(store.open?.project)
        noted.notes = "seen"
        let edited = noted
        let second = Task { await store.save(edited) }
        while store.open?.project.notes != "seen" { await Task.yield() }
        await remote.releaseWrites()
        await first.value
        XCTAssertEqual(store.open?.project.notes, "seen", "what was typed meanwhile stays on screen")
        await second.value
        let file = try await stored(remote, "P")
        XCTAssertEqual([file.project.title, file.project.notes], ["Renamed", "seen"])
        XCTAssertEqual(file.rev, 3, "each save one revision on")
        XCTAssertEqual(store.open?.rev, 3)
    }

    /// An edit taken back while the save that made it is on its way is taken back in storage too: the second
    /// save is merged from what the first wrote, not from what was there before either. Open, or left.
    func testAnEditTakenBackWhileItsSaveIsOnItsWayStaysTakenBack() async throws {
        for leaves in [false, true] {
            let remote = FakeStorage()
            let store = store(remote)
            try await store.create(project("P"), in: .storage)
            await remote.holdWrites()
            let before = try XCTUnwrap(store.open?.project)
            var noted = before
            noted.notes = "typed"
            let edited = noted
            let first = Task { await store.save(edited) }
            await untilAWriteIsUnderWay(remote)
            let second = Task { await store.save(before) }
            while store.open?.project.notes != before.notes { await Task.yield() }
            if leaves { store.close() }
            await remote.releaseWrites()
            await first.value
            await second.value
            let file = try await stored(remote, "P")
            XCTAssertEqual(file.project.notes, before.notes, leaves ? "left" : "open")
            XCTAssertEqual(file.rev, 3, leaves ? "left" : "open")
        }
    }

    /// Another Mac's edit, merged by a save while this one is edited on: the save after keeps all three.
    func testAnotherMacsEditMergedDuringASaveStaysWhileThisOneIsEditedOn() async throws {
        let remote = FakeStorage()
        let store = store(remote)
        try await store.create(project("P"), in: .storage)
        var theirs = try await stored(remote, "P")
        theirs.project.notes = "from the other Mac"
        theirs.rev += 1
        theirs.device = "another"
        await remote.put(try theirs.data(), StorageProjectPlace.path("P"))
        await remote.holdWrites()
        var mine = try XCTUnwrap(store.open?.project)
        mine.view.redshift = 0.5
        let moved = mine
        let first = Task { await store.save(moved) }
        await untilAWriteIsUnderWay(remote)
        mine.title = "Renamed"
        let titled = mine
        let second = Task { await store.save(titled) }
        while store.open?.project.title != "Renamed" { await Task.yield() }
        await remote.releaseWrites()
        await first.value
        await second.value
        let file = try await stored(remote, "P")
        XCTAssertEqual([file.project.title, file.project.notes], ["Renamed", "from the other Mac"])
        XCTAssertEqual(file.project.view.redshift, 0.5)
    }

    /// A file in storage that cannot be read does not pass when storage answers: it is a failure, not a wait,
    /// and what was edited here is kept.
    func testASaveOverAFileThatCannotBeReadFailsAndKeepsTheEdits() async throws {
        for unreadable in ["no project", #"{"format":0,"title":"P","created":"2026-11-13T10:00:00Z"}"#] {
            let remote = FakeStorage()
            let store = store(remote)
            try await store.create(project("P"), in: .storage)
            await remote.put(Data(unreadable.utf8), StorageProjectPlace.path("P"))
            var noted = try XCTUnwrap(store.open?.project)
            noted.notes = "typed"
            await store.save(noted)
            guard case .failed = store.status else { return XCTFail("\(store.status), \(unreadable)") }
            XCTAssertEqual(store.device.cached["storage/P"]?.unsent, true, unreadable)
            let there = await remote.file(StorageProjectPlace.path("P"))
            XCTAssertEqual(there, Data(unreadable.utf8))
        }
    }

    /// Of two projects opened one after the other, the last asked for is the one open, though read first.
    func testTheLastProjectAskedForIsTheOneOpen() async throws {
        let remote = FakeStorage()
        let store = store(remote)
        try await store.create(project("Slow"), in: .storage)
        try await store.create(project("Quick"), in: .storage)
        await remote.holdRead(of: StorageProjectPlace.path("Slow"))
        let slow = Task { try await store.open(.init(name: "Slow", place: .storage)) }
        while await !remote.isReadHeld { await Task.yield() }
        try await store.open(.init(name: "Quick", place: .storage))
        await remote.releaseRead()
        do {
            _ = try await slow.value
            XCTFail("the first opening went on")
        } catch {
            XCTAssertTrue(error is ProjectOpenSuperseded, "\(error)")
        }
        XCTAssertEqual(store.open?.entry.name, "Quick")
    }

    /// What is settled before a project is left has landed, whoever asked for the save.
    func testSettlingWaitsForASaveOnItsWay() async throws {
        let remote = FakeStorage()
        let store = store(remote)
        let session = session(store)
        try await store.create(project("P"), in: .storage)
        await remote.setWriteDelay(.milliseconds(80))
        var noted = try XCTUnwrap(store.open?.project)
        noted.notes = "typed"
        let edited = noted
        let save = Task { await store.save(edited) }
        while store.open?.project.notes != "typed" { await Task.yield() }
        await session.settleWrites()
        let file = try await stored(remote, "P")
        XCTAssertEqual(file.project.notes, "typed")
        await save.value
    }

    func testAnotherDevicesWriteOfTheSameRevisionIsMerged() async throws {
        let remote = FakeStorage()
        let store = store(remote)
        try await store.create(project("P"), in: .storage)
        var theirs = try await stored(remote, "P")
        theirs.project.notes = "from the other Mac"
        theirs.device = "another"
        await remote.put(try theirs.data(), StorageProjectPlace.path("P"))
        var mine = try XCTUnwrap(store.open?.project)
        mine.view.redshift = 0.5
        await store.save(mine)
        let file = try await stored(remote, "P")
        XCTAssertEqual(file.project.notes, "from the other Mac")
        XCTAssertEqual(file.project.view.redshift, 0.5)
    }

    func testAFileANewerVerbinalWroteIsSaidNotOpenedFromTheCopy() async throws {
        let remote = FakeStorage()
        let store = store(remote)
        try await store.create(project("P"), in: .storage)
        await remote.put(Data(#"{"format": 99, "rev": 2}"#.utf8), StorageProjectPlace.path("P"))
        do {
            try await store.open(.init(name: "P", place: .storage))
            XCTFail("opened")
        } catch {
            XCTAssertTrue(error is SpecProjectFile.Newer, "\(error)")
        }
    }

    func testAProjectNotCachedAndOutOfReachSaysWhy() async throws {
        let remote = FakeStorage()
        let store = store(remote)
        await remote.setDown(true)
        do {
            try await store.open(.init(name: "Elsewhere", place: .storage))
            XCTFail("opened")
        } catch {
            XCTAssertTrue(error is URLError, "\(error)")
        }
        XCTAssertEqual(store.status, .idle)
    }

    func testAnotherAccountSeesAndSendsNoneOfTheFirstsProjects() async throws {
        let first = FakeStorage(), second = FakeStorage()
        let store = store(first, account: "alice")
        try await store.create(project("P"), in: .storage)
        await first.setDown(true)
        var edited = try XCTUnwrap(store.open?.project)
        edited.notes = "alice's, not yet sent"
        await store.save(edited)

        store.signedOut()
        store.signedIn(remote: second, account: "bob", hasStorage: { true })
        XCTAssertNil(store.open, "hers is closed")
        XCTAssertTrue(store.device.cached.isEmpty)
        await second.setDown(true)
        await store.refresh()
        XCTAssertEqual(store.entries, [])

        store.signedOut()
        await first.setDown(false)
        store.signedIn(remote: first, account: "alice", hasStorage: { true })
        try await store.open(.init(name: "P", place: .storage))
        let file = try await stored(first, "P")
        XCTAssertEqual(file.project.notes, "alice's, not yet sent", "kept for her, and sent")
        let others = await second.paths()
        XCTAssertEqual(others, [])
    }

    func testACopyOfAProjectDeletedElsewhereGoesWhenStorageIsListed() async throws {
        let remote = FakeStorage()
        let store = store(remote)
        try await store.create(project("P"), in: .storage)
        store.close()
        await remote.remove(prefix: StorageProjectPlace.folder + "/P")
        await store.refresh()
        XCTAssertTrue(store.device.cached.isEmpty)
    }

    func testAFoldersTimeIsSpeltTheSameEverywhere() {
        XCTAssertEqual(SpecProjectStore.stamp(Date(timeIntervalSince1970: 1_800_003_605)), "20270115-090005")
    }

    func testTheFilesOfAProjectReachedThroughALinkKeepTheirPaths() throws {
        let real = folder.appendingPathComponent("real")
        let project = real.appendingPathComponent("P/products")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: project.appendingPathComponent("a.ecsv"))
        try Data("{}".utf8).write(to: real.appendingPathComponent("P/project.json"))
        let link = folder.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let store = SpecProjectStore(mac: MacProjectPlace(root: link), persistence: nil)
        XCTAssertEqual(store.macFiles(of: "P"), ["products/a.ecsv"])
    }

    // MARK: - The session

    /// A save merged another Mac's source into the project, the viewer did not
    /// hold it, and the save after took it out of the project again.
    func testASourceAddedOnAnotherMacStaysThroughTheNextSaves() async throws {
        let remote = FakeStorage()
        let store = store(remote)
        let session = session(store)
        _ = await session.workspace.open(try spectrum("a.csv"))
        try await session.createProject(named: "P", in: .storage, adding: true)
        var theirs = try await stored(remote, "P")
        theirs.project.sources.append(.init(id: "theirs", identity: "vos:home/b.csv", name: "b.csv", choice: ""))
        theirs.rev += 1
        theirs.device = "another"
        await remote.put(try theirs.data(), StorageProjectPlace.path("P"))

        for notes in ["one", "two", "three"] { await session.setProjectNotes(notes) }
        var file = try await stored(remote, "P")
        XCTAssertEqual(file.project.notes, "three")
        XCTAssertEqual(file.project.sources.map(\.name), ["a.csv", "b.csv"])
        XCTAssertEqual(session.projectMissing.map(\.id), ["theirs"], "listed, not opened here")

        // Taken out here, it goes; and what this Mac takes out does not come back.
        session.removeMissing(try XCTUnwrap(session.projectMissing.first))
        XCTAssertNotNil(session.removeFromProject(try XCTUnwrap(session.workspace.sources.first?.id)))
        await session.saveSettling()
        await session.setProjectNotes("four")
        file = try await stored(remote, "P")
        XCTAssertEqual(file.project.sources, [])
    }

    func testAProjectOpenedWhileAnotherIsStillReadingTakesNoneOfItsFiles() async throws {
        let store = store()
        let session = session(store)
        let a = try spectrum("a.csv"), b = try spectrum("b.csv")
        for (name, file) in [("A", a), ("B", b)] {
            _ = await session.workspace.open(file)
            try await session.createProject(named: name, in: .mac, adding: true)
            await session.leaveProject()
        }
        var waiting: CheckedContinuation<URL?, Never>?
        let first = Task {
            try await session.openProject(.init(name: "A", place: .mac)) { _ in
                await withCheckedContinuation { waiting = $0 }
            }
        }
        while waiting == nil { await Task.yield() }
        try await session.openProject(.init(name: "B", place: .mac)) { _ in b }
        waiting?.resume(returning: a)
        do {
            _ = try await first.value
            XCTFail("the first opening went on")
        } catch {
            XCTAssertTrue(error is ProjectOpenSuperseded, "\(error)")
        }
        XCTAssertEqual(session.workspace.sources.map(\.url.lastPathComponent), ["b.csv"])
        XCTAssertFalse(session.loadingProject)
        XCTAssertEqual(store.open?.entry.name, "B")
    }

    /// A project with two files, closed: each file's reading waits for the test.
    private func twoFileProject(_ session: SpecProjectSession) async throws -> (a: URL, b: URL) {
        let a = try spectrum("a.csv"), b = try spectrum("b.csv")
        for file in [a, b] { _ = await session.workspace.open(file) }
        try await session.createProject(named: "Two", in: .mac, adding: true)
        await session.leaveProject()
        return (a, b)
    }

    /// What is still to be read is listed, and only that; an opening another took the place of leaves its list alone.
    func testOnlyWhatIsNotReadYetIsListedAsOpening() async throws {
        let session = session(store())
        let (a, b) = try await twoFileProject(session)
        var asked: [String] = []
        var waiting: CheckedContinuation<URL?, Never>?
        func opening() -> Task<Void, Error> {
            Task {
                _ = try await session.openProject(.init(name: "Two", place: .mac)) { source in
                    asked.append(source.name)
                    if source.name == "a.csv" { return a }
                    return await withCheckedContinuation { waiting = $0 }
                }
            }
        }
        let first = opening()
        while waiting == nil { await Task.yield() }
        XCTAssertEqual(session.projectOpening.map(\.name), ["b.csv"])
        let earlier = waiting
        waiting = nil
        let second = opening()
        while waiting == nil { await Task.yield() }
        earlier?.resume(returning: b)
        do {
            try await first.value
            XCTFail("the first opening went on")
        } catch {
            XCTAssertTrue(error is ProjectOpenSuperseded, "\(error)")
        }
        XCTAssertEqual(session.projectOpening.map(\.name), ["b.csv"], "the second still waits for it")
        waiting?.resume(returning: b)
        try await second.value
        XCTAssertEqual(session.projectOpening, [])
        XCTAssertEqual(asked, ["a.csv", "b.csv", "a.csv", "b.csv"])
        XCTAssertEqual(session.workspace.sources.map(\.url.lastPathComponent), ["a.csv", "b.csv"])
    }

    /// Closed while a file of it is being read, a project leaves that file out of what is open after.
    func testAFileReadForAProjectClosedMeanwhileIsNotLeftOpen() async throws {
        let store = store()
        let session = session(store)
        let slow = folder.appendingPathComponent("slow.csv")
        let rows = (0..<60_000).map { "\(4000 + Double($0) * 0.01),1.5" }.joined(separator: "\n")
        try Data("wavelength [Angstrom],flux\n\(rows)\n".utf8).write(to: slow)
        _ = await session.workspace.open(slow)
        try await session.createProject(named: "S", in: .mac, adding: true)
        await session.leaveProject()
        let opening = Task { try await session.openProject(.init(name: "S", place: .mac)) { _ in slow } }
        while !session.workspace.document.state.isOpening { await Task.yield() }
        session.closeProject()
        do {
            _ = try await opening.value
            XCTFail("the opening went on")
        } catch {
            XCTAssertTrue(error is ProjectOpenSuperseded, "\(error)")
        }
        XCTAssertTrue(session.workspace.isEmpty)
    }

    /// A source whose file is not found, removed as soon as its project is open, does not come back as another Mac's.
    func testAMissingSourceRemovedAtOnceDoesNotComeBack() async throws {
        let store = store()
        let session = session(store)
        let (_, b) = try await twoFileProject(session)
        let missing = try await session.openProject(.init(name: "Two", place: .mac)) { $0.name == "a.csv" ? nil : b }
        session.removeMissing(try XCTUnwrap(missing.first))
        await session.saveSettling()
        XCTAssertEqual(store.open?.project.sources.map(\.name), ["b.csv"])
        XCTAssertEqual(session.projectMissing, [])
    }

    /// Saved while its files are still being read, a project keeps those not read yet.
    func testAProjectSavedWhileItIsStillReadingKeepsItsSources() async throws {
        let store = store()
        let session = session(store)
        let a = try spectrum("a.csv")
        _ = await session.workspace.open(a)
        try await session.createProject(named: "A", in: .mac, adding: true)
        await session.leaveProject()
        var waiting: CheckedContinuation<URL?, Never>?
        let opening = Task {
            try await session.openProject(.init(name: "A", place: .mac)) { _ in
                await withCheckedContinuation { waiting = $0 }
            }
        }
        while waiting == nil { await Task.yield() }
        await session.saveSettling()
        XCTAssertEqual(store.open?.project.sources.map(\.name), ["a.csv"])
        waiting?.resume(returning: a)
        _ = try await opening.value
        XCTAssertEqual(session.workspace.sources.map(\.url.lastPathComponent), ["a.csv"])
        XCTAssertFalse(session.loadingProject)
    }

    func testAProjectMadeWhileAnotherIsStillReadingTakesNoneOfItsFiles() async throws {
        let store = store()
        let session = session(store)
        let a = try spectrum("a.csv")
        _ = await session.workspace.open(a)
        try await session.createProject(named: "A", in: .mac, adding: true)
        await session.leaveProject()
        var waiting: CheckedContinuation<URL?, Never>?
        let first = Task {
            try await session.openProject(.init(name: "A", place: .mac)) { _ in
                await withCheckedContinuation { waiting = $0 }
            }
        }
        while waiting == nil { await Task.yield() }
        try await session.createProject(named: "B", in: .mac, adding: false)
        XCTAssertEqual(session.projectOpening, [], "nothing of A is waited for in B")
        waiting?.resume(returning: a)
        do {
            _ = try await first.value
            XCTFail("the opening went on")
        } catch {
            XCTAssertTrue(error is ProjectOpenSuperseded, "\(error)")
        }
        XCTAssertTrue(session.workspace.isEmpty)
        XCTAssertEqual(session.projectOpening, [])
        XCTAssertEqual(store.open?.entry.name, "B")
    }

    func testUndoPutsASourceBackOnlyIntoItsOwnProjectAndRedoTakesItAgain() async throws {
        let store = store()
        let session = session(store)
        _ = await session.workspace.open(try spectrum("a.csv"))
        try await session.createProject(named: "A", in: .mac, adding: true)
        let id = try XCTUnwrap(session.workspace.sources.first?.id)
        let undo = UndoManager()
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        SpecProjectListActions(session: session, undo: undo).remove(id)
        undo.endUndoGrouping()
        XCTAssertTrue(session.workspace.isEmpty)
        undo.undo()
        for _ in 0..<500 where session.workspace.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(session.workspace.sources.map(\.id), [id])
        XCTAssertTrue(undo.canRedo)
        undo.redo()
        XCTAssertTrue(session.workspace.isEmpty)

        let removed = SpecProjectSession.Removed(entry: .init(id: "x", identity: "x", name: "a.csv", choice: ""),
                                                 url: try spectrum("a.csv"), projectID: try XCTUnwrap(store.open?.project.id))
        try await session.createProject(named: "B", in: .mac, adding: false)
        await session.restore(removed)
        XCTAssertTrue(session.workspace.isEmpty, "A's source never goes into B")
    }

    func testNotesShownAreNotNotesTyped() async throws {
        let store = store()
        let session = session(store)
        try await session.createProject(named: "A", in: .mac, adding: false)
        let entry = try XCTUnwrap(store.open?.entry)
        session.typeNotes("", of: entry)
        XCTAssertNil(session.typedNotes)
        await session.setProjectNotes("said elsewhere")
        await session.saveTypedNotes()
        XCTAssertEqual(store.open?.project.notes, "said elsewhere")
    }

    func testNotesJustTypedGoWithTheCopyToStorage() async throws {
        let remote = FakeStorage()
        let store = store(remote)
        let session = session(store)
        try await session.createProject(named: "A", in: .mac, adding: false)
        session.typeNotes("typed just now", of: store.open?.entry)
        try await session.copyProjectToStorage("A")
        let file = try await stored(remote, "A")
        XCTAssertEqual(file.project.notes, "typed just now")
    }

    /// Its files take minutes to go: the copy wrote the project as it was at the start, and opened that.
    func testWhatIsDoneWhileAProjectIsCopiedGoesWithTheCopy() async throws {
        let remote = FakeStorage()
        let store = store(remote)
        let session = session(store)
        try await session.createProject(named: "A", in: .mac, adding: false)
        try await store.macPlace.writeFile(Data("first".utf8), "runs/r1/run.json", of: "A")
        let inStorage = "\(StorageProjectPlace.folder)/A/runs"

        await remote.holdWrites()
        let copy = Task { try await session.copyProjectToStorage("A") }
        try await eventually("its first file on its way") { await remote.writesHeld == 1 }
        await session.setProjectNotes("while its files went")
        try await store.macPlace.writeFile(Data("second".utf8), "runs/r2/run.json", of: "A")
        await remote.releaseHeld()
        try await eventually("the file written since, on its way") {
            let first = await remote.file("\(inStorage)/r1/run.json"), held = await remote.writesHeld
            return first != nil && held == 1
        }
        await remote.releaseHeld()
        try await eventually("project.json on its way") {
            let second = await remote.file("\(inStorage)/r2/run.json"), held = await remote.writesHeld
            return second != nil && held == 1
        }
        XCTAssertEqual(store.open?.entry, .init(name: "A", place: .mac), "open from this Mac until the copy is whole")
        await session.setProjectNotes("while project.json went")
        await remote.releaseHeld()
        try await eventually("the copy with the first note, and the save of the second on its way") {
            await remote.writesHeld == 1
        }
        let first = try await stored(remote, "A")
        XCTAssertEqual(first.project.notes, "while its files went")
        await remote.releaseWrites()
        try await copy.value

        XCTAssertEqual(store.open?.entry, .init(name: "A", place: .storage))
        XCTAssertEqual(store.open?.project.notes, "while project.json went")
        let last = try await stored(remote, "A")
        XCTAssertEqual(last.project.notes, "while project.json went")
    }
}

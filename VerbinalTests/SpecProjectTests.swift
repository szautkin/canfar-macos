// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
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
        /// How long a write takes: storage's take seconds.
        var writeDelay: Duration = .zero
        /// Every path read, in order.
        private(set) var reads: [String] = []
        func setDown(_ value: Bool) { down = value }
        func setWriteDelay(_ value: Duration) { writeDelay = value }
        /// Writes wait here until released, so a test acts while one is under way.
        private var holding = false
        private var held: [CheckedContinuation<Void, Never>] = []
        var writesHeld: Int { held.count }
        func holdWrites() { holding = true }
        func releaseWrites() {
            holding = false
            for write in held { write.resume() }
            held = []
        }
        /// Those waiting go; the next one waits.
        func releaseHeld() {
            let now = held
            held = []
            for write in now { write.resume() }
        }
        /// The next read of `path` waits here until released.
        private var slowPath: String?
        private var slowRead: CheckedContinuation<Void, Never>?
        var isReadHeld: Bool { slowRead != nil }
        func holdRead(of path: String) { slowPath = path }
        func releaseRead() {
            slowRead?.resume()
            slowRead = nil
        }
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
            reads.append(path)
            if path == slowPath {
                slowPath = nil
                await withCheckedContinuation { slowRead = $0 }
            }
            guard let data = files[path] else { throw NetworkError.httpError(404, "") }
            return data
        }
        func write(_ data: Data, to path: String) async throws {
            // Down when it ends, as a write cut off on the way.
            if writeDelay > .zero { try await Task.sleep(for: writeDelay) }
            if holding { await withCheckedContinuation { held.append($0) } }
            if down { throw URLError(.notConnectedToInternet) }
            files[path] = data
        }
        func isPublic(_ folder: String) async throws -> Bool { false }
        func hasHome() async throws -> Bool { true }
        func delete(_ path: String) async throws {
            if down { throw URLError(.notConnectedToInternet) }
            remove(prefix: path)
        }
        /// Removes `prefix` and all it holds, as another device would.
        func remove(prefix: String) { files = files.filter { $0.key != prefix && !$0.key.hasPrefix(prefix + "/") } }
        func paths() -> [String] { files.keys.sorted() }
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
        SpecProject(title: name, created: Date(timeIntervalSince1970: 1_800_000_000),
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

    // MARK: - Format 2 (plan 67 3.2)

    private func json(_ file: SpecProjectFile) throws -> [String: JSONValue] {
        try JSONDecoder().decode([String: JSONValue].self, from: try file.data())
    }

    /// Written as format 2: an id that never changes, the person's title and
    /// notes; its references as items any app reads; Spec Viewer's own in
    /// `apps.spec` — and read back the same.
    func testTheFileIsFormat2WithItemsAndSpecViewersOwnSection() throws {
        var p = project("IRAS 16293-2422 CO outflow", sources: ["a"])
        p.notes = "The CO 2–1 line: its moments and its fits."
        p.sources[0].kind = .image
        let file = SpecProjectFile(project: p, rev: 1, device: nil)
        let object = try json(file)
        XCTAssertEqual(object["format"], .int(2))
        XCTAssertEqual(object["title"], .string("IRAS 16293-2422 CO outflow"))
        XCTAssertEqual(object["notes"], .string("The CO 2–1 line: its moments and its fits."))
        XCTAssertEqual(object["id"], .string(p.id))
        XCTAssertNil(object["sources"], "references are items now")
        guard case .array(let items)? = object["items"], case .object(let item)? = items.first else { return XCTFail("\(object)") }
        XCTAssertEqual(item["app"], .string("spec"))
        XCTAssertEqual(item["kind"], .string("image"))
        XCTAssertEqual(item["identity"], .string("vos:spectra/a.fits"))
        guard case .object(let apps)? = object["apps"], case .object(let spec)? = apps["spec"] else { return XCTFail("\(object)") }
        XCTAssertNotNil(spec["view"])
        XCTAssertNotNil(spec["runs"])
        XCTAssertEqual(try SpecProjectFile(data: try file.data()), file)
        XCTAssertEqual(UUID(uuidString: p.id) != nil, true, "a new project's id is a UUID")
    }

    /// Every project before plan 67 reads as it was — its name its title, an
    /// id the same on every Mac — and is written as format 2 at its next save.
    func testAFormat1ProjectReadsAsItWasAndIsWrittenAsFormat2() throws {
        let old = #"{"created":"2026-11-08T10:00:00Z","format":1,"name":"NGC_6720_North","rev":2,"#
            + #""sources":[{"id":"a","identity":"vos:a.fits","name":"a.fits","choice":"hdu1","kind":"photometry"}],"#
            + #""view":{"lineLists":["nebular"],"redshift":0.001},"runs":[]}"#
        let file = try SpecProjectFile(data: Data(old.utf8))
        XCTAssertEqual(file.project.title, "NGC_6720_North")
        XCTAssertEqual(file.project.sources.map(\.identity), ["vos:a.fits"])
        XCTAssertEqual(file.project.sources.first?.kind, .photometry)
        XCTAssertEqual(file.project.view.lineLists, ["nebular"])
        let again = try SpecProjectFile(data: Data(old.utf8))
        XCTAssertEqual(file.project.id, again.project.id, "the same on every Mac that reads it")
        let written = try json(file)
        XCTAssertEqual(written["format"], .int(2))
        XCTAssertNil(written["sources"])
        XCTAssertEqual(try SpecProjectFile(data: try file.data()).project.sources, file.project.sources)
    }

    /// What a newer Verbinal wrote is kept as it was — its own keys, another
    /// app's section, another app's items, an item's new key — and a newer
    /// format is refused, so it is never written over.
    func testWhatANewerVerbinalWroteIsKeptAndANewerFormatIsNeverWrittenOver() throws {
        let newer = #"{"format":2,"id":"7C1D2E3F-0000-4000-8000-000000000001","title":"M57","created":"2026-11-13T10:00:00Z","rev":4,"#
            + #""colour":"teal","#
            + #""items":[{"id":"a","app":"spec","kind":"spectrum","identity":"vos:a.fits","name":"a.fits","choice":"hdu1","#
            + #""places":{"storage":"Verbinal-Results/research/a.fits"}},"#
            + #"{"id":"f","app":"fits","kind":"image","identity":"vos:f.fits","name":"f.fits"}],"#
            + #""apps":{"spec":{"view":{"lineLists":[],"redshift":0},"runs":[],"pinned":true},"fits":{"tabs":["f"]}}}"#
        let file = try SpecProjectFile(data: Data(newer.utf8))
        XCTAssertEqual(file.project.sources.map(\.id), ["a"], "Spec Viewer's own items")
        let again = try json(file)
        XCTAssertEqual(again["colour"], .string("teal"))
        guard case .array(let items)? = again["items"], case .object(let apps)? = again["apps"] else { return XCTFail("\(again)") }
        XCTAssertEqual(items.count, 2, "the FITS item kept")
        XCTAssertTrue(items.contains { if case .object(let item) = $0 { item["places"] != nil } else { false } }, "an item's new key kept")
        XCTAssertEqual(apps["fits"], .object(["tabs": .array([.string("f")])]))
        guard case .object(let spec)? = apps["spec"] else { return XCTFail("\(apps)") }
        XCTAssertEqual(spec["pinned"], .bool(true), "a new key of Spec Viewer's own section kept")

        let future = newer.replacingOccurrences(of: #""format":2"#, with: #""format":3"#)
        XCTAssertThrowsError(try SpecProjectFile(data: Data(future.utf8))) { error in
            XCTAssertEqual(error as? SpecProjectFile.Newer, SpecProjectFile.Newer(format: 3))
        }
    }

    /// Another Mac's newer Verbinal saved the project in a format this one
    /// cannot read: a save here never writes over it, and says why — not
    /// that storage cannot be reached.
    func testASaveNeverWritesOverANewerFormatAndSaysWhy() async throws {
        let remote = FakeStorage()
        let store = store()
        store.signedIn(remote: remote, hasStorage: { true })
        await store.refresh()
        try await store.create(project("M57"), in: .storage)
        let path = StorageProjectPlace.path("M57")
        let newer = Data(#"{"format":3,"rev":9,"title":"M57","created":"2026-11-13T10:00:00Z"}"#.utf8)
        await remote.put(newer, path)
        var changed = try XCTUnwrap(store.open?.project)
        changed.notes = "changed here"
        await store.save(changed)
        let there = await remote.file(path)
        XCTAssertEqual(there, newer, "never written over")
        guard case .failed(let why) = store.status else { return XCTFail("\(store.status)") }
        XCTAssertTrue(why.contains("newer Verbinal"), why)
        XCTAssertEqual(store.device.cached["storage/M57"]?.unsent, true, "this Mac's changes stay here")
    }

    /// Plan 67 D6 (the person: "force uniquness, timestamp?"): a title is one
    /// project's — the same as storage writes it, whatever its case — and a
    /// taken one is refused with one offered; a folder already taken some
    /// other way (a project whose title differs from its folder, or another
    /// Mac making one at once) takes the time, never a number.
    func testATitleIsOneProjectsAndATakenFolderTakesTheTime() async throws {
        let store = store()
        try await store.create(project("M57"), in: .mac)
        XCTAssertEqual(store.open?.entry.name, "M57")
        store.close()
        do {
            try await store.create(project("m57 "), in: .mac)
            XCTFail("the same title, in another case")
        } catch {
            // The person's own date — seen live at 19:25 MST, a UTC date offered tomorrow's.
            let today = Date().formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
            XCTAssertTrue(Problem(error).message.contains("“m57 \(today)”"), "one offered: \(Problem(error).message)")
        }

        // A folder "M31" holding "Andromeda": the title M31 is free, its folder is not.
        let mac = MacProjectPlace(root: folder.appendingPathComponent("mac"))
        try await mac.write(try SpecProjectFile(project: project("Andromeda"), rev: 1, device: nil).data(), "M31")
        try await store.create(project("M31"), in: .mac)
        let made = try XCTUnwrap(store.open)
        XCTAssertEqual(made.project.title, "M31")
        XCTAssertNotNil(made.entry.name.range(of: #"^M31_\d{8}-\d{6}$"#, options: .regularExpression), made.entry.name)
        let read = try await mac.read("M31")
        let andromeda = try XCTUnwrap(read)
        XCTAssertEqual(try SpecProjectFile(data: andromeda).project.title, "Andromeda", "never written over")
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
        } catch {
            XCTAssertEqual(Problem(error).message, store.storageUnavailable)
        }

        var answer: Bool? = nil
        store.signedIn(remote: FakeStorage(), hasStorage: { answer })
        XCTAssertEqual(store.storage, .checking)
        XCTAssertEqual(store.defaultPlace, .mac, "until the storage is known")
        answer = false
        store.refreshStorage()
        XCTAssertEqual(store.storage, .none)
        let why = try XCTUnwrap(store.storageUnavailable)
        XCTAssertEqual(why, String(localized: "Your account has no CANFAR storage: projects are kept on this Mac."))
        answer = true
        store.refreshStorage()
        XCTAssertEqual(store.storage, .available)
        XCTAssertEqual(store.defaultPlace, .storage, "CANFAR storage first")
        XCTAssertNil(store.storageUnavailable)
        store.signedOut()
        XCTAssertEqual(store.storage, .signedOut)

        try await store.create(project("On the Mac"), in: .mac)
        XCTAssertEqual(store.open?.entry, .init(name: "On_the_Mac", place: .mac), "kept as storage takes a name, here too")
        XCTAssertEqual(store.open?.project.title, "On the Mac", "the title as typed; only its folder is as storage takes it (plan 67)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("mac/On_the_Mac/project.json").path))
        XCTAssertEqual(store.entries.map(\.name), ["On_the_Mac"])
        XCTAssertEqual(SpecProjectStore.keptName("a/b"), "a_b")
        XCTAssertNotNil(SpecProjectStore.problem(with: "[ ]"), "nothing left to name it by")
        XCTAssertNotNil(SpecProjectStore.problem(with: "  "))
        do {
            try await store.create(project("On the Mac"), in: .mac)
            XCTFail("one of that name there already")
        } catch {
            XCTAssertEqual(Problem(error).kind, .refused)
            XCTAssertTrue(Problem(error).message.contains("On the Mac"), Problem(error).message)
        }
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
        try await eventually("the storage projects are listed") { store.entries.contains { $0.place == .storage } }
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
        let model = SpecViewerModel(identity: { FileIdentity.key($0) })
        let tile = RemoteAnalysisModel(workspace: model, projects: store)
        let session = tile.session
        _ = await model.open(a)
        _ = await model.open(b)
        model.display.lineLists = ["nebular"]
        try await session.createProject(named: "Two stars", in: .mac, adding: true)
        XCTAssertEqual(store.open?.project.sources.map(\.name), ["a.csv", "b.csv"])
        XCTAssertEqual(store.open?.rev, 1)

        model.display.redshift = 0.01
        model.display.xRange = 6550...6650   // a zoom: not what a project keeps
        try await eventually("the edits are saved") { store.open?.rev != 1 }
        XCTAssertEqual(store.open?.rev, 2, "saved once the edits settled")
        XCTAssertEqual(store.open?.project.view.redshift, 0.01)

        // b.csv is gone from this Mac: kept in the project, said.
        try FileManager.default.removeItem(at: b)
        XCTAssertEqual(store.open?.entry.name, "Two_stars", "kept as storage takes a name")
        session.closeProject()
        XCTAssertTrue(model.sources.isEmpty)
        let missing = try await session.openProject(.init(name: "Two_stars", place: .mac)) { source in
            let url = URL(fileURLWithPath: source.identity)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        XCTAssertEqual(missing.map(\.name), ["b.csv"])
        XCTAssertEqual(model.sources.map { $0.url.lastPathComponent }, ["a.csv"])
        XCTAssertEqual(model.display.redshift, 0.01)
        XCTAssertEqual(model.display.lineLists, ["nebular"])
        XCTAssertEqual(session.projectSnapshot(of: SpecProject(title: "Two stars", created: Date())).sources.map(\.name), ["a.csv", "b.csv"],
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
        let model = SpecViewerModel(identity: { FileIdentity.key($0) })
        let tile = RemoteAnalysisModel(workspace: model, projects: store)
        let session = tile.session
        _ = await model.open(a)
        let id = try XCTUnwrap(model.sources.first?.id)
        model.setFacts(SourceFacts(medium: .vacuum, frame: .heliocentric), of: id)
        try await session.createProject(named: "Said", in: .mac, adding: true)
        XCTAssertEqual(store.open?.project.sources.first?.facts, SourceFacts(medium: .vacuum, frame: .heliocentric))
        let text = String(decoding: try SpecProjectFile(project: try XCTUnwrap(store.open?.project), rev: 1, device: nil).data(), as: UTF8.self)
        XCTAssertTrue(text.contains("\"medium\" : \"vacuum\""), text)

        session.closeProject()
        _ = try await session.openProject(.init(name: "Said", place: .mac)) { URL(fileURLWithPath: $0.identity) }
        XCTAssertEqual(model.sources.first?.facts, SourceFacts(medium: .vacuum, frame: .heliocentric))
        XCTAssertEqual(model.sources.first?.shownFacts.map(\.origin), [.said, .said], "shown as the person's")
        XCTAssertEqual(model.sources.first?.spectrum?.medium, .vacuum, "laid over what is drawn and sent")
    }

    // MARK: - For assistants

    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget(limit: 9))

    private func proposal(_ plan: ProposalPlan) -> PendingProposal {
        PendingProposal(toolName: "create_project", kind: plan.kind, summary: plan.summary, payload: plan.payload,
                        origin: .external(clientID: "t"))
    }

    func testAnAssistantMakesAProjectWhereThePersonCanKeepIt() async throws {
        let state = AppState()
        let tool = CreateSpecProjectTool { await SpecProjectTools.places(await MainActor.run { state.projectSession.projects }) }
        let listed = try await state.callDirectly("list_projects", "{}")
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
        state.projectSession.projects.signedIn(remote: remote, hasStorage: { true })
        let inStorage = try await tool.plan(.init(name: "RV \(UUID().uuidString.prefix(6))", place: nil, addOpen: true), context: context)
        let request = try JSONDecoder().decode(SpecProjectTools.CreateRequest.self, from: inStorage.payload)
        XCTAssertEqual(request.place, .storage)
        XCTAssertEqual(ChangeCatalog.kind(of: proposal(inStorage)), .addToStorage)
        XCTAssertNotNil(ChangeCatalog.toolRule("create_project", permissions: ChangePermissions()))

        // Applied: written where the person approved, and said.
        _ = await state.analysisWorkspace.open(try spectrumFile("a.csv"))
        let applier = try XCTUnwrap(state.makeRemoteAnalysisAppliers(activity: AgentActivityStore(fileName: "test-activity-\(UUID().uuidString).json"))
            .first { $0.kind == "create_project" } as? any ResultReportingApplier)
        let extra = try JSONDecoder().decode(AutoAppliedAck.Extra.self, from: try await applier.applyReturningResult(proposal(inStorage)))
        // The title as typed; its folder as storage takes a name (plan 67; seen live, the tool gave the folder's form as the title).
        let path = StorageProjectPlace.path(SpecProjectStore.keptName(request.name))
        XCTAssertEqual(extra.note, "Written to your CANFAR storage at \(path)")
        XCTAssertNil(extra.file, "not a file on this Mac")
        let written = try await stored(remote, path)
        XCTAssertEqual(written.project.title, request.name)
        XCTAssertTrue(request.name.contains(" "), request.name)
        XCTAssertEqual(written.project.sources.map(\.name), ["a.csv"])

        let open = try await state.callDirectly("list_projects", "{}")
        let shown = try XCTUnwrap(open.body["open"] as? [String: Any], open.text)
        XCTAssertEqual(shown["name"] as? String, SpecProjectStore.keptName(request.name), "its folder")
        XCTAssertEqual(shown["location"] as? String, path)
        XCTAssertEqual(shown["sources"] as? [String], ["a.csv"])
    }

    func testAnAssistantOpensAndClosesAProjectAsThePersonsMenuDoes() async throws {
        let state = AppState()
        let name = "Aa two \(UUID().uuidString.prefix(6))", kept = SpecProjectStore.keptName(name)
        defer { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(kept)) }
        _ = await state.analysisWorkspace.open(try spectrumFile("a.csv"))
        try await state.projectSession.createProject(named: name, in: .mac, adding: true)
        let closed = try await state.callDirectly("close_project", "{}")
        XCTAssertTrue(closed.ok, closed.text)
        XCTAssertTrue(closed.body["open"] == nil, closed.text)
        XCTAssertTrue(state.analysisWorkspace.sources.isEmpty, "its spectra closed with it")
        let again = try await state.callDirectly("close_project", "{}")
        XCTAssertFalse(again.ok, "nothing open to close")

        let missing = try await state.callDirectly("open_project", #"{"name":"no such project"}"#)
        XCTAssertFalse(missing.ok)
        XCTAssertTrue(missing.text.contains(kept), "the ones there are, named: \(missing.text)")

        let opened = try await state.callDirectly("open_project", #"{"name":"\#(name.lowercased())"}"#)
        XCTAssertTrue(opened.ok, opened.text)
        let shown = try XCTUnwrap(opened.body["open"] as? [String: Any], opened.text)
        XCTAssertEqual(shown["name"] as? String, kept, "asked for as named, found as kept")
        XCTAssertEqual(shown["place"] as? String, "mac")
        XCTAssertEqual(shown["sources"] as? [String], ["a.csv"])
        // Changed by plan 69: a project is Remote Analysis's, and shown there.
        XCTAssertEqual(state.currentMode, .remoteAnalysis, "shown where the person can see it")
        state.projectSession.closeProject()
    }

    // MARK: - From this Mac to storage

    func testAProjectMadeSignedOutIsCopiedToStorageAndItsMacCopyRemovedOnlyThen() async throws {
        let remote = FakeStorage()
        let store = store()
        let model = SpecViewerModel(identity: { FileIdentity.key($0) })
        let tile = RemoteAnalysisModel(workspace: model, projects: store)
        let session = tile.session
        _ = await model.open(try spectrumFile("a.csv"))
        try await session.createProject(named: "Signed_out", in: .mac, adding: true)
        XCTAssertFalse(store.canCopyToStorage, "no storage yet")
        do {
            try await store.removeFromMac("Signed_out")
            XCTFail("its only copy")
        } catch {
            XCTAssertEqual(Problem(error).message, String(localized: "“\("Signed_out")” is only on this Mac: copy it to your storage first"))
        }

        store.signedIn(remote: remote, hasStorage: { true })
        await store.refresh()
        XCTAssertTrue(store.canCopyToStorage)
        model.display.redshift = 0.02   // shown, not saved yet: the copy is as shown
        try await session.copyProjectToStorage("Signed_out")
        XCTAssertEqual(store.open?.entry, .init(name: "Signed_out", place: .storage), "opened from storage")
        let copied = try await stored(remote, StorageProjectPlace.path("Signed_out"))
        XCTAssertEqual(copied.project.view.redshift, 0.02)
        XCTAssertEqual(copied.project.sources.map(\.name), ["a.csv"])
        XCTAssertEqual(store.macCopyOfOpen, .init(name: "Signed_out", place: .mac), "the Mac's copy stays, offered for removal")
        XCTAssertFalse(store.canCopyToStorage)
        do {
            try await session.copyProjectToStorage("Signed_out")
            XCTFail("storage has it already")
        } catch {
            XCTAssertEqual(Problem(error).message, String(localized: "Your storage has a project “\("Signed_out")” already"))
        }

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
        XCTAssertEqual(copied.project.title, "NGC 6720 North", "the title as it was; the folder as storage takes it (plan 67)")
        XCTAssertEqual(copied.project.sources.map(\.name), ["a.fits"])
        XCTAssertEqual(store.open?.entry, .init(name: "NGC_6720_North", place: .storage), "opened from storage, as kept")
        XCTAssertEqual(store.macCopyOfOpen, .init(name: "NGC 6720 North", place: .mac), "its copy on this Mac, found by its kept name")
        XCTAssertFalse(store.canCopyToStorage)

        try await store.removeFromMac("NGC 6720 North")
        XCTAssertNil(store.macCopyOfOpen)
        XCTAssertEqual(store.entries, [.init(name: "NGC_6720_North", place: .storage)])
    }

    /// QA 79, 79-P-7: a copy to storage wrote only project.json, and
    /// removing the Mac copy removed two products that were nowhere else.
    func testACopyToStorageTakesTheRunsAndProductsAndTheMacCopyStaysWhileOneIsOnlyHere() async throws {
        let macRoot = folder.appendingPathComponent("mac")
        let mac = MacProjectPlace(root: macRoot)
        try await mac.write(try SpecProjectFile(project: project("Runs"), rev: 2, device: SyncDevice(id: "m", name: "Mac")).data(), "Runs")
        try await mac.writeFile(Data("record".utf8), "runs/r1/run.json", of: "Runs")
        try await mac.writeFile(Data("baseline".utf8), "products/r1_baseline.ecsv", of: "Runs")
        let remote = FakeStorage()
        let store = store()
        store.signedIn(remote: remote, hasStorage: { true })
        await store.refresh()

        try await store.copyToStorage("Runs")
        let paths = await remote.paths()
        XCTAssertTrue(paths.contains("\(StorageProjectPlace.folder)/Runs/runs/r1/run.json"), "\(paths)")
        XCTAssertTrue(paths.contains("\(StorageProjectPlace.folder)/Runs/products/r1_baseline.ecsv"), "\(paths)")
        _ = try await stored(remote, StorageProjectPlace.path("Runs"))

        // One made here since, as an export: only this Mac has it, and the copy stays.
        try await mac.writeFile(Data("export".utf8), "products/r1_export.csv", of: "Runs")
        if store.open?.entry == .init(name: "Runs", place: .mac) { store.close() }
        do {
            try await store.removeFromMac("Runs")
            XCTFail("a product only this Mac has")
        } catch let problem as Problem {
            XCTAssertTrue(problem.message.contains("products/r1_export.csv"), problem.message)
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: macRoot.appendingPathComponent("Runs/products/r1_export.csv").path))

        await remote.put(Data("export".utf8), "\(StorageProjectPlace.folder)/Runs/products/r1_export.csv")
        try await store.removeFromMac("Runs")
        XCTAssertFalse(FileManager.default.fileExists(atPath: macRoot.appendingPathComponent("Runs").path))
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
        } catch {
            XCTAssertTrue(Problem(error).message.contains("one name, one project"), Problem(error).message)
        }
    }

    func testAnAssistantsCopyAddsToStorageAndItsRemovalWaitsAsARemoval() async throws {
        let state = AppState()
        let remote = FakeStorage()
        let places: @Sendable () async -> SpecProjectTools.Places = {
            await SpecProjectTools.places(await MainActor.run { state.projectSession.projects })
        }
        let copy = CopySpecProjectToStorageTool(places: places), remove = RemoveSpecProjectFromMacTool(places: places)
        let name = "Copied \(UUID().uuidString.prefix(6))", kept = SpecProjectStore.keptName(name)
        defer { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(kept)) }
        try await state.projectSession.createProject(named: name, in: .mac, adding: true)
        do {
            _ = try await copy.plan(.init(name: name), context: context)
            XCTFail("signed out: no storage")
        } catch ToolFailureReason.invalidArgument {}
        do {
            _ = try await remove.plan(.init(name: name), context: context)
            XCTFail("its only copy")
        } catch ToolFailureReason.invalidArgument {}

        state.projectSession.projects.signedIn(remote: remote, hasStorage: { true })
        let plan = try await copy.plan(.init(name: name.uppercased()), context: context)
        XCTAssertEqual(try JSONDecoder().decode(SpecProjectTools.NameRequest.self, from: plan.payload).name, kept, "named as it is kept")
        XCTAssertEqual(ChangeCatalog.kind(ofTool: "copy_project_to_storage"), .addToStorage)
        XCTAssertEqual(ChangeCatalog.kind(ofTool: "remove_project_from_mac"), .removeFilesOnMac)
        XCTAssertTrue(ChangeKind.removeFilesOnMac.isDestructive, "it waits unless the person allows removals")

        let appliers = state.makeRemoteAnalysisAppliers(activity: AgentActivityStore(fileName: "test-activity-\(UUID().uuidString).json"))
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
        let left = await SpecProjectTools.places(state.projectSession.projects)
        XCTAssertFalse(left.has(kept, .mac))
        XCTAssertTrue(left.has(kept, .storage))
        state.projectSession.closeProject()
    }
}

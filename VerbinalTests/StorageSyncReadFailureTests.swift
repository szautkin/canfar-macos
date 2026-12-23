// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import os
import VerbinalKit
@testable import Verbinal

/// A file the sync could not read is not a file that is not there: it is
/// read again, and nothing is written over it.
final class StorageSyncReadFailureTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sync-reads-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        MockURLProtocol.requestHandler = nil
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    /// The fake VOSpace, with reads of some paths out of service.
    private actor FailingReads: StorageRemote {
        let base = StorageSyncTests.FakeVOSpace()
        private var failing: Set<String> = []
        func fail(_ paths: Set<String>) { failing = paths }

        func list(_ folder: String) async throws -> [StorageItem]? { try await base.list(folder) }
        func read(_ path: String) async throws -> Data {
            if failing.contains(path) { throw URLError(.timedOut) }
            return try await base.read(path)
        }
        func write(_ data: Data, to path: String) async throws { try await base.write(data, to: path) }
        func isPublic(_ folder: String) async throws -> Bool { try await base.isPublic(folder) }
        func hasHome() async throws -> Bool { true }
        func delete(_ path: String) async throws { try await base.delete(path) }
    }

    private let manifest = Data(#"""
        { "format": "verbinal.vospace-manifest", "version": 1, "kinds": {
          "imagePackages": { "folder": ".verbinal/manifests", "format": 1 } } }
        """#.utf8)

    func testAPackageListNotReadIsReadAgain() async throws {
        let remote = FailingReads()
        await remote.base.put(StorageManifest.path, manifest)
        await remote.base.put(".verbinal/manifests/a.json", Data("a".utf8))
        await remote.base.put(".verbinal/manifests/b.json", Data("b".utf8))
        let imported = OSAllocatedUnfairLock<[String]>(initialState: [])
        let storage = StorageSync(remote: remote, catalog: StorageKindCatalog(kinds: [
            ImagePackagesKind(importManifest: { data in
                imported.withLock { $0.append(String(decoding: data, as: UTF8.self)) }
                return true
            })
        ]), stateFile: directory.appendingPathComponent("state.json"))

        await remote.fail([".verbinal/manifests/a.json"])
        await storage.sync(.signedIn)
        XCTAssertEqual(imported.withLock { $0 }, ["b"], "the others are still taken")
        let failed = await storage.status()
        XCTAssertNotNil(failed.kinds.first?.failure)

        await remote.fail([])
        await storage.sync(.asked)
        XCTAssertEqual(imported.withLock { $0 }, ["b", "a"])
    }

    func testAPublicFolderOfACollectionStopsIt() async throws {
        let remote = StorageSyncTests.FakeVOSpace()
        await remote.setPublic(".verbinal/research")
        let outcome = try await CollectionKind(id: "research", defaultFolder: ".verbinal/research",
                                               collection: StorageSyncTests.FakeResearch())
            .sync(StorageKindContext(folder: ".verbinal/research", items: [], changed: [], memory: [:], remote: remote))
        XCTAssertEqual(outcome.note?.contains(".verbinal/research is readable by anyone"), true, outcome.note ?? "no note")
    }

    /// Through the Storage client, as in the app: a moment out of service is
    /// asked again, and a 404 is "not there".
    func testAPassingFailureIsAskedAgainAndAMissingFileIsNotThere() async throws {
        let statuses = OSAllocatedUnfairLock(initialState: [503, 200, 404])
        MockURLProtocol.requestHandler = { request in
            let status = statuses.withLock { $0.isEmpty ? 500 : $0.removeFirst() }
            return (HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, Data("ok".utf8))
        }
        let service = VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession()))
        let remote = RetryingStorageRemote(base: VOSpaceStorageRemote(vospace: service, username: "me"),
                                           waits: [.zero], sleep: { _ in })
        let read = try await remote.readIfThere("a/b.json")
        XCTAssertEqual(read, Data("ok".utf8))
        let missing = try await remote.readIfThere("a/c.json")
        XCTAssertNil(missing)
    }

    func testAManifestKeepsWhatItCannotReadAndRefusesAVersionThatIsNoNumber() throws {
        let decoded = try StorageManifest.decode(Data(#"""
            { "format": "verbinal.vospace-manifest", "version": 1, "kinds": { "later": { "at": "elsewhere" } } }
            """#.utf8))
        XCTAssertTrue(String(decoding: decoded.encoded(), as: UTF8.self).contains(#""at" : "elsewhere""#))
        for version in ["1.5", #""2""#] {
            let data = Data(#"{ "format": "verbinal.vospace-manifest", "version": \#(version), "kinds": {} }"#.utf8)
            XCTAssertThrowsError(try StorageManifest.decode(data), version)
        }
    }

    @MainActor
    func testADroppedFolderIsNotUploaded() async throws {
        MockURLProtocol.requestHandler = { request in
            XCTFail("nothing is asked: \(request)")
            return (HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: nil)!, Data())
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let model = StorageBrowserModel(
            service: VOSpaceBrowserService(network: NetworkClient(session: MockURLProtocol.mockSession())),
            username: "me", tasks: TaskRegistry())
        await model.uploadDroppedFile(directory)
        XCTAssertTrue(model.statusMessage.contains(directory.lastPathComponent), model.statusMessage)
    }
}

/// What the store here refuses is neither removed nor written over (a guide
/// named like a built-in tool, a text over its limit, a failed write).
final class StorageSyncRefusedItemTests: XCTestCase {
    private var directory: URL!
    private let folder = ".verbinal/research"

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sync-refused-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    /// A store that takes nothing while `refusing`.
    private final class Refusing: SyncCollection {
        private let state = OSAllocatedUnfairLock(initialState: (refusing: false, items: [String: ResearchItem]()))
        let base = StorageSyncTests.FakeResearch()

        func setRefusing(_ on: Bool) { state.withLock { $0.refusing = on } }
        func items() async -> [ResearchItem] { await base.items() }
        func apply(_ item: ResearchItem) async {
            guard !state.withLock({ $0.refusing }) else { return }
            await base.apply(item)
        }
        func remove(key: String) async {
            guard !state.withLock({ $0.refusing }) else { return }
            await base.remove(key: key)
        }
        func title(of item: ResearchItem) -> String { base.title(of: item) }
    }

    private func item(_ note: String, at seconds: TimeInterval) -> ResearchItem {
        ResearchItem(recordKey: "one", changedAt: Date(timeIntervalSince1970: seconds),
                     details: .init(publisherID: "one", collection: "CFHT", observationID: "1", targetName: "M31",
                                    instrument: "MegaPrime", filter: "r", ra: "", dec: "", startDate: "", calLevel: "2"),
                     note: .init(text: note, rating: 3, tags: []))
    }

    private func sync<C: SyncCollection>(_ collection: C, _ remote: StorageSyncTests.FakeVOSpace, _ device: String) -> StorageSync {
        StorageSync(remote: remote, catalog: StorageKindCatalog(kinds: [
            CollectionKind(id: "research", defaultFolder: folder, collection: collection)
        ]), stateFile: directory.appendingPathComponent("state-\(device).json"))
    }

    private func storage() async -> StorageSyncTests.FakeVOSpace {
        let remote = StorageSyncTests.FakeVOSpace()
        await remote.put(StorageManifest.path, Data(#"""
            { "format": "verbinal.vospace-manifest", "version": 1, "kinds": {
              "research": { "folder": ".verbinal/research", "format": 1 } } }
            """#.utf8))
        await remote.makeFolder(folder)
        return remote
    }

    private func stored(_ remote: StorageSyncTests.FakeVOSpace) async throws -> ResearchItem {
        let listed = try await remote.list(folder) ?? []
        let name = try XCTUnwrap(listed.first?.name)
        return try ResearchItem.decode(try await remote.read("\(folder)/\(name)"))
    }

    func testARefusedNewItemIsNotRemovedForTheOthersAndArrivesWhenTaken() async throws {
        let remote = await storage()
        let other = StorageSyncTests.FakeResearch()
        await other.apply(item("from there", at: 10))
        await sync(other, remote, "other").sync(.signedIn)

        let here = Refusing()
        here.setRefusing(true)
        let mine = sync(here, remote, "here")
        await mine.sync(.signedIn)
        await mine.sync(.asked)
        let kept = try await stored(remote)
        XCTAssertNil(kept.removedAt, "no removal is written")

        here.setRefusing(false)
        await mine.sync(.asked)
        let arrived = await here.items()
        XCTAssertEqual(arrived.map(\.content), [kept.content])
    }

    func testARemovalTheStoreFailsToMakeDoesNotBringTheItemBack() async throws {
        let remote = await storage()
        let other = StorageSyncTests.FakeResearch()
        await other.apply(item("first", at: 10))
        let there = sync(other, remote, "other")
        await there.sync(.signedIn)
        let here = Refusing()
        let mine = sync(here, remote, "here")
        await mine.sync(.signedIn)

        await other.remove(key: "one")
        await there.sync(.asked)
        here.setRefusing(true)
        await mine.sync(.asked)
        await mine.sync(.asked)
        let kept = try await stored(remote)
        XCTAssertNotNil(kept.removedAt, "still removed in storage")
        let status = await mine.status()
        XCTAssertEqual(status.conflicts, [], "nothing for the person to choose")

        here.setRefusing(false)
        await mine.sync(.asked)
        let left = await here.items()
        XCTAssertEqual(left.map(\.content), [])
    }

    func testARefusedUpdateDoesNotWriteTheOlderOverTheNewer() async throws {
        let remote = await storage()
        let other = StorageSyncTests.FakeResearch()
        await other.apply(item("first", at: 10))
        let there = sync(other, remote, "other")
        await there.sync(.signedIn)
        let here = Refusing()
        let mine = sync(here, remote, "here")
        await mine.sync(.signedIn)

        await other.apply(item("second, longer", at: 20))
        await there.sync(.asked)
        here.setRefusing(true)
        await mine.sync(.asked)
        await mine.sync(.asked)
        let kept = try await stored(remote)
        XCTAssertEqual(kept.content, item("second, longer", at: 20).content)

        here.setRefusing(false)
        await mine.sync(.asked)
        let arrived = await here.items()
        XCTAssertEqual(arrived.map(\.content), [kept.content])
    }

    // MARK: - What is said of it

    /// The item as one side changed it: its note, and its rating.
    private func item(_ note: String, rating: Int, at seconds: TimeInterval) -> ResearchItem {
        var item = item(note, at: seconds)
        item.note = .init(text: note, rating: rating, tags: [])
        return item
    }

    /// Both devices with the item, and here a store that may refuse.
    private func both(_ remote: StorageSyncTests.FakeVOSpace) async
        -> (other: StorageSyncTests.FakeResearch, there: StorageSync, here: Refusing, mine: StorageSync) {
        let other = StorageSyncTests.FakeResearch(), here = Refusing()
        await other.apply(item("first", rating: 3, at: 10))
        let there = sync(other, remote, "other"), mine = sync(here, remote, "here")
        await there.sync(.signedIn)
        await mine.sync(.signedIn)
        return (other, there, here, mine)
    }

    private func arrived(_ sync: StorageSync) async -> Int? {
        await sync.status().kinds.first { $0.id == "research" }?.imported
    }

    func testWhatIsRefusedIsNotSaidToHaveArrived() async throws {
        let remote = await storage()
        let (other, there, here, mine) = await both(remote)
        let first = await arrived(mine)
        XCTAssertEqual(first, 1)

        await other.set(item("second", rating: 3, at: 20))
        await there.sync(.asked)
        here.setRefusing(true)
        await mine.sync(.asked)
        let refused = await arrived(mine)
        XCTAssertEqual(refused, 0)
        here.setRefusing(false)
        await mine.sync(.asked)
        let taken = await arrived(mine)
        XCTAssertEqual(taken, 1)

        // A removal made there is one too.
        await other.drop("one")
        await there.sync(.asked)
        await mine.sync(.asked)
        let removed = await arrived(mine)
        XCTAssertEqual(removed, 1)
    }

    /// Changed here, and changed then removed there: this device's change goes
    /// onto the other's. Refused, it is no arrival, and not one fewer.
    func testAnItemPutBackTogetherAndRefusedTakesNothingFromTheCount() async throws {
        let remote = await storage()
        let (other, there, here, mine) = await both(remote)
        await other.set(item("second", rating: 3, at: 20))
        await there.sync(.asked)
        await other.drop("one")
        await there.sync(.asked)
        await here.base.set(item("first", rating: 5, at: 30))
        here.setRefusing(true)
        await mine.sync(.asked)
        let refused = await arrived(mine)
        XCTAssertEqual(refused, 0)
    }

    /// An item another device writes over as this one writes it is decided
    /// twice: it arrives once.
    func testAnItemDecidedTwiceArrivesOnce() async throws {
        let remote = await storage()
        let (other, there, here, mine) = await both(remote)
        await other.set(item("second", rating: 3, at: 20))
        await there.sync(.asked)
        await here.base.set(item("first", rating: 5, at: 30))
        let path = "\(folder)/\(ResearchItem.fileName(for: "one"))"
        await remote.whenWritten(path, alsoPut: path, item("third", rating: 3, at: 40).encoded())
        await mine.sync(.asked)
        let count = await arrived(mine)
        XCTAssertEqual(count, 1)
    }

    /// Nothing is left to choose of what was refused, but what already waited
    /// for the person still does.
    func testARefusedItemsConflictIsFoundWhenItIsTakenAndAnOlderOneStays() async throws {
        let remote = await storage()
        let (other, there, here, mine) = await both(remote)
        await other.set(item("from there", rating: 3, at: 20))
        await there.sync(.asked)
        await here.base.set(item("from here", rating: 3, at: 30))
        here.setRefusing(true)
        await mine.sync(.asked)
        let whileRefused = await mine.status().conflicts
        XCTAssertEqual(whileRefused, [], "the item is as it was: nothing to choose")

        here.setRefusing(false)
        await mine.sync(.asked)
        let found = await mine.status().conflicts
        XCTAssertEqual(found.map { $0.fields.map(\.path) }, [[["note", "text"]]])
        let count = await arrived(mine)
        XCTAssertEqual(count, 1, "storage's arrived, and this Mac's waits")

        await other.set(item("from there again", rating: 1, at: 40))
        await there.sync(.asked)
        here.setRefusing(true)
        await mine.sync(.asked)
        let stays = await mine.status().conflicts
        XCTAssertEqual(stays, found)
    }

    /// A file there that this build cannot read, come since the folder was
    /// listed, is another's: it is not written over.
    func testAFileThatCannotBeReadIsNotWrittenOver() async throws {
        let remote = await storage()
        let here = Refusing()
        await here.base.set(item("mine", rating: 3, at: 10))
        let path = "\(folder)/\(ResearchItem.fileName(for: "one"))", theirs = Data("of a newer Verbinal".utf8)
        await remote.whenListed(folder, alsoPut: path, theirs)
        await sync(here, remote, "here").sync(.signedIn)
        let there = try await remote.read(path)
        XCTAssertEqual(there, theirs)
    }
}

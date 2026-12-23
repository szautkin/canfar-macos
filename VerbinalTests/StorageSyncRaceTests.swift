// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import MCPCore
import VerbinalKit
@testable import Verbinal

/// The sync with something else going on: a choice, another sync, a pause, a
/// listing that fails; and items that are hard to write.
@MainActor
final class StorageSyncRaceTests: XCTestCase {
    typealias FakeVOSpace = StorageSyncTests.FakeVOSpace

    /// A listing that fails, and the rest of a VOSpace as it is.
    private actor FailingLists: StorageRemote {
        let base: FakeVOSpace
        private var failing: Set<String> = []
        init(_ base: FakeVOSpace) { self.base = base }
        func fail(_ folders: Set<String>) { failing = folders }
        func list(_ folder: String) async throws -> [StorageItem]? {
            if failing.contains(folder) { throw URLError(.timedOut) }
            return try await base.list(folder)
        }
        func read(_ path: String) async throws -> Data { try await base.read(path) }
        /// From a write into this folder on, it is not listed.
        private var failingAfterWrite: String?
        func failAfterAWrite(to folder: String) { failingAfterWrite = folder }
        func write(_ data: Data, to path: String) async throws {
            try await base.write(data, to: path)
            if let failingAfterWrite, path.hasPrefix(failingAfterWrite + "/") { failing.insert(failingAfterWrite) }
        }
        func isPublic(_ folder: String) async throws -> Bool { try await base.isPublic(folder) }
        func hasHome() async throws -> Bool { try await base.hasHome() }
        func delete(_ path: String) async throws { try await base.delete(path) }
    }

    /// A kind that stops before it answers, and counts the choices it is asked to apply.
    private actor Gate {
        private var closed = false
        private var held: CheckedContinuation<Void, Never>?
        private(set) var resolved = 0
        func close() { closed = true }
        var isHeld: Bool { held != nil }
        func pass() async {
            guard closed else { return }
            await withCheckedContinuation { held = $0 }
        }
        func open() {
            closed = false
            held?.resume()
            held = nil
        }
        func countChoice() { resolved += 1 }
    }

    private struct GatedKind: StorageKind {
        let base: any StorageKind
        let gate: Gate
        var id: String { base.id }
        var defaultFolder: String { base.defaultFolder }
        func sync(_ context: StorageKindContext) async throws -> StorageKindOutcome {
            let outcome = try await base.sync(context)
            await gate.pass()
            return outcome
        }
        func resolve(_ conflict: SyncConflict, choosing choice: SyncConflict.Choice) async {
            await gate.countChoice()
            await base.resolve(conflict, choosing: choice)
        }
    }

    private var directory: URL!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("race-sync-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func sync(_ remote: any StorageRemote, _ kinds: [any StorageKind], device: String = "a",
                      watcher: (@Sendable (StorageSync.Event) async -> Void)? = nil) -> StorageSync {
        StorageSync(remote: remote, catalog: StorageKindCatalog(kinds: kinds),
                    stateFile: directory.appendingPathComponent("state-\(device).json"), watcher: watcher)
    }

    private func manifest(_ kinds: [String: String]) -> Data {
        let entries = kinds.map { #""\#($0.key)": { "folder": "\#($0.value)", "format": 1, "since": "2026-10-09T12:00:00Z" }"# }
        return Data(#"{ "format": "verbinal.vospace-manifest", "version": 1, "kinds": { \#(entries.joined(separator: ", ")) } }"#.utf8)
    }

    private func queries() -> SavedQueryStore { SavedQueryStore(fileName: "test-race-queries-\(UUID().uuidString).json") }
    private func recents() -> RecentSearchStore { RecentSearchStore(fileName: "test-race-recent-\(UUID().uuidString).json") }

    /// The sync caught at a listing: it ran on, and `meanwhile` was asked for.
    private func whileHeld(_ remote: FakeVOSpace, at folder: String, running: Task<Void, Never>,
                           _ meanwhile: @escaping @Sendable () async -> Void) async throws {
        for _ in 0..<500 {
            if await remote.isHeld(folder) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        struct NeverListed: Error { let folder: String }
        guard await remote.isHeld(folder) else { throw NeverListed(folder: folder) }
        let asked = Task { await meanwhile() }
        try await Task.sleep(for: .milliseconds(300))
        await remote.release(folder)
        await running.value
        await asked.value
    }

    func testAChoiceMadeWhileItsKindSyncsStaysAndIsAppliedOnce() async throws {
        let remote = FakeVOSpace()
        await remote.put(StorageManifest.path, manifest(["savedQueries": ".verbinal/queries"]))
        let a = queries(), b = queries()
        let shared = SavedQuery(name: "shared", adql: "SELECT 1")
        a.save(shared)
        let gate = Gate()
        let syncA = sync(remote, [GatedKind(base: a.syncCollection().kind, gate: gate)])
        let syncB = sync(remote, [b.syncCollection().kind], device: "b")
        await syncA.sync(.signedIn)
        await syncB.sync(.signedIn)
        var theirs = try XCTUnwrap(b.queries.first)
        theirs.adql = "SELECT 2"
        b.save(theirs)
        await syncB.sync(.asked)
        var mine = try XCTUnwrap(a.queries.first)
        mine.adql = "SELECT 3"
        a.save(mine)
        await syncA.sync(.asked)
        let waiting = await syncA.status().conflicts
        let conflict = try XCTUnwrap(waiting.first, "a conflict waits")

        await gate.close()
        let running = Task { await syncA.sync(.asked) }
        while await !gate.isHeld { try await Task.sleep(for: .milliseconds(20)) }
        let first = Task { await syncA.resolve(conflict.id, choosing: .theirs) }
        let second = Task { await syncA.resolve(conflict.id, choosing: .theirs) }
        try await Task.sleep(for: .milliseconds(200))
        await gate.open()
        await running.value
        await first.value
        await second.value
        let left = await syncA.status().conflicts
        XCTAssertTrue(left.isEmpty, "the sync under way does not bring it back")
        let resolved = await gate.resolved
        XCTAssertEqual(resolved, 1, "applied once")
    }

    func testAWholeSyncAskedForDuringAKindsOwnIsRun() async throws {
        let remote = FakeVOSpace()
        await remote.put(StorageManifest.path, manifest(["savedQueries": ".verbinal/queries",
                                                         "recentSearches": ".verbinal/recent-searches"]))
        let saved = queries(), recent = recents()
        saved.save(SavedQuery(name: "one", adql: "SELECT 1"))
        recent.save(RecentSearch(name: "M31", formSnapshot: SearchFormSnapshot()))
        let storage = sync(remote, [saved.syncCollection().kind, recent.syncCollection().kind])
        await remote.hold(".verbinal/queries")
        let running = Task { await storage.sync(.asked, only: "savedQueries") }
        try await whileHeld(remote, at: ".verbinal/queries", running: running) { await storage.sync(.asked) }
        let files = await remote.files.keys
        XCTAssertTrue(files.contains { $0.hasPrefix(".verbinal/recent-searches/") }, "every kind, as asked")
    }

    func testASyncPausedHalfwayIsNotOneThatWent() async throws {
        let remote = FakeVOSpace()
        await remote.put(StorageManifest.path, manifest(["savedQueries": ".verbinal/queries"]))
        let storage = sync(remote, [queries().syncCollection().kind])
        await remote.setFailing(true)
        await storage.sync(.signedIn)
        await remote.setFailing(false)
        await remote.hold(".verbinal")
        let running = Task { await storage.sync(.asked) }
        await remote.whenHeld(".verbinal")
        await storage.pause(by: .person, why: nil)
        await remote.release(".verbinal")
        await running.value
        let status = await storage.status()
        XCTAssertNotNil(status.lastFailure, "the failure before it still stands")
    }

    /// One collection that fails waits; a change in another goes at once.
    func testOneCollectionsFailureDoesNotHoldBackAnothers() async throws {
        let fake = FakeVOSpace()
        await fake.put(StorageManifest.path, manifest(["savedQueries": ".verbinal/queries",
                                                       "recentSearches": ".verbinal/recent-searches"]))
        let remote = FailingLists(fake)
        await remote.fail([".verbinal/queries"])
        let saved = queries(), recent = recents()
        let storage = sync(remote, [saved.syncCollection().kind, recent.syncCollection().kind])
        await storage.sync(.signedIn)
        saved.save(SavedQuery(name: "one", adql: "SELECT 1"))
        recent.save(RecentSearch(name: "M31", formSnapshot: SearchFormSnapshot()))
        await storage.sync(.changed, only: "recentSearches")
        var files = await fake.files.keys
        XCTAssertTrue(files.contains { $0.hasPrefix(".verbinal/recent-searches/") })
        await remote.fail([])
        await storage.sync(.changed, only: "savedQueries")
        files = await fake.files.keys
        XCTAssertFalse(files.contains { $0.hasPrefix(".verbinal/queries/") }, "this one waits out its failure")
        await storage.sync(.asked, only: "savedQueries")
        files = await fake.files.keys
        XCTAssertTrue(files.contains { $0.hasPrefix(".verbinal/queries/") })
    }

    func testAFolderWhoseListingFailedIsLookedForAgain() async throws {
        let fake = FakeVOSpace()
        await fake.put(StorageManifest.path, manifest(["savedQueries": ".verbinal/queries"]))
        let exports = CountedKind.exports
        await fake.put("\(exports.defaultFolder)/a.txt", Data("a".utf8))
        let remote = FailingLists(fake)
        await remote.fail([exports.defaultFolder])
        let storage = sync(remote, [queries().syncCollection().kind, exports])
        await storage.sync(.signedIn)
        await remote.fail([])
        await storage.sync(.asked)
        let declared = await storage.status().kinds.first { $0.id == exports.id }?.declared
        XCTAssertEqual(declared, true)
    }

    func testWhatWentStandsThoughTheFolderIsNotListedAfter() async throws {
        let fake = FakeVOSpace()
        await fake.put(StorageManifest.path, manifest(["savedQueries": ".verbinal/queries"]))
        let remote = FailingLists(fake)
        let saved = queries()
        saved.save(SavedQuery(name: "one", adql: "SELECT 1"))
        let storage = sync(remote, [saved.syncCollection().kind])
        await remote.failAfterAWrite(to: ".verbinal/queries")
        await storage.sync(.signedIn)
        let kind = await storage.status().kinds.first
        XCTAssertNil(kind?.failure)
        XCTAssertEqual(kind?.sent, 1)
    }

    /// The first manifest declares the kinds whose folders are found, as a gated kind is: it is held while it looks.
    func testAChoiceOfWhatToKeepIsNotLostUnderTheFirstManifest() async throws {
        let remote = FakeVOSpace()
        let found = GatedKind(base: queries().syncCollection().kind, gate: Gate())
        await remote.put(".verbinal/queries/old.json", Data("{}".utf8))
        let storage = sync(remote, [found, recents().syncCollection().kind])
        await remote.hold(".verbinal/queries")
        let running = Task { await storage.sync(.signedIn) }
        try await whileHeld(remote, at: ".verbinal/queries", running: running) {
            try? await storage.setDeclared(["recentSearches"], true)
        }
        let manifest = try StorageManifest.decode(try await remote.read(StorageManifest.path))
        XCTAssertTrue(manifest.declares("recentSearches"))
        XCTAssertTrue(manifest.declares("savedQueries"))
    }

    func testASignOutTakesItsRetryFromTheBar() async throws {
        let remote = FakeVOSpace()
        await remote.setFailing(true)
        let registry = TaskRegistry()
        let model = StorageSyncModel(tasks: registry, results: ResultDestination(persistence: nil))
        model.retryWait = { _ in 3600 }
        model.attach(sync(remote, [queries().syncCollection().kind], watcher: { [weak model] event in await model?.heard(event) }))
        await model.run(.asked)?.value
        XCTAssertTrue(registry.tasks.contains(where: \.canRetry))
        model.signedOut()
        XCTAssertFalse(registry.tasks.contains(where: \.canRetry))
        model.pause()
        XCTAssertFalse(model.isPaused, "nothing to pause when signed out")
    }

    // MARK: - Items

    private struct Measured: SyncItem {
        static var format: Int { 1 }
        var format = 1
        var key: String
        var changedAt = Date(timeIntervalSince1970: 0)
        var removedAt: Date?
        var value: Double
        var stored: [String: JSONValue]?
        enum CodingKeys: String, CodingKey { case format, key, changedAt, removedAt, value }
    }

    func testANumberThatIsNotFiniteIsStillWritten() throws {
        let item = Measured(key: "a", value: .nan)
        XCTAssertFalse(item.encoded().isEmpty)
        XCTAssertTrue(try Measured.decode(item.encoded()).value.isNaN)
        XCTAssertNotEqual(item.content, Measured(key: "b", value: .nan).content)
        XCTAssertNotEqual(item.content, Measured(key: "a", value: .infinity).content)
    }

    func testARevisionLeavesNothingOfTheOneBefore() throws {
        var item = Measured(key: "a", value: 1)
        item.stored = ["baseHash": .string("old"), "deviceName": .string("Old Mac"), "later": .string("kept")]
        let revision = SyncRevision(rev: 2, base: 1, baseHash: nil, device: "d", deviceName: nil, hash: item.content)
        let written = String(decoding: CollectionSync.encoded(item, with: revision), as: UTF8.self)
        XCTAssertFalse(written.contains("baseHash"))
        XCTAssertFalse(written.contains("Old Mac"))
        XCTAssertTrue(written.contains("later"))
    }

    func testABaseOfNullIsNoBase() {
        let note: JSONValue = .object(["text": .string("a"), "rating": .int(0)])
        let other: JSONValue = .object(["text": .string(""), "rating": .int(3)])
        let result = SyncMerge.merge(base: ["note": .null], mine: ["note": note], theirs: ["note": other])
        XCTAssertTrue(result.conflicts.isEmpty)
    }

    func testAnEmptyPastDoesNotHideTheParent() {
        let parent = SyncBase.Parent(rev: 1, hash: "p", content: nil, removed: false, writes: ["d": 4])
        let had = SyncBase(rev: 2, hash: "h", content: nil)
        let base = SyncBase(rev: 2, hash: "h", content: nil, parent: parent).after(had)
        XCTAssertEqual(base.line.map(\.hash), ["h", "p"])
        XCTAssertEqual(base.writesOf("d"), 4)
    }
}

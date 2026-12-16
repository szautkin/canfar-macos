// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import MCPCore
import VerbinalKit
@testable import Verbinal

/// Plan 45 F4: what the person decides — told on the bar, chosen either way
/// through the app as Settings ▸ Storage chooses it, and by an assistant as
/// a proposal of the kind of what it does.
@MainActor
final class SyncConflictsTests: XCTestCase {
    typealias FakeVOSpace = StorageSyncTests.FakeVOSpace
    typealias FakeResearch = StorageSyncTests.FakeResearch

    private var directory: URL!
    private let key = "ivo://cadc.nrc.ca/CFHT?1525350/1525350p"
    private var path: String { ".verbinal/research/" + ResearchItem.fileName(for: key) }

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("conflicts-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func catalog(_ research: FakeResearch) -> StorageKindCatalog {
        StorageKindCatalog(kinds: [CollectionKind(id: "research", defaultFolder: ".verbinal/research", collection: research)])
    }

    private func item(note: String = "first", target: String = "M31") -> ResearchItem {
        ResearchItem(recordKey: key, changedAt: Date(timeIntervalSince1970: 100),
                     details: .init(publisherID: key, collection: "CFHT", observationID: "1525350", targetName: target,
                                    instrument: "MegaPrime", filter: "r", ra: "", dec: "", startDate: "", calLevel: "2"),
                     note: .init(text: note, rating: 3, tags: ["usable"]))
    }

    private func revision(_ remote: FakeVOSpace) async throws -> SyncRevision {
        SyncRevision(of: try ResearchItem.decode(try await remote.read(path)))
    }

    /// This Mac as the app has it — the model hearing its sync, on a bar of
    /// its own — and another device, both synced once with the record.
    private func devices() async -> (remote: FakeVOSpace, registry: TaskRegistry, model: StorageSyncModel,
                                     a: FakeResearch, b: FakeResearch, syncB: StorageSync) {
        let remote = FakeVOSpace()
        let manifest = #"{ "format": "verbinal.vospace-manifest", "version": 1, "kinds": { "research": { "folder": ".verbinal/research", "format": 1, "since": "2026-10-17T12:00:00Z" } } }"#
        await remote.put(StorageManifest.path, Data(manifest.utf8))
        let a = FakeResearch(), b = FakeResearch()
        await a.set(item())
        let registry = TaskRegistry()
        let model = StorageSyncModel(tasks: registry)
        model.attach(StorageSync(remote: remote, catalog: catalog(a), stateFile: directory.appendingPathComponent("state-a.json"),
                                 watcher: { [weak model] event in await model?.heard(event) }))
        let syncB = StorageSync(remote: remote, catalog: catalog(b), stateFile: directory.appendingPathComponent("state-b.json"))
        await model.run(.signedIn)?.value
        await syncB.sync(.signedIn)
        return (remote, registry, model, a, b, syncB)
    }

    /// The same note changed on both: storage's (B's) stays, this Mac's waits.
    private func bothChanged() async throws -> (FakeVOSpace, TaskRegistry, StorageSyncModel, FakeResearch, FakeResearch, StorageSync, SyncConflict) {
        let (remote, registry, model, a, b, syncB) = await devices()
        await b.set(item(note: "from B"))
        await syncB.sync(.changed)
        await a.set(item(note: "from A"))
        await model.run(.changed)?.value
        let conflict = try XCTUnwrap(model.conflicts.first, "a conflict waits")
        XCTAssertEqual(conflict.reason, .bothChanged)
        return (remote, registry, model, a, b, syncB, conflict)
    }

    // MARK: - On the bar

    func testASyncThatLeavesAConflictSaysSoOnTheBar() async throws {
        let (_, registry, _, _, _, _, _) = try await bothChanged()
        let task = try XCTUnwrap(registry.tasks.last { $0.label == "Syncing with your storage" },
                                 "a sync that moved one item is on the bar when it leaves something to choose")
        XCTAssertEqual(task.progress, .succeeded)
        XCTAssertTrue(task.message?.contains("1 to choose in Settings ▸ Storage") == true, task.message ?? "")
    }

    /// Live, F3: the conflict named the saved query by this Mac's name,
    /// "qa44 here", while the list showed storage's, "qa44 other".
    func testAConflictIsNamedAsItReadsHereNow() async throws {
        let (_, _, model, a, b, syncB) = await devices()
        await b.set(item(target: "M31 from B"))
        await syncB.sync(.changed)
        await a.set(item(target: "M31 from A"))
        await model.run(.changed)?.value
        let conflict = try XCTUnwrap(model.conflicts.first)
        XCTAssertEqual(conflict.title, "M31 from B", "storage's name, as it reads here now")
        XCTAssertEqual(conflict.fields.map(\.field), ["details.targetName"])
        let here = await a.records[key]?.details.targetName
        XCTAssertEqual(here, "M31 from B")
    }

    /// QA 83, 83-H-1: a conflict kept the words it was found with — English
    /// on a French Mac, after a restart into French. It is named as its
    /// item reads here now, each time the sync says what waits.
    func testAWaitingConflictIsNamedAsItsItemReadsNow() async throws {
        let remote = FakeVOSpace()
        let manifest = #"{ "format": "verbinal.vospace-manifest", "version": 1, "kinds": { "research": { "folder": ".verbinal/research", "format": 1, "since": "2026-10-17T12:00:00Z" } } }"#
        await remote.put(StorageManifest.path, Data(manifest.utf8))
        let a = FakeResearch(), b = FakeResearch()
        await a.set(item())
        let syncA = StorageSync(remote: remote, catalog: catalog(a), stateFile: directory.appendingPathComponent("state-a.json"))
        let syncB = StorageSync(remote: remote, catalog: catalog(b), stateFile: directory.appendingPathComponent("state-b.json"))
        await syncA.sync(.signedIn)
        await syncB.sync(.signedIn)
        await b.set(item(note: "from B"))
        await syncB.sync(.changed)
        await a.set(item(note: "from A"))
        await syncA.sync(.changed)
        let first = await syncA.status()
        let found = try XCTUnwrap(first.conflicts.first, "a conflict waits")
        XCTAssertEqual(found.title, "M31")

        await a.set(item(note: "from A", target: "M31, named again"))
        let now = await syncA.status()
        let waiting = try XCTUnwrap(now.conflicts.first)
        XCTAssertEqual(waiting.id, found.id)
        XCTAssertEqual(waiting.title, "M31, named again", "as it reads here now")

        // Its item removed here since: nothing of it is left to choose, and
        // it is not listed (plan 95 F18; it was, with the words it was found
        // with, and its choices did nothing).
        await a.drop(key)
        let later = await syncA.status()
        XCTAssertTrue(later.conflicts.isEmpty, "\(later.conflicts)")
    }

    /// Plan 95 D21: a note cleared there and changed here waits whole. Typed
    /// again here, in the note the clear left empty, it keeps what the person
    /// did not type again; it lost it, the new note's empty rating in its place.
    func testAWholeNoteKeptCurrentKeepsWhatWasNotTypedAgain() throws {
        let waited: JSONValue = .object(["text": .string("from A"), "rating": .int(3), "tags": .array([.string("x")])])
        let waiting = SyncConflict(kind: "research", key: key, fileName: "m31.json", title: "M31", reason: .bothChanged,
                                   fields: [SyncMerge.Conflict(path: ["note"], mine: waited, theirs: nil)],
                                   otherDevice: "Lab Mac", otherChangedAt: nil, at: Date())
        let base: [String: JSONValue] = ["recordKey": .string(key)]
        var typed = base
        typed["note"] = .object(["text": .string("typed again"), "rating": .int(0), "tags": .array([])])
        let carried = try XCTUnwrap(CollectionSync.carried(waiting, typed: typed, base: base, now: base))
        XCTAssertEqual(carried.fields, [SyncMerge.Conflict(
            path: ["note"], mine: .object(["text": .string("typed again"), "rating": .int(3), "tags": .array([.string("x")])]),
            theirs: nil)])

        // Typed nowhere since: it waits as it was.
        XCTAssertEqual(CollectionSync.carried(waiting, typed: base, base: base, now: base)?.fields, waiting.fields)

        // The other way: cleared here, changed there, and the text typed
        // again here in the note the change brought back. The clear of the
        // fields not typed again still waits.
        let changed: JSONValue = .object(["text": .string("from B"), "rating": .int(3), "tags": .array([.string("x")])])
        let clearHere = SyncConflict(kind: "research", key: key, fileName: "m31.json", title: "M31", reason: .bothChanged,
                                     fields: [SyncMerge.Conflict(path: ["note"], mine: nil, theirs: changed)],
                                     otherDevice: "Lab Mac", otherChangedAt: nil, at: Date())
        var taken = base, retyped = base
        taken["note"] = changed
        retyped["note"] = .object(["text": .string("typed here"), "rating": .int(3), "tags": .array([.string("x")])])
        let once = try XCTUnwrap(CollectionSync.carried(clearHere, typed: retyped, base: taken, now: taken))
        XCTAssertEqual(once.fields, [SyncMerge.Conflict(
            path: ["note"], mine: .object(["text": .string("typed here"), "rating": .int(0), "tags": .array([])]), theirs: changed)])

        // Typed again after that sync wrote it: the clear of the rating still waits.
        var tagged = retyped
        tagged["note"] = .object(["text": .string("typed here"), "rating": .int(3), "tags": .array([.string("y")])])
        XCTAssertEqual(CollectionSync.carried(once, typed: tagged, base: retyped, now: retyped)?.fields, [SyncMerge.Conflict(
            path: ["note"], mine: .object(["text": .string("typed here"), "rating": .int(0), "tags": .array([.string("y")])]),
            theirs: changed)])
    }

    /// Plan 95 G23: a rating waiting, the note cleared there and taken here,
    /// then a text typed in a new note. The new note's rating, 0, was not
    /// typed: this Mac's rating still waits, against storage's.
    func testAFieldANewStructureStartsWithIsNotTypedAgain() throws {
        let waiting = SyncConflict(kind: "research", key: key, fileName: "m31.json", title: "M31", reason: .bothChanged,
                                   fields: [SyncMerge.Conflict(path: ["note", "rating"], mine: .int(16), theirs: nil)],
                                   otherDevice: "Lab Mac", otherChangedAt: nil, at: Date())
        let cleared: [String: JSONValue] = ["recordKey": .string(key)]
        var typed = cleared
        typed["note"] = .object(["text": .string("typed here"), "rating": .int(0), "tags": .array([])])
        XCTAssertEqual(CollectionSync.carried(waiting, typed: typed, base: cleared, now: typed)?.fields,
                       [SyncMerge.Conflict(path: ["note", "rating"], mine: .int(16), theirs: .int(0))])

        // A rating typed in it: that is this Mac's side now.
        typed["note"] = .object(["text": .string("typed here"), "rating": .int(4), "tags": .array([])])
        XCTAssertEqual(CollectionSync.carried(waiting, typed: typed, base: cleared, now: cleared)?.fields,
                       [SyncMerge.Conflict(path: ["note", "rating"], mine: .int(4), theirs: nil)])
    }

    /// Plan 95 D23: what is there made from this device's write or from one
    /// that took its place, not known which. What the write left as its
    /// parent had it merges from that; what it changed is asked where the
    /// two differ, a field one side cleared too.
    func testAnUncertainBaseAsksWhatTheWriteChanged() {
        let made: [String: JSONValue] = ["record": .object(["text": .string("e04"), "rating": .int(15), "tags": .array([.string("g")])])]
        let created = CollectionSync.uncertain(SyncBase(rev: 1, hash: "w", content: made))
        let cleared: [String: JSONValue] = ["record": .object(["rating": .int(19), "tags": .array([.string("g")])])]
        let result = SyncMerge.merge(base: created.content, mine: made, theirs: cleared)
        XCTAssertEqual(result.merged, cleared, "storage's stays")
        XCTAssertEqual(result.conflicts.map(\.path), [["record", "rating"], ["record", "text"]])

        // A write that changed the rating only: the text merges from its parent.
        let parent: [String: JSONValue] = ["record": .object(["text": .string("e01"), "rating": .int(12), "tags": .array([])])]
        let rated: [String: JSONValue] = ["record": .object(["text": .string("e01"), "rating": .int(15), "tags": .array([])])]
        var written = SyncBase(rev: 2, hash: "w", content: rated)
        written.parent = SyncBase(rev: 1, hash: "p", content: parent).asParent
        let typedThere: [String: JSONValue] = ["record": .object(["text": .string("e09"), "rating": .int(15), "tags": .array([])])]
        let again = SyncMerge.merge(base: CollectionSync.uncertain(written).content, mine: rated, theirs: typedThere)
        XCTAssertEqual(again.merged, typedThere)
        XCTAssertTrue(again.conflicts.isEmpty, "\(again.conflicts)")
        let ratedThere: [String: JSONValue] = ["record": .object(["text": .string("e01"), "rating": .int(19), "tags": .array([])])]
        XCTAssertEqual(SyncMerge.merge(base: CollectionSync.uncertain(written).content, mine: rated, theirs: ratedThere)
            .conflicts.map(\.path), [["record", "rating"]])
    }

    /// Plan 95 G25: a note made again by one field — the other device's
    /// text chosen in a note cleared here — reads its other fields as a new
    /// note has them.
    func testANoteMadeByOneFieldReadsItsOthersEmpty() throws {
        let note = try JSONDecoder().decode(ResearchItem.Note.self, from: Data(#"{"text":"from B"}"#.utf8))
        XCTAssertEqual(note, ResearchItem.Note(text: "from B", rating: 0, tags: []))
        let whole = try JSONDecoder().decode(ResearchItem.Note.self, from: Data(#"{"text":"t","rating":3,"tags":["x"]}"#.utf8))
        XCTAssertEqual(whole, ResearchItem.Note(text: "t", rating: 3, tags: ["x"]))
    }

    /// Plan 95 G21: what is there counts no writes of this base, and says it
    /// was made from an older revision: not from this one, nor after it.
    func testARevisionMadeFromAnOlderOneIsNotMadeFromThisOne() {
        let base = SyncBase(rev: 2, hash: "b2", content: nil)
        func there(base: Int, baseHash: String = "b1", writes: [String: Int] = ["A": 1, "~1.b1": 1]) -> SyncRevision {
            SyncRevision(rev: base + 1, base: base, baseHash: baseHash, device: "A", deviceName: "A", hash: "h", writes: writes)
        }
        XCTAssertNil(base.leads(to: there(base: 1)), "its writes cannot tell")
        XCTAssertTrue(base.isOlder(than: there(base: 1)), "made from rev 1, older than this rev 2")
        XCTAssertFalse(base.isOlder(than: there(base: 2, baseHash: "other")), "made from a rev 2: from this one, or one of its number")
        XCTAssertFalse(base.isOlder(than: there(base: 4)), "made from a later one: maybe after this one")
        // Its writes tell: they decide.
        var counted = base
        counted.writes = ["B": 1]
        XCTAssertFalse(counted.isOlder(than: there(base: 1)))
    }

    // MARK: - Chosen either way

    func testKeepingThisMacsSendsItAsANewRevision() async throws {
        let (remote, _, model, a, b, syncB, conflict) = try await bothChanged()
        let before = try await revision(remote)
        await model.resolve(conflict.id, choosing: .mine)?.value
        let after = try await revision(remote)
        XCTAssertEqual(after.rev, before.rev + 1, "written as a new revision")
        let onA = await a.records[key]?.note?.text
        XCTAssertEqual(onA, "from A")
        XCTAssertTrue(model.conflicts.isEmpty, "not asked again")
        await syncB.sync(.asked)
        let onB = await b.records[key]?.note?.text
        XCTAssertEqual(onB, "from A", "and every device has it")
    }

    func testKeepingTheOthersWritesNothing() async throws {
        let (remote, _, model, a, _, _, conflict) = try await bothChanged()
        let before = try await revision(remote)
        await model.resolve(conflict.id, choosing: .theirs)?.value
        let after = try await revision(remote)
        XCTAssertEqual(after, before, "storage's is already every device's")
        let onA = await a.records[key]?.note?.text
        XCTAssertEqual(onA, "from B")
        XCTAssertTrue(model.conflicts.isEmpty)
    }

    /// Removed here, changed there: it came back. Remove It removes it
    /// everywhere; OK keeps it, writing nothing.
    func testARemovalNoticeRemovesItOrKeepsIt() async throws {
        let top: URL = directory
        defer { directory = top }
        for removing in [true, false] {
            // Each pass its own devices: nothing kept from the one before.
            directory = top.appendingPathComponent(removing ? "removing" : "keeping", isDirectory: true)
            let (remote, _, model, a, b, syncB) = await devices()
            await b.set(item(note: "changed on B"))
            await syncB.sync(.changed)
            await a.drop(key)
            await model.run(.changed)?.value
            let conflict = try XCTUnwrap(model.conflicts.first)
            XCTAssertEqual(conflict.reason, .removedHere)
            let before = try await revision(remote)
            await model.resolve(conflict.id, choosing: removing ? conflict.removing : conflict.keeping)?.value
            XCTAssertTrue(model.conflicts.isEmpty)
            await syncB.sync(.asked)
            let onA = await a.records[key], onB = await b.records[key]
            if removing {
                XCTAssertNil(onA, "removed here")
                XCTAssertNil(onB, "and on the other device")
            } else {
                XCTAssertEqual(onA?.note?.text, "changed on B", "kept, with its change")
                XCTAssertEqual(onB?.note?.text, "changed on B")
                let after = try await revision(remote)
                XCTAssertEqual(after, before, "nothing written")
            }
        }
    }

    // MARK: - For an assistant

    private var context: AIToolContext { AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(), budget: ProposalBudget()) }

    private func conflict(_ reason: SyncConflict.Reason, kind: String = "research") -> SyncConflict {
        SyncConflict(kind: kind, key: key, fileName: "m31.json", title: "the Research record M31", reason: reason,
                     fields: reason == .bothChanged
                        ? [SyncMerge.Conflict(path: ["note", "text"], mine: .string("from A"), theirs: .string("from B"))] : [],
                     otherDevice: "Lab Mac", otherChangedAt: nil, at: Date())
    }

    private func proposed(_ conflict: SyncConflict, _ choice: String) async throws -> PendingProposal {
        let plan = try await ResolveSyncConflictTool(conflicts: { [conflict] })
            .plan(.init(id: conflict.id, choice: choice), context: context)
        return PendingProposal(toolName: "resolve_sync_conflict", kind: plan.kind, summary: plan.summary,
                               payload: plan.payload, origin: .external(clientID: "t"))
    }

    func testTheListSaysEachSideAndWhatEachChoiceDoes() async throws {
        let one = conflict(.bothChanged)
        let out = try await ListSyncConflictsTool(conflicts: { [one] }).handle(.init(), context: context)
        let listed = try XCTUnwrap(out.conflicts.first)
        XCTAssertEqual(listed.id, "research/m31.json")
        XCTAssertEqual(listed.reason, "bothChanged")
        XCTAssertEqual(listed.otherDevice, "Lab Mac")
        XCTAssertEqual(listed.fields.first?.field, "note.text")
        XCTAssertEqual(listed.fields.first?.thisMac, .string("from A"))
        XCTAssertEqual(listed.fields.first?.storage, .string("from B"))
        XCTAssertTrue(listed.mine.hasPrefix("Keep This Mac's"), listed.mine)
        XCTAssertTrue(listed.says.contains("Lab Mac"), listed.says)
    }

    func testAChoiceIsProposedAsTheKindOfWhatItDoes() async throws {
        let keep = try await proposed(conflict(.bothChanged), "mine")
        XCTAssertEqual(ChangeCatalog.kind(of: keep), .notesAndSaved)
        XCTAssertTrue(keep.summary.contains("Keep This Mac's"), keep.summary)
        let remove = try await proposed(conflict(.removedHere), "mine")
        XCTAssertEqual(ChangeCatalog.kind(of: remove), .removeNotesAndSaved, "a choice that removes is a removal")
        let ok = try await proposed(conflict(.removedHere), "theirs")
        XCTAssertEqual(ChangeCatalog.kind(of: ok), .notesAndSaved)
        let guide = try await proposed(conflict(.bothChanged, kind: "guides"), "mine")
        XCTAssertEqual(ChangeCatalog.kind(of: guide), .standingInstruction, "what every assistant is told always waits")
    }

    func testAnUnknownConflictOrChoiceIsRefusedWhenAsked() async throws {
        let tool = ResolveSyncConflictTool(conflicts: { [] })
        do {
            _ = try await tool.plan(.init(id: "research/gone.json", choice: "mine"), context: context)
            XCTFail("refused")
        } catch {
            XCTAssertTrue("\(error)".contains("list_sync_conflicts"), "\(error)")
        }
        let one = conflict(.bothChanged)
        do {
            _ = try await ResolveSyncConflictTool(conflicts: { [one] }).plan(.init(id: one.id, choice: "both"), context: context)
            XCTFail("refused")
        } catch {
            XCTAssertTrue("\(error)".contains("mine or theirs"), "\(error)")
        }
    }

    func testListStorageKindsCountsTheConflicts() {
        var status = StorageSync.Status(hasStorage: true, hasManifest: true, kinds: [], lastSync: nil, lastFailure: nil, running: false)
        status.kinds = [StorageSync.KindStatus(id: "research", declared: true, folder: ".verbinal/research", items: 1, bytes: 1,
                                               lastSync: nil, imported: 0, sent: 0, note: nil, failure: nil)]
        status.conflicts = [conflict(.bothChanged), conflict(.removedHere, kind: "workflows")]
        let out = StorageKindsOut(status)
        XCTAssertEqual(out.conflicts, 2)
        XCTAssertEqual(out.kinds.first?.conflicts, 1)
    }
}

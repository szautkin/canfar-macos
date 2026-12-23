// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

// The oracle of the sync across Macs (O1): the collections it drives, and a Mac.

// MARK: - The collections the oracle drives (D16)

/// Which collection a history drives.
enum SyncCollectionWorld: String, CaseIterable, Sendable {
    /// Research's notes: the person clears a note whole.
    case research
    /// A record kind's records, as saved queries, workflows or bookmarks
    /// keep theirs: each field cleared on its own.
    case records

    /// What an item's fields are under, in its file.
    static let prefixes: Set<String> = ["note", "record"]

    var id: String { self == .research ? "research" : "savedQueries" }
    var folder: String { self == .research ? ".verbinal/research" : ".verbinal/queries" }

    var manifest: Data {
        Data(#"{ "format": "verbinal.vospace-manifest", "version": 1, "kinds": { "\#(id)": { "folder": "\#(folder)", "format": 1, "since": "2026-10-17T12:00:00Z" } } }"#.utf8)
    }

    /// An item's file as storage holds it.
    func stored(_ data: Data) -> SyncEnd.Stored {
        switch self {
        case .research:
            guard let item = try? ResearchItem.decode(data) else { return unreadable(data) }
            return item.removedAt != nil ? .removed : FieldValue.fields(of: item).map(SyncEnd.Stored.item) ?? unreadable(data)
        case .records:
            guard let item = try? SyncRecord<OracleRecord>.decode(data) else { return unreadable(data) }
            return item.removedAt != nil ? .removed : FieldValue.fields(of: item.record).map(SyncEnd.Stored.item) ?? unreadable(data)
        }
    }

    /// A file the sync left that cannot be read is not "no item", which would satisfy a removal.
    private func unreadable(_ data: Data) -> SyncEnd.Stored {
        XCTFail("The world: storage holds a file that cannot be read: \(String(decoding: data.prefix(300), as: UTF8.self))")
        return .absent
    }
}

/// The record the record world keeps: the text and rating are gone when
/// cleared, the tags empty, as the kinds keep theirs; the date inside it,
/// bookkeeping, as theirs.
struct OracleRecord: Codable, Equatable, Sendable {
    var id: String
    var text: String?
    var rating: Int?
    var tags: [String]
    var changedAt: Date
}

/// One Mac's collection, as the oracle drives it.
protocol OracleStore: AnyObject, Sendable {
    /// The kind the Mac's sync drives.
    var kind: any StorageKind { get }
    /// The item's fields, as read; nil, no item.
    func fields(_ key: String) async -> [SyncField: FieldValue]?
    /// Mac A makes item `item` with these values.
    func make(_ item: Int, key: String, _ values: [SyncField: FieldValue], at date: Date) async
    /// The person types `value` in `field`.
    func type(_ value: FieldValue, in field: SyncField, of key: String, at date: Date) async
    /// The person clears `fields`: Research's note whole, a record's one field.
    func clear(_ fields: [SyncField], of key: String, at date: Date) async
    func drop(_ key: String) async
    /// What 1.4.3 kept here (plan 95 tier 2).
    func forgetWriteCounts() async
}

/// Research's notes.
final class ResearchStore: OracleStore {
    let research = StorageSyncTests.FakeResearch(dropsEmptyNotes: true)
    let kind: any StorageKind

    init(now: @escaping @Sendable () -> Date) {
        var kind = CollectionKind(id: SyncCollectionWorld.research.id, defaultFolder: SyncCollectionWorld.research.folder,
                                  collection: research)
        kind.now = now
        self.kind = kind
    }

    func fields(_ key: String) async -> [SyncField: FieldValue]? { FieldValue.fields(of: await research.records[key]) }

    func make(_ item: Int, key: String, _ values: [SyncField: FieldValue], at date: Date) async {
        var note = ResearchItem.Note(text: "", rating: 0, tags: [])
        for (field, value) in values { value.set(field, in: &note) }
        await research.set(ResearchItem(
            recordKey: key, changedAt: date,
            details: .init(publisherID: key, collection: "ORACLE", observationID: "oracle-\(item)", targetName: "M\(31 + item)",
                           instrument: "MegaPrime", filter: "r", ra: "", dec: "", startDate: "", calLevel: "2"),
            note: note))
    }

    func type(_ value: FieldValue, in field: SyncField, of key: String, at date: Date) async {
        guard var item = await research.records[key] else { return }
        // A cleared note, typed in again: a new one, its other fields empty.
        var note = item.note ?? ResearchItem.Note(text: "", rating: 0, tags: [])
        value.set(field, in: &note)
        item.note = note
        item.changedAt = date
        await research.set(item)
    }

    func clear(_ fields: [SyncField], of key: String, at date: Date) async {
        guard var item = await research.records[key] else { return }
        item.note = nil
        item.changedAt = date
        await research.set(item)
    }

    func drop(_ key: String) async { await research.drop(key) }

    func forgetWriteCounts() async { await research.forgetWriteCounts() }
}

/// A record kind's records, through `RecordCollection`, as the kinds sync.
@MainActor
final class RecordStore: OracleStore {
    /// The records, where the collection's closures read and keep them.
    @MainActor
    private final class Records {
        var all: [String: OracleRecord] = [:]
    }

    private let records = Records()
    nonisolated let kind: any StorageKind

    init(now: @escaping @Sendable () -> Date) {
        let records = self.records
        var kind = CollectionKind(
            id: SyncCollectionWorld.records.id, defaultFolder: SyncCollectionWorld.records.folder,
            collection: RecordCollection<OracleRecord>(
                records: { Array(records.all.values) }, key: \.id, changedAt: \.changedAt,
                keep: { records.all[$0.id] = $0 }, remove: { records.all[$0] = nil },
                title: { "the record \($0.id)" }))
        kind.now = now
        self.kind = kind
    }

    func fields(_ key: String) async -> [SyncField: FieldValue]? { FieldValue.fields(of: records.all[key]) }

    func make(_ item: Int, key: String, _ values: [SyncField: FieldValue], at date: Date) async {
        var record = OracleRecord(id: key, text: nil, rating: nil, tags: [], changedAt: date)
        for (field, value) in values { Self.set(value, field, in: &record) }
        records.all[key] = record
    }

    func type(_ value: FieldValue, in field: SyncField, of key: String, at date: Date) async {
        guard var record = records.all[key] else { return }
        Self.set(value, field, in: &record)
        record.changedAt = date
        records.all[key] = record
    }

    func clear(_ fields: [SyncField], of key: String, at date: Date) async {
        guard var record = records.all[key] else { return }
        for field in fields { Self.set(.asRead, field, in: &record) }
        record.changedAt = date
        records.all[key] = record
    }

    func drop(_ key: String) async { records.all[key] = nil }

    /// The records keep no copy of what storage said: nothing to forget.
    func forgetWriteCounts() async {}

    private static func set(_ value: FieldValue, _ field: SyncField, in record: inout OracleRecord) {
        switch (value, field) {
        case (.text(let text), _): record.text = text
        case (.rating(let rating), _): record.rating = rating
        case (.tags(let tags), _): record.tags = tags
        case (.cleared, .text): record.text = nil
        case (.cleared, .rating): record.rating = nil
        case (.cleared, .tags): record.tags = []
        }
    }
}

/// One Mac: its collection, its sync, and its state file, kept across relaunches.
final class OracleMac {
    let store: any OracleStore
    let remote: GatedRemote
    let stateFile: URL
    let clock: WorldClock
    let shift: TimeInterval
    private(set) var sync: StorageSync

    init(_ index: Int, store: any OracleStore, storage: OracleStorage, gate: CallGate, clock: WorldClock, shift: TimeInterval,
         directory: URL) {
        self.store = store
        remote = GatedRemote(storage: storage, gate: gate, mac: index)
        stateFile = directory.appendingPathComponent("state-\(SyncStep.name(index)).json")
        self.clock = clock
        self.shift = shift
        sync = Self.launch(store.kind, remote, stateFile, clock, shift)
    }

    func now() -> Date { clock.now(shift) }

    func relaunch() { sync = Self.launch(store.kind, remote, stateFile, clock, shift) }

    private static func launch(_ kind: any StorageKind, _ remote: GatedRemote, _ stateFile: URL,
                               _ clock: WorldClock, _ shift: TimeInterval) -> StorageSync {
        StorageSync(remote: remote, catalog: StorageKindCatalog(kinds: [kind]), stateFile: stateFile, now: { clock.now(shift) })
    }
}

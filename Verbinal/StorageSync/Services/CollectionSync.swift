// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// What every collection shares.
enum CollectionSync {
    /// Said when `.verbinal` is readable by anyone: nothing moves until it is not.
    static let publicNote = "Your work is not synced while .verbinal is readable by anyone; make it private in Storage"
    private static let basePrefix = "base:"

    /// Fields that only say when something changed: storage's stays, and the
    /// person is not asked about them.
    static func isBookkeeping(_ path: [String]) -> Bool {
        ["changedAt", "modifiedAt", "savedAt", "updatedAt"].contains(path.last ?? "")
    }

    // MARK: Bases, in the kind's memory

    /// The bases kept in `memory`; one a build before revisions kept — the
    /// item's content hash under its name — is a base whose revision is not known.
    static func bases(from memory: [String: String]) -> [String: SyncBase] {
        var bases: [String: SyncBase] = [:]
        for (key, value) in memory {
            if key.hasPrefix(basePrefix) {
                let name = String(key.dropFirst(basePrefix.count))
                if let base = try? JSONDecoder().decode(SyncBase.self, from: Data(value.utf8)) { bases[name] = base }
            } else if !key.contains(":"), bases[key] == nil {
                bases[key] = SyncBase(rev: nil, hash: value, content: nil)
            }
        }
        return bases
    }

    static func memory(of bases: [String: SyncBase]) -> [String: String] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var memory: [String: String] = [:]
        for (name, base) in bases {
            if let data = try? encoder.encode(base) { memory[basePrefix + name] = String(decoding: data, as: UTF8.self) }
        }
        return memory
    }

    static func base<Item: SyncItem>(of item: Item) -> SyncBase {
        let revision = SyncRevision(of: item)
        return SyncBase(rev: revision.rev, hash: item.content, content: content(of: item), removed: item.removedAt != nil,
                        writes: revision.writes.isEmpty ? nil : revision.writes)
    }

    // MARK: Items as JSON

    /// What an item says, as JSON, without its envelope: what is merged.
    static func content<Item: SyncItem>(of item: Item) -> [String: JSONValue] {
        guard case .object(let object)? = try? JSONDecoder().decode(JSONValue.self, from: item.encoded()) else { return [:] }
        return object.filter { !SyncRevision.envelope.contains($0.key) }
    }

    /// `item` with `revision` beside what it says.
    static func encoded<Item: SyncItem>(_ item: Item, with revision: SyncRevision) -> Data {
        guard case .object(var object)? = try? JSONDecoder().decode(JSONValue.self, from: item.encoded()) else {
            return item.encoded()
        }
        for (key, value) in revision.json { object[key] = value }
        return (try? SyncCoding.encoder(pretty: true).encode(JSONValue.object(object))) ?? item.encoded()
    }

    /// An item saying `content`, with `from`'s envelope and the fields it
    /// keeps that this build does not know; nil when it does not decode.
    static func item<Item: SyncItem>(_ type: Item.Type, from: Item?, content: [String: JSONValue], changedAt: Date,
                                     key: String? = nil, fileName: String? = nil) -> Item? {
        var object: [String: JSONValue] = [:]
        if let from, case .object(let whole)? = try? JSONDecoder().decode(JSONValue.self, from: from.encoded()) {
            object = whole.filter { SyncRevision.envelope.contains($0.key) && !SyncRevision.fields.contains($0.key) }
        }
        for (field, value) in content { object[field] = value }
        object["changedAt"] = .string(StorageDates.format(changedAt))
        if object["format"] == nil { object["format"] = .int(Item.format) }
        guard let data = try? JSONEncoder().encode(JSONValue.object(object)), let item = try? Item.decode(data),
              fileName.map({ item.fileName == $0 }) ?? true else { return nil }
        return item
    }

    /// The value at `path` in `object`; nil when it is not there.
    static func value(at path: ArraySlice<String>, in object: [String: JSONValue]) -> JSONValue? {
        guard let key = path.first else { return nil }
        if path.count == 1 { return object[key] }
        guard case .object(let inner)? = object[key] else { return nil }
        return value(at: path.dropFirst(), in: inner)
    }

    /// A conflict waiting for the person, kept current (plan 95 D8): a
    /// field typed again here since the last sync (`typed` differs from the
    /// base `before`) shows what was typed; one storage changed again, taken
    /// here (the base `after` differs), shows storage's. A field whose two
    /// sides came to agree is no longer asked; nil when none is.
    static func carried(_ waiting: SyncConflict, typed: [String: JSONValue]?, base before: [String: JSONValue]?,
                        now after: [String: JSONValue]?) -> SyncConflict? {
        guard let before else { return waiting }
        var fields: [SyncMerge.Conflict] = []
        for field in waiting.fields {
            let path = field.path[...]
            let was = value(at: path, in: before)
            var mine = field.mine, theirs = field.theirs
            if let typed, value(at: path, in: typed) != was {
                mine = value(at: path, in: typed)
            } else if let after, value(at: path, in: after) != was {
                theirs = value(at: path, in: after)
            }
            if mine != theirs { fields.append(SyncMerge.Conflict(path: field.path, mine: mine, theirs: theirs)) }
        }
        return fields.isEmpty ? nil : waiting.with(fields: fields)
    }

    /// The fields a device took from other devices' writes since
    /// `line[index]` and has not changed itself since: its own writes hold
    /// one more of its writes than the one before; `typed` is what it has
    /// now. Nil when a revision's content is not kept.
    static func imported(since index: Int, in line: [SyncBase], device: String,
                         typed: [String: JSONValue]) -> Set<[String]>? {
        guard line.indices.contains(index) else { return nil }
        var imported: Set<[String]> = []
        for step in stride(from: index, to: 0, by: -1) {
            guard let older = line[step].content, let newer = line[step - 1].content else { return nil }
            let paths = changedPaths(older, newer)
            if !device.isEmpty, (line[step - 1].writes?[device] ?? 0) > (line[step].writes?[device] ?? 0) {
                imported.subtract(paths)
            } else {
                imported.formUnion(paths)
            }
        }
        guard let had = line.first?.content else { return nil }
        imported.subtract(changedPaths(had, typed))
        return imported
    }

    /// The paths of the fields that differ between `one` and `other`.
    static func changedPaths(_ one: [String: JSONValue], _ other: [String: JSONValue],
                             at prefix: [String] = []) -> [[String]] {
        Set(one.keys).union(other.keys).sorted().flatMap { key -> [[String]] in
            if case .object(let inner)? = one[key], case .object(let otherInner)? = other[key] {
                return changedPaths(inner, otherInner, at: prefix + [key])
            }
            return one[key] == other[key] ? [] : [prefix + [key]]
        }
    }

    /// Puts `value` at `path` in `object`; nil removes it.
    static func set(_ value: JSONValue?, at path: ArraySlice<String>, in object: inout [String: JSONValue]) {
        guard let key = path.first else { return }
        if path.count == 1 {
            object[key] = value
            return
        }
        var inner: [String: JSONValue] = [:]
        if case .object(let existing)? = object[key] { inner = existing }
        set(value, at: path.dropFirst(), in: &inner)
        object[key] = .object(inner)
    }

    // MARK: Words for the log

    static func line(_ reason: SyncConflict.Reason) -> String {
        switch reason {
        case .bothChanged: "changed on two devices; storage's stays, this Mac's waits for the person"
        case .removedThere: "removed on another device, changed here: kept"
        case .removedHere: "removed here, changed on another device: brought back"
        }
    }

    static func why(_ reason: SyncConflict.Reason, device: String?) -> String {
        let other = device ?? "another device"
        return switch reason {
        case .bothChanged: "\(other) changed the same fields: the first to reach storage stays, and the person chooses"
        case .removedThere: "\(other) removed it while this Mac changed it: a change is never lost to a removal"
        case .removedHere: "\(other) changed it while this Mac removed it: a change is never lost to a removal"
        }
    }
}

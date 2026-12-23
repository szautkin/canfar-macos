// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O1 (SyncOracleTests): read docs/oracles.md before changing it.

import Foundation
import MCPCore
import SystemConfiguration

/// An item's history, as its file in storage says it (plan 45): which
/// revision it is, which it was made from, which device wrote it, and what
/// it says. What decides between devices — never a clock.
struct SyncRevision: Equatable, Sendable {
    /// 1 when first written, one more with each write, by any device; 0 for
    /// a file written before revisions (plan 44's).
    var rev: Int
    /// The revision it was made from.
    var base: Int
    /// What that revision said: whether it was made from this device's write.
    var baseHash: String?
    /// The installation that wrote it, and its name as the person reads it.
    var device: String?
    var deviceName: String?
    /// What it says (`SyncItem.content`).
    var hash: String
    /// How many writes of each device it was made from, by device id, its
    /// own included: a revision is made from another when it holds every
    /// write the other holds, however many writes came between (plan 95).
    /// Empty when written by a build before them.
    var writes: [String: Int] = [:]

    /// The fields an item carries for its history.
    static let fields: Set<String> = ["rev", "base", "baseHash", "device", "deviceName", "hash", "writes"]
    /// What is not an item's own content: its history and dates. Its key and
    /// format, the same on every device, stay in it.
    static let envelope: Set<String> = fields.union(["changedAt", "removedAt"])

    init(rev: Int, base: Int, baseHash: String?, device: String?, deviceName: String?, hash: String,
         writes: [String: Int] = [:]) {
        self.rev = rev
        self.base = base
        self.baseHash = baseHash
        self.device = device
        self.deviceName = deviceName
        self.hash = hash
        self.writes = writes
    }

    /// As `item` says it; a file without one is revision 0.
    init(of item: some SyncItem) {
        let stored = item.stored ?? [:]
        func string(_ key: String) -> String? { if case .string(let value)? = stored[key] { value } else { nil } }
        rev = stored["rev"]?.integer ?? 0
        base = stored["base"]?.integer ?? 0
        baseHash = string("baseHash")
        device = string("device")
        deviceName = string("deviceName")
        // A client that does not keep the hash: what the item says is what counts.
        hash = item.content
        if case .object(let object)? = stored["writes"] {
            writes = object.compactMapValues(\.integer)
        }
    }

    /// Whether every write `writes` counts is in `other`: what is there
    /// was made from it. Nil when either does not say.
    static func within(_ writes: [String: Int]?, _ other: [String: Int]) -> Bool? {
        guard let writes, !writes.isEmpty, !other.isEmpty else { return nil }
        return writes.allSatisfy { device, count in (other[device] ?? 0) >= count }
    }

    /// The entry in `writes` that stands for a revision a build before
    /// write counts wrote (1.4.1–1.4.3). The first counted write made from
    /// it carries it, and every write after: a device whose base is that
    /// revision knows what is there was made from it (plan 95 G4).
    static func uncounted(rev: Int, hash: String) -> String { "~\(rev).\(hash.prefix(16))" }

    /// Whether `other` was made from the revision `rev`, `hash`, with
    /// `writes`: by its counts; for a revision a build before counted none,
    /// by its own entry — and when that is not there, not known (nil).
    static func made(from writes: [String: Int]?, rev: Int?, hash: String, into other: [String: Int]) -> Bool? {
        if let writes, !writes.isEmpty { return within(writes, other) }
        guard let rev, other[uncounted(rev: rev, hash: hash)] != nil else { return nil }
        return true
    }

    /// Its fields, to write beside the item's own.
    var json: [String: JSONValue] {
        var out: [String: JSONValue] = ["rev": .int(rev), "base": .int(base), "hash": .string(hash)]
        if let baseHash { out["baseHash"] = .string(baseHash) }
        if let device { out["device"] = .string(device) }
        if let deviceName { out["deviceName"] = .string(deviceName) }
        if !writes.isEmpty { out["writes"] = .object(writes.mapValues { .int($0) }) }
        return out
    }
}

/// Which installation of Verbinal this is, for an item's history: an id kept
/// with this device's sync state, and the Mac's name.
struct SyncDevice: Codable, Equatable, Sendable {
    let id: String
    let name: String

    static let unknown = SyncDevice(id: "", name: "")

    static func new() -> SyncDevice {
        // The computer's name as set, without the name lookups `Host` waits on.
        let name = SCDynamicStoreCopyComputerName(nil, nil) as String?
        return SyncDevice(id: UUID().uuidString, name: name ?? String(localized: "This Mac"))
    }
}

/// What this device keeps of an item between syncs (plan 45): its base —
/// the revision it last synced and what that said, whole, for the merge —
/// and, while its own write is not yet seen standing, what it was made from.
struct SyncBase: Codable, Equatable, Sendable {
    /// Nil: kept by a build before revisions — storage's copy is read.
    var rev: Int?
    var hash: String
    /// The item without its envelope; nil when not kept.
    var content: [String: JSONValue]?
    var removed = false
    /// This device's own write, not yet seen standing in storage.
    var mine = false
    /// What that write was made from: the merge's base should another
    /// device's write have taken its place unseen.
    var parent: Parent?
    /// Its revision's `writes`. Nil when kept by a build before them.
    var writes: [String: Int]?
    /// The revisions this device had before it, latest first, a few: the
    /// merge's base when what is there was not made from this one — its
    /// file deleted, and written again from an older copy (plan 95).
    var earlier: [Parent]?

    /// How many of them are kept.
    static let earlierKept = 4

    struct Parent: Codable, Equatable, Sendable {
        var rev: Int
        var hash: String
        var content: [String: JSONValue]?
        var removed: Bool
        var writes: [String: Int]?
    }

    var asParent: Parent { Parent(rev: rev ?? 0, hash: hash, content: content, removed: removed, writes: writes) }

    init(rev: Int?, hash: String, content: [String: JSONValue]?, removed: Bool = false, mine: Bool = false,
         parent: Parent? = nil, writes: [String: Int]? = nil) {
        self.rev = rev
        self.hash = hash
        self.content = content
        self.removed = removed
        self.mine = mine
        self.parent = parent
        self.writes = writes
    }

    init(_ parent: Parent) {
        self.init(rev: parent.rev, hash: parent.hash, content: parent.content, removed: parent.removed,
                  writes: parent.writes)
    }

    /// This one, with `had` and those before it as what came before.
    func after(_ had: SyncBase) -> SyncBase {
        var copy = self
        var seen: Set<String> = ["\(rev ?? 0)/\(hash)"]
        let kept = ([had.asParent] + (had.earlier ?? [])).filter { seen.insert("\($0.rev)/\($0.hash)").inserted }
            .prefix(Self.earlierKept).map { $0 }
        // None is nil: an empty list would hide the parent from `line`.
        copy.earlier = kept.isEmpty ? nil : kept
        return copy
    }

    /// This one and those before it, latest first.
    var line: [SyncBase] {
        [self] + (earlier ?? parent.map { [$0] } ?? []).map(SyncBase.init)
    }

    /// Where in `line` is the latest that what is there and what this
    /// device has were both made from — a revision read here once may be of
    /// another line than the one this device went on with; nil when none is
    /// known to be.
    static func common(with revision: SyncRevision, in line: [SyncBase]) -> Int? {
        for (index, candidate) in line.enumerated() {
            let ours = index == 0 ? true : line[0].writes.flatMap {
                SyncRevision.made(from: candidate.writes, rev: candidate.rev, hash: candidate.hash, into: $0)
            }
            switch (candidate.leads(to: revision), ours) {
            case (true?, true?): return index
            case (nil, _), (_, nil): return nil
            default: continue
            }
        }
        return nil
    }

    /// Whether `revision` was made from this one; nil when it cannot be told.
    func leads(to revision: SyncRevision) -> Bool? {
        SyncRevision.made(from: writes, rev: rev, hash: hash, into: revision.writes)
    }

    /// Whether `revision`, which its writes cannot tell, says it was made
    /// from a revision older than this one: then not from this one, nor
    /// from one after it — revisions count up along a line (plan 95 G21).
    func isOlder(than revision: SyncRevision) -> Bool {
        guard leads(to: revision) == nil, let rev, revision.rev > 0 else { return false }
        return revision.base < rev
    }

    /// The count of this device's writes it and those before it hold.
    func writesOf(_ device: String) -> Int {
        (line.map(\.writes) + [parent?.writes]).compactMap { $0?[device] }.max() ?? 0
    }
}

/// A change the person decides (plan 45): a field two devices changed
/// differently, or an item one removed and the other changed.
struct SyncConflict: Codable, Equatable, Sendable, Identifiable {
    enum Reason: String, Codable, Sendable {
        /// Both changed the same fields differently: storage's stays, this Mac's waits.
        case bothChanged
        /// Removed on another device, changed here: kept, with this Mac's change.
        case removedThere
        /// Removed here, changed on another device: brought back, with its change.
        case removedHere
    }

    /// What the person chooses: this Mac's, or the other device's.
    enum Choice: String, Codable, Sendable {
        case mine, theirs
    }

    let kind: String
    let key: String
    let fileName: String
    /// The item as the person knows it: "the saved query "M31 deep"".
    let title: String
    let reason: Reason
    /// For `bothChanged`: each field, this Mac's value and storage's.
    let fields: [SyncMerge.Conflict]
    /// The other device, as its revision says it.
    let otherDevice: String?
    let otherChangedAt: Date?
    let at: Date

    var id: String { Self.id(kind: kind, fileName: fileName, reason: reason) }

    /// One row for an item's fields, and one for its removal: an item can
    /// wait for both, and neither takes the other's place (plan 95).
    static func id(kind: String, fileName: String, reason: Reason) -> String {
        reason == .bothChanged ? "\(kind)/\(fileName)" : "\(kind)/\(fileName):removed"
    }

    /// The same conflict, asking about `fields`.
    func with(fields: [SyncMerge.Conflict]) -> SyncConflict {
        SyncConflict(kind: kind, key: key, fileName: fileName, title: title, reason: reason, fields: fields,
                     otherDevice: otherDevice, otherChangedAt: otherChangedAt, at: at)
    }

    /// The same conflict, its item named anew.
    func titled(_ title: String) -> SyncConflict {
        SyncConflict(kind: kind, key: key, fileName: fileName, title: title, reason: reason, fields: fields,
                     otherDevice: otherDevice, otherChangedAt: otherChangedAt, at: at)
    }
}

extension SyncConflict {
    /// Whether choosing `choice` may change this Mac's copy, which the next
    /// sync sends: this Mac's values over storage's; storage's back over
    /// what was typed here since (plan 95 D8); or a removal after all.
    func changes(choosing choice: Choice) -> Bool {
        switch (reason, choice) {
        case (.bothChanged, _), (.removedThere, .theirs), (.removedHere, .mine): true
        case (.removedThere, .mine), (.removedHere, .theirs): false
        }
    }

    /// Whether it removes the item, here and then on every device.
    func removes(choosing choice: Choice) -> Bool {
        reason != .bothChanged && changes(choosing: choice)
    }

    /// For a removal notice: the choice that removes it (Remove It), and
    /// the one that keeps it as it is now (OK).
    var removing: Choice { reason == .removedThere ? .theirs : .mine }
    var keeping: Choice { removing == .mine ? .theirs : .mine }
}

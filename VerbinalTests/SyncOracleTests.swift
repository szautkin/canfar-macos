// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import MCPCore
import OracleKit
@testable import Verbinal

// Plan 95 tier 1: the oracle of the sync across Macs (O1). Two or three
// Macs share one storage; the person edits, removes, relaunches and
// chooses; syncs run alone or at once, their storage calls in an order the
// history sets. The laws S1–S6 were approved by the person on 2026-12-14.
//
// The model is the person's, not the sync's: each value they typed points
// to the values they had in hand when they typed it. "Replaced by a later
// value, typed on a Mac that had it" is then a path in that graph, and no
// part of the sync's own logic (revisions, hashes, bases) is used to judge it.

enum SyncLaws {
    static let limits = [
        "One collection a history: Research's notes, or a record kind's records (a test record: its text and "
            + "rating cleared by removing them, its tags by emptying them, as the kinds keep theirs; D16). Two or "
            + "three Macs, one or two items, made on Mac A.",
        "Storage answers every call, and a write is whole.",
        "Every value the person types is new: two Macs never type the same one.",
        "A clear of a note is a value of each of its fields, and every clear says the same: an item without a note "
            + "holds any clear, a field left empty (\"\", no rating, no tags) reads as cleared, as the person "
            + "sees it, and a value typed with one clear in hand replaced them all (D20).",
    ]

    static let nothingLost = OracleLaw(
        "sync.S1.nothing-is-lost",
        "Every value the person typed on a Mac ends in storage, or a value typed later on a Mac that had it "
            + "replaced it, or it waits in a conflict shown on that Mac. A removal ends with no item in "
            + "storage, or waits as a removal notice on a Mac, as decided 3 shows it. Keep This Mac's keeps the value the Mac "
            + "has when the person chooses.",
        authority: "Plan 45, \"Writing, checked\", step 4, and decided 1; plan 95 D8 (a).", limits: limits)
    static let macsAgree = OracleLaw(
        "sync.S2.the-macs-agree",
        "Once nobody edits, and the Macs sync in turn until a round of syncs writes nothing, every "
            + "Mac's item is storage's; that round comes.",
        authority: "Plan 45's table: \"unchanged | B | changed: taken\"; plan 95 D9 (a).", limits: limits)
    static let noFalseConflict = OracleLaw(
        "sync.S3.no-false-conflict",
        "A conflict, when found, names a field two Macs changed differently from their common base: this "
            + "Mac's value was typed here, and neither value was typed with the other in hand.",
        authority: "Plan 45, decided 1 and 2; plan 95 D18 (a), D19 (a), D21 (a), D22 (a).",
        limits: limits + ["A conflict found in a sync that read the item as 1.4.3 wrote it, without write counts, is "
                          + "1.4.3's, decided by plan 45's rule: nothing in it says what it was made from (D18).",
                          "After a file is deleted in storage and written back from an older copy, a Mac that never had "
                          + "the revision that copy was made from may ask: it cannot merge from it (D19).",
                          "A clear and a change of the note are one conflict on the whole note: it is true when a field "
                          + "of it was changed apart from the clear (D21).",
                          "A conflict found where this Mac's line, back to what both were made from, goes through a "
                          + "revision 1.4.3 wrote: nothing there says whether what is there was made from it (D22). Its "
                          + "own 1.4.3 write at the line's end is one, when what is there names it nowhere."])
    static let changeBeatsRemoval = OracleLaw(
        "sync.S4.a-change-beats-a-removal",
        "An item one Mac removed stays when another changed it, and a Mac's list says it was removed.",
        authority: "Plan 45, decided 3.", limits: limits)
    static let neverAClock = OracleLaw(
        "sync.S5.never-a-clock",
        "Moving one Mac's clock by any amount changes no outcome.",
        authority: "Plan 45, \"Why the clock goes\".", limits: limits)
    static let neverDeletes = OracleLaw(
        "sync.S6.never-deletes",
        "Verbinal never deletes a file in storage.",
        authority: "Plan 45's table, its last row: \"Verbinal never deletes\".", limits: limits)
    static let choiceIsFinal = OracleLaw(
        "sync.S7.a-choice-is-final",
        "Once the person chooses on a conflict, that conflict is not shown again on that Mac: not after a sync, "
            + "not after a relaunch. A change made after the choice can make a new one.",
        authority: "Plan 45, decided 1: \"shown to the person until they choose\"; its store: \"kept on this Mac "
            + "with the sync's state\"; plan 95 D15 (a).", limits: limits)
}

// MARK: - Values

enum SyncField: String, CaseIterable, Hashable, Sendable, CustomStringConvertible {
    case text, rating, tags

    var description: String { rawValue }

    init?(path: [String]) {
        guard path.count == 2, SyncCollectionWorld.prefixes.contains(path[0]), let field = SyncField(rawValue: path[1]) else {
            return nil
        }
        self = field
    }
}

/// A field's value. Numbered values of one field are all one size, so two
/// Macs' writes of an item can be the same size. A clear is numbered too,
/// in the model; as read, every clear says the same: `cleared(0)` (D20).
enum FieldValue: Hashable, Sendable, CustomStringConvertible {
    case text(String), rating(Int), tags([String])
    case cleared(Int)

    static let asRead = FieldValue.cleared(0)

    var description: String {
        switch self {
        case .text(let text): "\"\(text)\""
        case .rating(let rating): "\(rating)"
        case .tags(let tags): "[\(tags.joined(separator: ", "))]"
        case .cleared: "cleared"
        }
    }

    var isCleared: Bool { if case .cleared = self { true } else { false } }

    /// Whether this value, as read, is `value`: itself, or a clear for any clear.
    func holds(_ value: FieldValue) -> Bool { self == value || (isCleared && value.isCleared) }

    /// An empty value reads as a clear: no value the oracle types is empty.
    var read: FieldValue {
        switch self {
        case .text(""), .rating(0), .tags([]): .asRead
        default: self
        }
    }

    static func numbered(_ number: Int, _ field: SyncField) -> FieldValue {
        switch field {
        case .text: .text(String(format: "e%02d", number))
        case .rating: .rating(10 + number)
        case .tags: .tags([String(format: "g%02d", number)])
        }
    }

    init?(_ field: SyncField, _ json: JSONValue?) {
        switch (field, json) {
        case (.text, .string(let text)?): self = FieldValue.text(text).read
        case (.rating, .int(let rating)?): self = FieldValue.rating(rating).read
        case (.tags, .array(let list)?):
            var tags: [String] = []
            for element in list {
                guard case .string(let tag) = element else { return nil }
                tags.append(tag)
            }
            self = FieldValue.tags(tags).read
        default: return nil
        }
    }

    /// A field of a note, as read; nil, no note: cleared.
    static func of(_ note: ResearchItem.Note?, _ field: SyncField) -> FieldValue {
        guard let note else { return .asRead }
        switch field {
        case .text: return FieldValue.text(note.text).read
        case .rating: return FieldValue.rating(note.rating).read
        case .tags: return FieldValue.tags(note.tags).read
        }
    }

    /// Typed in `field` of `note`: a clear empties it.
    func set(_ field: SyncField, in note: inout ResearchItem.Note) {
        switch (self, field) {
        case (.text(let text), _): note.text = text
        case (.rating(let rating), _): note.rating = rating
        case (.tags(let tags), _): note.tags = tags
        case (.cleared, .text): note.text = ""
        case (.cleared, .rating): note.rating = 0
        case (.cleared, .tags): note.tags = []
        }
    }

    /// An item's fields, as read: nil, no item; without a note, each cleared.
    static func fields(of item: ResearchItem?) -> [SyncField: FieldValue]? {
        item.map { item in Dictionary(uniqueKeysWithValues: SyncField.allCases.map { ($0, FieldValue.of(item.note, $0)) }) }
    }

    /// A record's fields, as read: one removed or empty, cleared.
    static func fields(of record: OracleRecord?) -> [SyncField: FieldValue]? {
        record.map { record in
            [.text: record.text.map { FieldValue.text($0).read } ?? .asRead,
             .rating: record.rating.map { FieldValue.rating($0).read } ?? .asRead,
             .tags: FieldValue.tags(record.tags).read]
        }
    }
}

// MARK: - Histories

enum SyncStep: Sendable, CustomStringConvertible {
    case edit(mac: Int, item: Int, field: SyncField)
    case remove(mac: Int, item: Int)
    /// The person clears the item's note: the note editor's Clear (D20);
    /// in a record, `field` (D16).
    case clear(mac: Int, item: Int, field: SyncField? = nil)
    case sync(mac: Int)
    /// Two Macs sync at once. `order` says whose storage call goes next:
    /// 0 the first Mac, 1 the second; past its end, the first Mac finishes.
    case race(first: Int, second: Int, order: [Int])
    case relaunch(mac: Int)
    /// The person's choice on the Mac's conflict `conflict`, counted round
    /// the list sorted by id: Keep This Mac's, or Keep the Other's. On a
    /// removal notice, "mine" keeps this Mac's side.
    case choose(mac: Int, conflict: Int, mine: Bool)
    case wait(milliseconds: Int)
    /// Someone deletes the item's file in storage, outside Verbinal.
    case deleteInStorage(item: Int)

    static func name(_ mac: Int) -> String { ["A", "B", "C"][mac] }

    var description: String {
        switch self {
        case let .edit(mac, item, field): "Mac \(Self.name(mac)) types a new \(field) in item \(item)"
        case let .remove(mac, item): "Mac \(Self.name(mac)) removes item \(item)"
        case let .clear(mac, item, field): "Mac \(Self.name(mac)) clears item \(item)'s \(field.map(\.rawValue) ?? "note")"
        case let .sync(mac): "Mac \(Self.name(mac)) syncs"
        case let .race(first, second, order):
            "Macs \(Self.name(first)) and \(Self.name(second)) sync at once, storage calls in the order "
                + (order.isEmpty ? "\(Self.name(first)) first" : order.map { Self.name($0 == 0 ? first : second) }.joined())
        case let .relaunch(mac): "Mac \(Self.name(mac)) relaunches"
        case let .choose(mac, conflict, mine):
            "Mac \(Self.name(mac)) chooses \(mine ? "Keep This Mac's" : "Keep the Other's") on conflict \(conflict)"
        case let .wait(milliseconds): "storage's clock moves \(milliseconds) ms"
        case let .deleteInStorage(item): "someone deletes item \(item)'s file in storage"
        }
    }
}

struct SyncHistory: Sendable, CustomStringConvertible {
    struct ClockShift: Sendable {
        let mac: Int
        let seconds: Double
    }

    var macs: Int
    var items: Int
    /// How far apart storage dates two writes, in milliseconds.
    var writeGap: Int
    var steps: [SyncStep]
    var shift: ClockShift? = nil
    /// The items were synced by Verbinal 1.4.3, which counted no writes,
    /// and then every Mac updated (plan 95 tier 2)…
    var from143 = false
    /// …after this step; 0, after the setup.
    var updatedAfter = 0
    /// The collection the history drives (D16).
    var world = SyncCollectionWorld.research

    var description: String {
        let names = (0..<macs).map(SyncStep.name).joined(separator: ", ")
        var head = "\(macs) Macs (\(names)), \(items) item\(items == 1 ? "" : "s") made on Mac A"
            + (world == .records ? ", records of a record kind" : "") + ", storage dating writes \(writeGap) ms apart"
        if from143 {
            head += ", synced by Verbinal 1.4.3 (no write counts) "
                + (updatedAfter == 0 ? "first" : "until step \(updatedAfter)") + ", then every Mac updated"
        }
        if let shift { head += ", Mac \(SyncStep.name(shift.mac))'s clock moved by \(shift.seconds) s" }
        let lines = steps.enumerated().map { "  \($0.offset + 1). \($0.element)" }
        return ([head + ":"] + (lines.isEmpty ? ["  (no steps: setup, then quiet)"] : lines)).joined(separator: "\n")
    }

    static func generator(shifting: Bool = false) -> Gen<SyncHistory> {
        Gen<SyncCollectionWorld>.element(of: SyncCollectionWorld.allCases).flatMap { world in
        Gen<Int>.int(2...3).flatMap { macs in
            Gen<Int>.int(1...2).flatMap { items in
                Gen<Int>.element(of: [1001, 1, 400, 999, 2500]).flatMap { gap in
                    step(macs: macs, items: items, world: world).array(0...20).flatMap { steps -> Gen<SyncHistory> in
                        Gen.weighted([(3, .constant(false)), (1, .constant(true))]).flatMap { from143 -> Gen<SyncHistory> in
                            Gen<Int>.int(0...(from143 ? steps.count : 0)).flatMap { updatedAfter -> Gen<SyncHistory> in
                                guard shifting else {
                                    return .constant(SyncHistory(macs: macs, items: items, writeGap: gap, steps: steps,
                                                                 from143: from143, updatedAfter: updatedAfter, world: world))
                                }
                                return Gen<Int>.int(0...(macs - 1)).flatMap { mac in
                                    Gen<Double>.element(of: [1, -1, 0.4, 10_800, -315_360_000, 315_360_000]).map { seconds in
                                        SyncHistory(macs: macs, items: items, writeGap: gap, steps: steps,
                                                    shift: ClockShift(mac: mac, seconds: seconds), from143: from143,
                                                    updatedAfter: updatedAfter, world: world)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        }
    }

    private static func step(macs: Int, items: Int, world: SyncCollectionWorld) -> Gen<SyncStep> {
        let mac = Gen<Int>.int(0...(macs - 1))
        let item = Gen<Int>.int(0...(items - 1))
        let edit = mac.flatMap { mac in
            item.flatMap { item in Gen<SyncField>.element(of: SyncField.allCases).map { SyncStep.edit(mac: mac, item: item, field: $0) } }
        }
        let race = mac.flatMap { first in
            Gen<Int>.int(1...(macs - 1)).flatMap { apart in
                Gen<Int>.int(0...1).array(0...24).map { SyncStep.race(first: first, second: (first + apart) % macs, order: $0) }
            }
        }
        let choose = mac.flatMap { mac in
            Gen<Int>.int(0...2).flatMap { index in Gen<Bool>.bool.map { SyncStep.choose(mac: mac, conflict: index, mine: !$0) } }
        }
        return Gen.weighted([
            (5, edit),
            (4, mac.map { SyncStep.sync(mac: $0) }),
            (2, race),
            (1, mac.flatMap { mac in item.map { SyncStep.remove(mac: mac, item: $0) } }),
            (1, mac.flatMap { mac in
                item.flatMap { item in
                    world == .research ? .constant(SyncStep.clear(mac: mac, item: item))
                        : Gen<SyncField>.element(of: SyncField.allCases).map { SyncStep.clear(mac: mac, item: item, field: $0) }
                }
            }),
            (1, mac.map { SyncStep.relaunch(mac: $0) }),
            (2, choose),
            (1, Gen<Int>.element(of: [300, 1200, 3_600_000]).map { SyncStep.wait(milliseconds: $0) }),
            (1, item.map { SyncStep.deleteInStorage(item: $0) }),
        ])
    }
}

/// The findings of plan 95's probes, kept as histories made by hand.
enum SyncCases {
    /// F1: a second conflict on an item, on another field, before the
    /// person chose.
    static let secondConflict = OracleCase(
        "F1: a second conflict on one item", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .text), .edit(mac: 1, item: 0, field: .text), .sync(mac: 1), .sync(mac: 0),
            .edit(mac: 0, item: 0, field: .rating), .edit(mac: 1, item: 0, field: .rating), .sync(mac: 1), .sync(mac: 0),
        ]), reaches: ["a conflict", "a second conflict on an item"])

    /// F2: B read before A wrote, and B's write of the same size lands
    /// after A read its own back, before A's sync ends. A sync makes these
    /// storage calls: list `.verbinal`, ask whether it is public, ask whether
    /// the collection's folder is, list the folder, read before writing, write,
    /// list the folder for the write's stamp, read back, list the folder again.
    static let raceOrder = [0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 0, 0, 0, 1, 1, 1, 1, 0]
    static let afterTheReadBack = OracleCase(
        "F2a: a same-size write after this Mac's read-back", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .rating), .edit(mac: 1, item: 0, field: .rating),
            .race(first: 0, second: 1, order: raceOrder),
        ]), reaches: ["a race", "a checked write overwritten"])

    /// F2 in the order of calls that found it, before a write listed the
    /// folder for its own stamp (tier 1's probes): kept for that sync, with
    /// the question each sync asks of the collection's folder since.
    static let afterTheReadBackAsFound = OracleCase(
        "F2c: F2a in the order of calls before tier 1", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .rating), .edit(mac: 1, item: 0, field: .rating),
            .race(first: 0, second: 1, order: [0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 0, 0, 1, 1, 1, 0]),
            .edit(mac: 0, item: 0, field: .text), .sync(mac: 0),
        ]), reaches: ["a race"])

    /// F2, then A changes another field of the item.
    static let thenWrittenOver = OracleCase(
        "F2b: then this Mac writes the item again", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .rating), .edit(mac: 1, item: 0, field: .rating),
            .race(first: 0, second: 1, order: raceOrder),
            .edit(mac: 0, item: 0, field: .text), .sync(mac: 0),
        ]), reaches: ["a race", "a checked write overwritten"])

    /// F3: the person types again in a field in conflict, then keeps this
    /// Mac's: D8 (a) keeps what they typed last.
    static let afterANewerEdit = OracleCase(
        "F3: Keep This Mac's after a newer edit", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .text), .edit(mac: 1, item: 0, field: .text), .sync(mac: 1), .sync(mac: 0),
            .edit(mac: 0, item: 0, field: .text), .choose(mac: 0, conflict: 0, mine: true),
        ]), reaches: ["Keep This Mac's", "a choice after a newer edit"])

    /// F4: B writes a deleted file again, the same content A last wrote;
    /// A, its write not yet seen standing, lost its common base.
    static let rewrittenAfterADelete = OracleCase(
        "F4: a deleted file written again by another Mac", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .deleteInStorage(item: 0), .edit(mac: 0, item: 0, field: .rating), .sync(mac: 1), .sync(mac: 0),
        ]), reaches: ["a file deleted in storage"])

    /// F5: A removes the item, and its file is deleted in storage before A
    /// syncs: A forgot its removal, and B wrote the item again.
    static let removedAndGone = OracleCase(
        "F5: removed here, its file gone from storage", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .remove(mac: 0, item: 0), .deleteInStorage(item: 0),
        ]), reaches: ["a file deleted in storage"])

    /// F6: two writes of one size within a second are taken as one.
    static let withinASecond = OracleCase(
        "F6: two writes of one size within a second", SyncHistory(macs: 2, items: 2, writeGap: 1, steps: [
            .deleteInStorage(item: 1), .edit(mac: 0, item: 1, field: .text),
        ]), reaches: ["a file deleted in storage"])

    /// Decided 3 both ways: removed on A while B changes it.
    static let removedWhileChanged = OracleCase(
        "a removal on A, a change on B", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .remove(mac: 0, item: 0), .edit(mac: 1, item: 0, field: .rating), .sync(mac: 0), .sync(mac: 1),
        ]), reaches: ["a removal notice"])

    /// F7: A merged B's write and wrote twice before B synced: B, seeing
    /// a revision made from one it never saw, took A's later value for a
    /// change made apart from its own.
    static let twoWritesOn = OracleCase(
        "F7: two writes on this Mac's own before it syncs", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .rating), .edit(mac: 1, item: 0, field: .text), .sync(mac: 1), .sync(mac: 0),
            .edit(mac: 0, item: 0, field: .text), .sync(mac: 0),
        ]), reaches: ["two writes on a Mac's own before it syncs"])

    /// F8: B's removal mark is deleted in storage; A, which never saw it,
    /// writes the item again, and B forgot it had removed it.
    static let markDeleted = OracleCase(
        "F8: a removal whose mark is deleted", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .sync(mac: 0), .remove(mac: 1, item: 0), .sync(mac: 1), .deleteInStorage(item: 0), .sync(mac: 1),
        ]), reaches: ["a file deleted in storage"])

    /// F9: a removal notice took the place of a field choice waiting on the
    /// same item, and the value typed in it was lost.
    static let removalBesideAChoice = OracleCase(
        "F9: a removal notice beside a field choice", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .rating), .edit(mac: 1, item: 0, field: .rating), .sync(mac: 1), .sync(mac: 0),
            .remove(mac: 1, item: 0), .sync(mac: 1), .edit(mac: 0, item: 0, field: .text), .sync(mac: 0),
        ]), reaches: ["a conflict", "a removal notice beside a field choice"])

    /// F10: A's removal, its file deleted, then B changes the item: the
    /// change wins (decided 3), and A is told.
    static let goneThenChanged = OracleCase(
        "F10: a removal, its file deleted, a change on another Mac", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .remove(mac: 0, item: 0), .deleteInStorage(item: 0), .edit(mac: 1, item: 0, field: .text), .sync(mac: 1),
        ]), reaches: ["a file deleted in storage", "a removal notice"])

    /// F21: A's own write, never seen again since (an unchanged item is not
    /// looked at), was still taken as unseen; B changed the item twice, and
    /// A, which removed it, took it back with no notice.
    static let changedTwiceThere = OracleCase(
        "F21: removed here, changed twice there", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .sync(mac: 0), .edit(mac: 1, item: 0, field: .text), .sync(mac: 1), .remove(mac: 0, item: 0),
            .edit(mac: 1, item: 0, field: .text), .sync(mac: 1),
        ]), reaches: ["a removal notice"])

    /// F11: B's file deleted, and A, which never saw B's writes, writes
    /// its older copy back: B lost its newer rating to it.
    static let staleCopyBack = OracleCase(
        "F11: an older copy written back after a delete", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 1, item: 0, field: .rating), .sync(mac: 1), .sync(mac: 1), .deleteInStorage(item: 0),
        ]), reaches: ["a file deleted in storage"])

    /// F12: the same, B's last write not yet seen standing: B merged from
    /// its own earlier write, and asked about a value typed before it.
    static let staleCopyOverTwoWrites = OracleCase(
        "F12: an older copy written back over two writes", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 1, item: 0, field: .rating), .sync(mac: 1), .edit(mac: 1, item: 0, field: .rating), .sync(mac: 1),
            .deleteInStorage(item: 0),
        ]), reaches: ["a file deleted in storage"])

    /// F13: C's tags reached B; the file is deleted, and A writes its own
    /// back with new tags. A and C typed apart, and C is asked; B, which
    /// typed nothing, is not.
    static let staleCopyOverAnImport = OracleCase(
        "F13: an older copy written back over an imported value", SyncHistory(macs: 3, items: 1, writeGap: 1001, steps: [
            .edit(mac: 2, item: 0, field: .tags), .sync(mac: 2), .sync(mac: 1), .deleteInStorage(item: 0),
            .edit(mac: 0, item: 0, field: .tags),
        ]), reaches: ["a file deleted in storage", "a conflict"])

    /// G1 (plan 95 tier 2): F13, and B typed a rating of its own: B writes,
    /// with A's tags in place of C's. That write must not say it holds C's,
    /// or C takes A's tags as made from its own, and nobody is asked.
    static let staleCopyOverAnImportBesideATypedValue = OracleCase(
        "G1: an older copy written back over an imported value, beside a value typed", SyncHistory(macs: 3, items: 1,
            writeGap: 1001, steps: [
                .edit(mac: 2, item: 0, field: .tags), .sync(mac: 2), .sync(mac: 1), .edit(mac: 1, item: 0, field: .rating),
                .deleteInStorage(item: 0), .edit(mac: 0, item: 0, field: .tags),
            ]), reaches: ["a file deleted in storage", "a conflict"])

    /// G2 (plan 95 tier 2): B has two rows waiting, a text choice on item 0
    /// and a removal notice on item 1. Choosing the removal clears item 1's
    /// rows, and only those: B's text lives in its row alone.
    static let removalChosenBesideAnotherChoice = OracleCase(
        "G2: a removal chosen beside another item's choice", SyncHistory(macs: 2, items: 2, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .text), .remove(mac: 0, item: 1), .edit(mac: 1, item: 0, field: .text),
            .edit(mac: 1, item: 1, field: .text), .race(first: 0, second: 1, order: []),
            .choose(mac: 1, conflict: 0, mine: false),
        ]), reaches: ["a race", "a removal notice", "a conflict"])

    /// G3 (plan 95 tier 2): A writes twice, and B has its second write; the
    /// file is deleted, and C, asleep since the start, writes its copy back.
    /// A merges and writes: its count of its own writes goes on from its
    /// last, not from C's copy, or B, which typed with A's text in hand,
    /// is asked about it.
    static let olderCopyUnderTwoWrites = OracleCase(
        "G3: an older copy written back under a Mac's two writes", SyncHistory(macs: 3, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .text), .sync(mac: 0), .edit(mac: 0, item: 0, field: .text), .sync(mac: 0),
            .sync(mac: 1), .deleteInStorage(item: 0), .edit(mac: 2, item: 0, field: .rating), .sync(mac: 2),
            .edit(mac: 1, item: 0, field: .text), .sync(mac: 0), .sync(mac: 1),
        ]), reaches: ["a file deleted in storage"])

    /// G4 (plan 95 tier 2): synced by 1.4.3, whose revisions count no
    /// writes; then B writes, and C on top. A's last write was its own: two
    /// writes on, it must still know what is there was made from it, or it
    /// asks about every field that differs, having typed none.
    static let twoWritesOn143Data = OracleCase(
        "G4: two writes on 1.4.3's data", SyncHistory(macs: 3, items: 1, writeGap: 1001, steps: [
            .edit(mac: 2, item: 0, field: .rating), .edit(mac: 1, item: 0, field: .text),
        ], from143: true), reaches: ["data left by 1.4.3"])

    /// G5 (plan 95 tier 2): A removed the item on 1.4.3, and then updated.
    /// Its mark is deleted in storage, B writes its copy back, and C, from
    /// B's, writes its own after another delete: same number as the mark's,
    /// not made from it. A, whose mark was its own write, is told the item
    /// came back (decided 3), not silently given it.
    static let removalOn143ThenWrittenBack = OracleCase(
        "G5: a removal made on 1.4.3, then written over", SyncHistory(macs: 3, items: 1, writeGap: 1001, steps: [
            .remove(mac: 0, item: 0), .sync(mac: 0), .deleteInStorage(item: 0), .edit(mac: 1, item: 0, field: .text),
            .sync(mac: 1), .sync(mac: 2), .deleteInStorage(item: 0), .edit(mac: 2, item: 0, field: .rating), .sync(mac: 2),
            .sync(mac: 0),
        ], from143: true, updatedAfter: 2), reaches: ["an update from 1.4.3 between steps", "a removal notice"])

    /// G6 (plan 95 tier 2): on 1.4.3, A wrote over B's write; after the
    /// update A writes again. B, two writes behind, must still know what is
    /// there was made from its own: the counted write names the 1.4.3
    /// revision it was made from, and the one that was made from.
    static let twoWritesOverA143Write = OracleCase(
        "G6: a counted write two on from a 1.4.3 write", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .text), .edit(mac: 1, item: 0, field: .rating),
            .race(first: 1, second: 0, order: []), .edit(mac: 0, item: 0, field: .rating),
        ], from143: true, updatedAfter: 4), reaches: ["an update from 1.4.3 between steps"])

    /// G7 (plan 95 tier 2, D17): on 1.4.3, with storage dating writes 1 ms
    /// apart, C writes and A writes on top, of the same size, in the same
    /// second. C's stamp, kept to the second, cannot tell them apart: after
    /// the update C reads the file once, or keeps its own older item.
    static let sameSizeInTheSecondOf143Stamp = OracleCase(
        "G7: a write of the same size in the second of a 1.4.3 stamp", SyncHistory(macs: 3, items: 1, writeGap: 1, steps: [
            .edit(mac: 0, item: 0, field: .text), .edit(mac: 0, item: 0, field: .text), .edit(mac: 0, item: 0, field: .text),
            .sync(mac: 1), .edit(mac: 2, item: 0, field: .rating), .race(first: 2, second: 0, order: []),
        ], from143: true, updatedAfter: 6), reaches: ["an update from 1.4.3 between steps", "a race"])

    /// G8 (plan 95 tier 2, D15): B chooses, and quits at once: its choice is
    /// kept with the sync's state, and not asked again.
    static let choiceThenRelaunch = OracleCase(
        "G8: a choice, then a relaunch", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .text), .edit(mac: 1, item: 0, field: .text), .sync(mac: 0), .sync(mac: 1),
            .choose(mac: 1, conflict: 0, mine: false), .relaunch(mac: 1),
        ]), reaches: ["Keep the Other's", "a relaunch"])

    /// G9 (plan 95 tier 2): B's write, made from A's, named B's own older
    /// write as its parent. On 1.4.3's data, after the file is deleted and A
    /// writes its copy back, B merges from that parent: A's rating, which B
    /// only took, looks typed on B, and B is asked about it.
    static let parentOfAMergedWrite = OracleCase(
        "G9: the parent of a merged write", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 1, item: 0, field: .text), .sync(mac: 0), .edit(mac: 0, item: 0, field: .rating),
            .wait(milliseconds: 300), .edit(mac: 0, item: 0, field: .text), .edit(mac: 0, item: 0, field: .text),
            .relaunch(mac: 0), .sync(mac: 1), .sync(mac: 0), .edit(mac: 0, item: 0, field: .rating),
            .edit(mac: 0, item: 0, field: .text), .edit(mac: 1, item: 0, field: .text), .sync(mac: 1),
            .deleteInStorage(item: 0),
        ], from143: true, updatedAfter: 14), reaches: ["an update from 1.4.3 between steps", "a file deleted in storage"])

    /// G10 (plan 95 tier 2, D19): A never had C's first write. The file is
    /// deleted, and C writes back its copy, made from that write: A cannot
    /// merge from it, and asks.
    static let baseNeverHad = OracleCase(
        "G10: a base this Mac never had", SyncHistory(macs: 3, items: 1, writeGap: 1001, steps: [
            .edit(mac: 2, item: 0, field: .rating), .sync(mac: 2), .edit(mac: 1, item: 0, field: .text), .sync(mac: 1),
            .sync(mac: 0), .deleteInStorage(item: 0), .edit(mac: 0, item: 0, field: .rating), .sync(mac: 2),
        ]), reaches: ["a file deleted in storage", "a conflict on a base this Mac never had"])

    /// G11 (D20, M022): A clears the note while its file is deleted and B
    /// writes its copy back, the same: A's clear goes onto it.
    static let clearOverACopyWrittenBack = OracleCase(
        "G11: a clear over a copy written back", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .clear(mac: 0, item: 0), .deleteInStorage(item: 0), .sync(mac: 1), .sync(mac: 0),
        ]), reaches: ["a clear", "a file deleted in storage"])

    /// G12 (D20, M022): A changes the note, B clears it; A, asked, types
    /// again, then keeps the other's: the clear.
    static let keepTheOthersClear = OracleCase(
        "G12: Keep the Other's on a clear", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .text), .clear(mac: 1, item: 0), .sync(mac: 1), .sync(mac: 0),
            .edit(mac: 0, item: 0, field: .rating), .choose(mac: 0, conflict: 0, mine: false),
        ]), reaches: ["a clear", "Keep the Other's"])

    /// G13 (D21): C's rating waits whole against A's clear; C types a text
    /// in the note the clear left empty. The rating still waits.
    static let typedAgainAfterAClearWon = OracleCase(
        "G13: a note typed again after a clear", SyncHistory(macs: 3, items: 1, writeGap: 1001, steps: [
            .clear(mac: 0, item: 0), .edit(mac: 2, item: 0, field: .rating), .sync(mac: 0), .sync(mac: 2),
            .edit(mac: 2, item: 0, field: .text),
        ]), reaches: ["a clear", "an edit after a clear", "a conflict on the whole note"])

    /// G14 (D20): B clears the note and types a new text; A, not having
    /// seen it, clears too. The clears say the same: B's text came after.
    static let twoClearsThenANewText = OracleCase(
        "G14: two clears, then a new text", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .clear(mac: 1, item: 0), .sync(mac: 1), .edit(mac: 1, item: 0, field: .text), .clear(mac: 0, item: 0),
        ]), reaches: ["a clear", "an edit after a clear"])

    /// G15 (D21): after a clear, B makes a note by typing a rating, A by
    /// typing a text: each field was typed on one Mac only.
    static let twoNotesMadeAfterAClear = OracleCase(
        "G15: two notes made after a clear", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .clear(mac: 1, item: 0), .sync(mac: 1), .sync(mac: 0), .edit(mac: 1, item: 0, field: .rating), .sync(mac: 1),
            .edit(mac: 0, item: 0, field: .text),
        ]), reaches: ["a clear", "an edit after a clear"])

    /// G16 (D21): A's clear waits against B's text, B's note taken here;
    /// A types a text in it and keeps this Mac's: the rating and tags A
    /// cleared stay cleared.
    static let keepThisClearAfterTyping = OracleCase(
        "G16: Keep This Mac's clear after typing in the note", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 1, item: 0, field: .text), .clear(mac: 0, item: 0), .sync(mac: 1), .sync(mac: 0),
            .edit(mac: 0, item: 0, field: .text), .choose(mac: 0, conflict: 0, mine: true),
        ]), reaches: ["a clear", "Keep This Mac's", "a choice on the whole note"])

    /// G17 (D21): B's change waits against A's clear, the clear taken here;
    /// B types a text in the note it left empty and keeps this Mac's: B's
    /// rating and tags come back with the text.
    static let keepThisChangeAfterTyping = OracleCase(
        "G17: Keep This Mac's change after typing in the cleared note", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .clear(mac: 0, item: 0), .sync(mac: 0), .edit(mac: 1, item: 0, field: .text), .sync(mac: 1),
            .edit(mac: 1, item: 0, field: .text), .choose(mac: 1, conflict: 0, mine: true),
        ]), reaches: ["a clear", "an edit after a clear", "Keep This Mac's", "a choice on the whole note"])

    /// G18 (tier 2 campaign 0x95a1, S3; D22): on 1.4.3's data, B's
    /// rating stood; the file is deleted, and after the update A, which never
    /// read B's write, writes its copy back while B syncs.
    static let writtenBackOver143Write = OracleCase(
        "G18: a copy written back over 1.4.3's write", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .sync(mac: 0), .sync(mac: 0), .edit(mac: 1, item: 0, field: .rating), .sync(mac: 1),
            .edit(mac: 0, item: 0, field: .text), .edit(mac: 0, item: 0, field: .text), .deleteInStorage(item: 0),
            .edit(mac: 0, item: 0, field: .text), .race(first: 1, second: 0, order: [1, 1, 1, 1, 1, 1]),
        ], from143: true, updatedAfter: 8),
        reaches: ["a file deleted in storage", "a race", "a conflict past a revision 1.4.3 wrote"])

    /// G19 (D16): in a record, A clears the text while B types a new one.
    static let recordFieldClearedAndTyped = OracleCase(
        "G19: a record's text cleared on one Mac, typed on another", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .clear(mac: 0, item: 0, field: .text), .edit(mac: 1, item: 0, field: .text), .sync(mac: 0), .sync(mac: 1),
            .choose(mac: 1, conflict: 0, mine: false),
        ], world: .records), reaches: ["a clear", "a conflict", "Keep the Other's"])

    /// G20 (D16): in a record, A clears the rating, B empties the tags:
    /// both stand, nothing asked.
    static let recordClearsOfTwoFields = OracleCase(
        "G20: two fields of a record cleared on two Macs", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .clear(mac: 0, item: 0, field: .rating), .clear(mac: 1, item: 0, field: .tags), .sync(mac: 0), .sync(mac: 1),
            .edit(mac: 0, item: 0, field: .rating), .sync(mac: 0),
        ], world: .records), reaches: ["a clear", "an edit after a clear"])

    /// G21 (campaign 0x95a1 with the record world, S1): on 1.4.3's data, B's
    /// text stood in storage; the file is deleted, and A, which never read
    /// it, writes its older copy back. B's text must not go.
    static let writtenBackOverAnUncountedWrite = OracleCase(
        "G21: an older copy written back over 1.4.3's write", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 1, item: 0, field: .text), .race(first: 0, second: 1, order: []), .sync(mac: 1),
            .deleteInStorage(item: 0),
        ], from143: true, updatedAfter: 2), reaches: ["a file deleted in storage", "a race"])

    /// G22 (campaign 0x95a1, the record world, S3; D23): C clears a record's text while B types its
    /// rating, on 1.4.3's data; after the update C types a new text.
    static let recordTextTypedAfterItsClear = OracleCase(
        "G22: a record's text typed again after its clear merged", SyncHistory(macs: 3, items: 2, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .text), .clear(mac: 2, item: 1, field: .text), .edit(mac: 1, item: 1, field: .rating),
            .sync(mac: 2), .edit(mac: 0, item: 0, field: .text), .sync(mac: 1), .edit(mac: 2, item: 1, field: .text),
            .edit(mac: 0, item: 0, field: .text),
        ], from143: true, updatedAfter: 6, world: .records), reaches: ["a clear", "an edit after a clear"])

    /// G24 (G22 without C's later text, S1; D23): A, its write of item 1 never seen standing, brings back
    /// the text C cleared.
    static let recordClearBroughtBack = OracleCase(
        "G24: a record's clear brought back by a write never seen standing", SyncHistory(macs: 3, items: 2, writeGap: 1001, steps: [
            .clear(mac: 2, item: 1, field: .text), .edit(mac: 1, item: 1, field: .rating), .sync(mac: 2), .sync(mac: 1),
        ], from143: true, updatedAfter: 4, world: .records), reaches: ["a clear"])

    /// G25 (campaigns 0x95a1 and 0x95b2, S1): B's text waits against A's;
    /// B clears the note, then keeps the other's text. It must be there.
    static let keepTheOthersAfterAClear = OracleCase(
        "G25: Keep the Other's in a note cleared since", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 1, item: 0, field: .text), .edit(mac: 0, item: 0, field: .text), .sync(mac: 0), .sync(mac: 1),
            .clear(mac: 1, item: 0), .choose(mac: 1, conflict: 0, mine: false),
        ]), reaches: ["a clear", "Keep the Other's"])

    /// G26 (campaign 0x95b2, S3): B's rating, C's clear, the file deleted and
    /// C's copy written back. A typed neither: it is not asked.
    static let neitherTypedHere = OracleCase(
        "G26: a clear written back over a rating this Mac only took", SyncHistory(macs: 3, items: 1, writeGap: 1001, steps: [
            .edit(mac: 1, item: 0, field: .rating), .clear(mac: 2, item: 0), .race(first: 1, second: 0, order: []),
            .deleteInStorage(item: 0), .sync(mac: 2),
        ]), reaches: ["a clear", "a file deleted in storage"])

    /// G27 (campaign 0x95a1, S3; D22): on 1.4.3's data, A's write made the
    /// item and was never seen standing; after the update A reads a write
    /// made from it through 1.4.3's writes, which does not name it.
    static let madeFromA143WriteUnnamed = OracleCase(
        "G27: a write made from this Mac's 1.4.3 write, not naming it", SyncHistory(macs: 3, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .text), .edit(mac: 2, item: 0, field: .text), .edit(mac: 1, item: 0, field: .rating),
            .sync(mac: 2), .relaunch(mac: 0), .edit(mac: 0, item: 0, field: .text), .sync(mac: 1),
            .edit(mac: 1, item: 0, field: .text), .race(first: 1, second: 2, order: []),
        ], from143: true, updatedAfter: 7), reaches: ["a race", "a conflict past a revision 1.4.3 wrote"])

    /// G28 (campaign 0x95b2, S1; the oracle's): B clears and types a new
    /// text; A, not synced, types a text and clears it. A's text came to the
    /// clear, and B's text was typed with a clear in hand: it replaced them
    /// all (D20).
    static let typedThenClearedHere = OracleCase(
        "G28: a text typed and cleared here, a text typed after a clear there", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .clear(mac: 1, item: 0), .sync(mac: 1), .edit(mac: 1, item: 0, field: .text), .edit(mac: 0, item: 0, field: .text),
            .clear(mac: 0, item: 0),
        ]), reaches: ["a clear", "an edit after a clear"])

    /// G29 (plan 98's run of the campaign, S3; D21): A's text comes to B,
    /// whose note was cleared and typed again, so its rating and tags are
    /// empty; A clears the note with its own text in hand. Both cleared the
    /// rating and the tags: nothing was changed apart from the clear.
    static let clearOverFieldsEmptied = OracleCase(
        "G29: a clear of a note whose other fields were cleared there", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .clear(mac: 1, item: 0), .edit(mac: 1, item: 0, field: .text), .edit(mac: 0, item: 0, field: .text),
            .race(first: 0, second: 1, order: []), .clear(mac: 0, item: 0),
        ]), reaches: ["a clear", "an edit after a clear", "a race"])

    /// G30 (plan 98's run of the campaign, S3; D29 (a)): A clears the note, then
    /// keeps B's text, which waited. B, which has heard of neither, types
    /// another over its own. B's question, its text or A's clear, is a true one.
    static let choiceNotHeardOf = OracleCase(
        "G30: a text typed over one another Mac chose since", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 1, item: 0, field: .text), .sync(mac: 1), .edit(mac: 0, item: 0, field: .text),
            .race(first: 0, second: 1, order: []), .clear(mac: 0, item: 0), .sync(mac: 0),
            .choose(mac: 0, conflict: 0, mine: false), .edit(mac: 1, item: 0, field: .text), .remove(mac: 0, item: 0),
        ]), reaches: ["a clear", "Keep the Other's", "a race"])

    /// G23 (campaign 0x95b2, S1 and S3): A's rating waits in a conflict with
    /// B's; B's clear of the note comes. A's rating must not go.
    static let clearOverAWaitingRating = OracleCase(
        "G23: a clear of the note over a rating waiting", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 1, item: 0, field: .rating), .sync(mac: 1), .clear(mac: 1, item: 0), .edit(mac: 0, item: 0, field: .rating),
            .race(first: 0, second: 1, order: []), .race(first: 0, second: 1, order: []), .edit(mac: 0, item: 0, field: .text),
        ]), reaches: ["a clear", "a conflict", "a race"])

    /// F14: C removes the item, and B, with a choice waiting on it, keeps
    /// it (decided 3): A, which removed it on C's mark first, takes it back
    /// a round later. A model finding: the Macs settle, in three rounds.
    static let threeRounds = OracleCase(
        "F14: a removal meeting a choice waiting on another Mac", SyncHistory(macs: 3, items: 1, writeGap: 1001, steps: [
            .edit(mac: 2, item: 0, field: .text), .sync(mac: 2), .remove(mac: 2, item: 0),
            .edit(mac: 1, item: 0, field: .text),
        ]), reaches: ["a removal notice beside a field choice", "a third quiet round"])

    /// F15: B typed with C's value in hand; the file is deleted, and A
    /// writes its older copy back. B's write holds C's whole, and says so:
    /// C is not asked about a value typed after its own.
    static let typedOverAnImport = OracleCase(
        "F15: an older copy written back under a value typed over an import", SyncHistory(macs: 3, items: 1, writeGap: 1001,
            steps: [
                .edit(mac: 2, item: 0, field: .rating), .sync(mac: 2), .sync(mac: 1), .edit(mac: 1, item: 0, field: .rating),
                .deleteInStorage(item: 0),
            ]), reaches: ["a file deleted in storage"])

    /// F16: C's change beats B's removal (decided 3), and C wrote its own
    /// copy whole: B's tags, changed before it removed the item, went back,
    /// and A, in conflict with them, was asked about the tags it had typed
    /// over.
    static let changeOntoARemoval = OracleCase(
        "F16: a change written over a removal, onto what was removed", SyncHistory(macs: 3, items: 1, writeGap: 1001,
            steps: [
                .edit(mac: 1, item: 0, field: .tags), .edit(mac: 2, item: 0, field: .text), .sync(mac: 1),
                .remove(mac: 1, item: 0), .edit(mac: 0, item: 0, field: .tags),
            ]), reaches: ["a conflict", "a removal notice"])

    /// F17: B merged A's rating into its write, and A's file, deleted, came
    /// back from A's own copy with a newer rating: B, its write not yet seen
    /// standing, merged from what it was made from and claimed A's rating.
    static let importInAWriteOverwritten = OracleCase(
        "F17: an older copy written back over a merge", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 1, item: 0, field: .text), .edit(mac: 0, item: 0, field: .rating), .sync(mac: 0), .sync(mac: 1),
            .edit(mac: 0, item: 0, field: .rating), .deleteInStorage(item: 0),
        ]), reaches: ["a file deleted in storage"])

    /// F18: Keep the Other's on a field of an item the person removed here
    /// since: nothing of it is left to choose, and it is not listed.
    static let choiceOnARemovedItem = OracleCase(
        "F18: a choice on an item removed here", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 1, item: 0, field: .rating), .sync(mac: 1), .edit(mac: 0, item: 0, field: .rating), .sync(mac: 0),
            .remove(mac: 0, item: 0), .choose(mac: 0, conflict: 0, mine: false),
        ]), reaches: ["a conflict", "a choice with nothing to choose"])

    /// F19: A read C's write, then B's, written after a delete from what
    /// B had before C's: two lines, not one. When C's came back, A took
    /// C's as what both were made from, and B's text over C's.
    static let twoLinesRead = OracleCase(
        "F19: two deletes, and a Mac that read both lines", SyncHistory(macs: 3, items: 1, writeGap: 1001, steps: [
            .edit(mac: 2, item: 0, field: .text), .edit(mac: 1, item: 0, field: .text), .sync(mac: 2), .sync(mac: 0),
            .deleteInStorage(item: 0), .sync(mac: 1), .sync(mac: 0), .deleteInStorage(item: 0), .sync(mac: 2),
        ]), reaches: ["a file deleted in storage", "a conflict"])

    /// F20: C listed the folder before B's write landed, and read it again
    /// at its next sync: its base, the same revision, lost the revisions
    /// before it, and a later merge had no common base.
    static let readAgain = OracleCase(
        "F20: a revision read again", SyncHistory(macs: 3, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .text), .deleteInStorage(item: 0), .race(first: 1, second: 2, order: [1, 1]),
            .sync(mac: 2), .deleteInStorage(item: 0),
        ]), reaches: ["a race", "a file deleted in storage"])

    static let all = [secondConflict, afterTheReadBack, thenWrittenOver, afterTheReadBackAsFound, afterANewerEdit, rewrittenAfterADelete,
                      removedAndGone, withinASecond, removedWhileChanged, twoWritesOn, markDeleted, removalBesideAChoice,
                      goneThenChanged, changedTwiceThere, staleCopyBack, staleCopyOverTwoWrites, staleCopyOverAnImport,
                      threeRounds, typedOverAnImport, changeOntoARemoval, importInAWriteOverwritten,
                      choiceOnARemovedItem, twoLinesRead, readAgain, staleCopyOverAnImportBesideATypedValue,
                      removalChosenBesideAnotherChoice, olderCopyUnderTwoWrites, twoWritesOn143Data,
                      removalOn143ThenWrittenBack, twoWritesOverA143Write, sameSizeInTheSecondOf143Stamp,
                      choiceThenRelaunch, parentOfAMergedWrite, baseNeverHad, clearOverACopyWrittenBack,
                      keepTheOthersClear, typedAgainAfterAClearWon, twoClearsThenANewText, twoNotesMadeAfterAClear,
                      keepThisClearAfterTyping, keepThisChangeAfterTyping, writtenBackOver143Write,
                      recordFieldClearedAndTyped, recordClearsOfTwoFields, writtenBackOverAnUncountedWrite,
                      clearOverAWaitingRating, recordTextTypedAfterItsClear, recordClearBroughtBack,
                      keepTheOthersAfterAClear, neitherTypedHere, madeFromA143WriteUnnamed, typedThenClearedHere,
                      clearOverFieldsEmptied, choiceNotHeardOf]
}

// MARK: - The model

/// What the person typed, removed and chose, and what they had in hand.
struct SyncModel {
    enum Node: Hashable, Sendable, CustomStringConvertible {
        case value(SyncField, FieldValue)
        case removal(Int)

        var description: String {
            switch self {
            case let .value(field, value): "\(field) \(value)"
            case .removal(let number): "removal \(number)"
            }
        }
    }

    struct Entry: Sendable {
        let item: Int
        let node: Node
        let mac: Int
        let step: Int
    }

    private(set) var entries: [Entry] = []
    /// Item → node → the nodes it replaced.
    private var replaced: [Int: [Node: Set<Node>]] = [:]
    /// The same, where what was in hand was a clear as read: any clear of
    /// that field. Only S1 follows these, to call a value kept, never S3,
    /// to call a conflict false (D20).
    private var mayHaveReplaced: [Int: [Node: Set<Node>]] = [:]
    /// What a choice put a value in place of, by the choice: item → value →
    /// choice. A value typed where the choice was not heard of was typed over
    /// that value as it stood before (G30). S1 follows every one, S3 only
    /// those heard of.
    private var chosenOver: [Int: [Node: [Int: Set<Node>]]] = [:]
    /// The choices each Mac may have heard of: its own, and those of the Macs
    /// that synced before it did.
    private var heard: [Int: Set<Int>] = [:]
    private var heardInStorage: Set<Int> = []
    /// The choices heard of when a value was typed, and when a choice was made.
    private var heardWhenTyped: [Int: [Node: Set<Int>]] = [:]
    private var heardWhenChosen: [Set<Int>] = []
    /// The value the person typed last on each Mac: Mac → item → field.
    private(set) var latest: [Int: [Int: [SyncField: FieldValue]]] = [:]
    private var numbered = 0
    private var removals = 0

    mutating func newValue(_ field: SyncField) -> FieldValue {
        numbered += 1
        return .numbered(numbered, field)
    }

    mutating func newRemoval() -> Node {
        removals += 1
        return .removal(removals)
    }

    /// A choice the person makes on `mac`.
    mutating func newChoice(on mac: Int) -> Int {
        heardWhenChosen.append(heard[mac] ?? [])
        heard[mac, default: []].insert(heardWhenChosen.count - 1)
        return heardWhenChosen.count - 1
    }

    /// `macs` synced, one or at once: each may have heard of what the others
    /// and storage had.
    mutating func synced(_ macs: [Int]) {
        for mac in macs { heardInStorage.formUnion(heard[mac] ?? []) }
        for mac in macs { heard[mac] = heardInStorage }
    }

    /// A clear's number: one for each of the note's fields.
    mutating func newClear() -> Int {
        numbered += 1
        return numbered
    }

    /// The clears the person made of `field` of `item`, on `mac` or anywhere.
    func clears(_ field: SyncField, item: Int, on mac: Int? = nil) -> Set<Node> {
        Set(entries.filter { entry in
            guard entry.item == item, case let .value(each, value) = entry.node, each == field, value.isCleared else { return false }
            return mac.map { entry.mac == $0 } ?? true
        }.map(\.node))
    }

    /// What a value as read stands for: itself; a clear as read, any clear.
    func nodes(_ field: SyncField, _ value: FieldValue, item: Int, typedOn mac: Int? = nil) -> Set<Node> {
        value == .asRead ? clears(field, item: item, on: mac) : [.value(field, value)]
    }

    /// The person typed (or removed) `node` on `mac`, with `inHand` before them.
    mutating func enter(_ node: Node, item: Int, mac: Int, step: Int, inHand: Set<Node>) {
        entries.append(Entry(item: item, node: node, mac: mac, step: step))
        heardWhenTyped[item, default: [:]][node] = heard[mac] ?? []
        supersede(inHand, by: node, item: item)
        if case let .value(field, value) = node { latest[mac, default: [:]][item, default: [:]][field] = value }
    }

    /// The person put `node` in place of `old`, with both before them: a
    /// choice. A clear as read in `old` stands for any clear of its field.
    mutating func supersede(_ old: Set<Node>, by node: Node, item: Int, choice: Int? = nil, may: Bool = false) {
        for each in old where each != node {
            if case let .value(field, value) = each, value == .asRead {
                for clear in clears(field, item: item) where clear != node {
                    mayHaveReplaced[item, default: [:]][node, default: []].insert(clear)
                }
                continue
            }
            if may {
                mayHaveReplaced[item, default: [:]][node, default: []].insert(each)
            } else if let choice {
                chosenOver[item, default: [:]][node, default: [:]][choice, default: []].insert(each)
            } else {
                replaced[item, default: [:]][node, default: []].insert(each)
            }
        }
    }

    /// The same, by a value as read: a clear as read, by any clear, so S1
    /// alone follows it.
    mutating func supersede(_ old: Set<Node>, byRead value: FieldValue, _ field: SyncField, item: Int, choice: Int) {
        guard value == .asRead else { return supersede(old, by: .value(field, value), item: item, choice: choice) }
        for clear in clears(field, item: item) { supersede(old, by: clear, item: item, may: true) }
    }

    /// Whether `node` was typed with `ancestor` in hand, or after one that
    /// was. `may`: through a clear as read too (S1's, never S3's).
    func isAncestorOrSelf(_ ancestor: Node, of node: Node, item: Int, may: Bool = false) -> Bool {
        // `heard`: the choices heard of where the value was in hand; nil: any.
        struct Way: Hashable {
            let node: Node
            var heard: Set<Int>?
        }
        var seen: Set<Way> = []
        var next = [Way(node: node)]
        while let way = next.popLast() {
            if way.node == ancestor { return true }
            guard seen.insert(way).inserted else { continue }
            let whenTyped = may ? nil : heardWhenTyped[item]?[way.node]
            next += (replaced[item]?[way.node] ?? []).map { Way(node: $0, heard: whenTyped) }
            for (choice, old) in chosenOver[item]?[way.node] ?? [:] where way.heard?.contains(choice) ?? true {
                next += old.map { Way(node: $0, heard: may ? nil : heardWhenChosen[choice]) }
            }
            if may { next += (mayHaveReplaced[item]?[way.node] ?? []).map { Way(node: $0) } }
        }
        return false
    }

    /// What came of `node` (S1's): every clear says the same, so what came
    /// of one clear came of them all.
    func descendantsOrSelf(of node: Node, item: Int) -> [Node] {
        var nodes = Set(entries.filter { $0.item == item }.map(\.node))
        for (each, old) in (replaced[item] ?? [:]).merging(mayHaveReplaced[item] ?? [:], uniquingKeysWith: { $0.union($1) }) {
            nodes.insert(each)
            nodes.formUnion(old)
        }
        for (each, choices) in chosenOver[item] ?? [:] { nodes = choices.values.reduce(into: nodes.union([each])) { $0.formUnion($1) } }
        var from: Set<Node> = [node]
        // A clear reached on the way too: what came of it came of them all (D20, G28).
        while true {
            let reached = nodes.filter { each in from.contains { isAncestorOrSelf($0, of: each, item: item, may: true) } }
            var more = from
            for case let .value(field, value) in reached where value.isCleared { more.formUnion(clears(field, item: item)) }
            if more == from { return Array(reached) }
            from = more
        }
    }

    func typed(_ node: Node, item: Int, on mac: Int) -> Bool {
        entries.contains { $0.item == item && $0.node == node && $0.mac == mac }
    }

    func macs(typing node: Node, item: Int) -> Set<Int> {
        Set(entries.filter { $0.item == item && $0.node == node }.map(\.mac))
    }
}

/// What a played history shows the laws.
struct SyncRun {
    var model = SyncModel()
    /// S1, at the moment the person chose (D8 (a)).
    var choices: [OracleViolation] = []
    /// S3, as each conflict was found.
    var falseConflicts: [OracleViolation] = []
    /// S4: each removal notice seen, at which step, for which item.
    var notices: [(step: Int, item: Int)] = []
    /// S6: what Verbinal deleted in storage.
    var deletes: [String] = []
    /// S7: each conflict chosen, and each shown, by its identity (`SyncLawChecks.identities`).
    var chosen: [(step: Int, mac: Int, id: String)] = []
    var shown: [(step: Int, mac: Int, id: String)] = []
    var end = SyncEnd()
    /// A round of quiet syncs wrote nothing.
    var settled = true
}

/// Every Mac and storage once the history is quiet: values only, no dates.
struct SyncEnd: Equatable, CustomStringConvertible {
    enum Stored: Equatable, CustomStringConvertible {
        case absent, removed
        case item([SyncField: FieldValue])

        var description: String {
            switch self {
            case .absent: "absent"
            case .removed: "removed"
            case .item(let fields): SyncEnd.describe(fields)
            }
        }
    }

    struct Waiting: Equatable, Comparable, CustomStringConvertible {
        let item: Int
        let reason: String
        let field: String
        let mine: String
        let theirs: String

        static func < (a: Waiting, b: Waiting) -> Bool { a.description < b.description }

        var description: String {
            field.isEmpty ? "item \(item): \(reason)" : "item \(item): \(reason) \(field), mine \(mine), theirs \(theirs)"
        }
    }

    /// By item.
    var storage: [Stored] = []
    /// Mac → item.
    var records: [[[SyncField: FieldValue]?]] = []
    /// Mac → its conflicts' fields.
    var waiting: [[Waiting]] = []

    static func describe(_ fields: [SyncField: FieldValue]?) -> String {
        guard let fields else { return "no item" }
        return SyncField.allCases.map { "\($0) \(fields[$0].map(\.description) ?? "-")" }.joined(separator: ", ")
    }

    var description: String {
        var lines = storage.enumerated().map { "storage, item \($0.offset): \($0.element)" }
        for (mac, records) in records.enumerated() {
            for (item, record) in records.enumerated() {
                lines.append("Mac \(SyncStep.name(mac)), item \(item): \(Self.describe(record))")
            }
            for waiting in waiting[mac] { lines.append("Mac \(SyncStep.name(mac)) waits: \(waiting)") }
        }
        return lines.joined(separator: "\n")
    }

    /// Whether `value` waits on `mac`, as this Mac's side of a conflict.
    func waits(_ field: SyncField, _ value: FieldValue, item: Int, on mac: Int) -> Bool {
        waiting.indices.contains(mac)
            && waiting[mac].contains {
                $0.item == item && SyncField(path: $0.field.split(separator: ".").map(String.init)) == field
                    && $0.mine == value.description
            }
    }
}

// MARK: - The laws' checks: pure, so each is calibrated with a wrong answer

enum SyncLawChecks {
    static func nothingLost(_ run: SyncRun) throws {
        if let first = run.choices.first { throw first }
        for entry in run.model.entries {
            let kept = run.model.descendantsOrSelf(of: entry.node, item: entry.item).contains { node in
                switch node {
                case let .value(field, value):
                    if case .item(let fields) = run.end.storage[entry.item], fields[field]?.holds(value) == true { return true }
                    return run.model.macs(typing: node, item: entry.item).contains {
                        run.end.waits(field, value, item: entry.item, on: $0)
                    }
                case .removal:
                    // It stands with no item in storage: a removal mark, or no file at all.
                    return [.removed, .absent].contains(run.end.storage[entry.item])
                        || run.end.waiting.contains { $0.contains { $0.item == entry.item && $0.reason != "bothChanged" } }
                }
            }
            guard kept else {
                let removal: Bool
                if case .removal = entry.node { removal = true } else { removal = false }
                throw OracleViolation(
                    what: removal ? "A removal is lost" : "A value the person typed is lost",
                    expected: removal ? "no item in storage, or a removal notice waiting on a Mac"
                        : "it, or a value typed later with it in hand, in storage or waiting on the Mac that typed it",
                    observed: "item \(entry.item)'s \(entry.node), typed on Mac \(SyncStep.name(entry.mac)) at step \(entry.step)\n"
                        + run.end.description)
            }
        }
    }

    /// The quiet syncs came to a round that wrote nothing.
    static func settled(_ run: SyncRun) throws {
        guard run.settled else {
            throw OracleViolation(what: "The Macs never settle", expected: "a round of quiet syncs that writes nothing",
                                  observed: "writes in each of \(SyncWorld.quietRounds) rounds")
        }
    }

    static func macsAgree(_ end: SyncEnd) throws {
        for (mac, records) in end.records.enumerated() {
            for (item, record) in records.enumerated() {
                let stored: [SyncField: FieldValue]?
                if case .item(let fields) = end.storage[item] { stored = fields } else { stored = nil }
                guard record == stored else {
                    throw OracleViolation(what: "A Mac's item is not storage's",
                                          expected: "Mac \(SyncStep.name(mac)), item \(item): \(SyncEnd.describe(stored))",
                                          observed: "Mac \(SyncStep.name(mac)), item \(item): \(SyncEnd.describe(record))")
                }
            }
        }
    }

    /// A conflict field as found on `mac`.
    /// A conflict's pairs, field by field: one, on a field of the note; on
    /// the whole note (one side cleared it), each field the two differ in.
    /// Nil: not the note's, or not values of its fields.
    static func pairs(path: [String], mine: JSONValue?, theirs: JSONValue?) -> [(field: SyncField, mine: FieldValue, theirs: FieldValue)]? {
        if let field = SyncField(path: path) {
            // Absent: its note cleared, as kept current (D21).
            func read(_ json: JSONValue?) -> FieldValue? { json == nil ? .asRead : FieldValue(field, json) }
            guard let mineValue = read(mine), let theirsValue = read(theirs) else { return nil }
            return [(field, mineValue, theirsValue)]
        }
        guard path.count == 1, SyncCollectionWorld.prefixes.contains(path[0]) else { return nil }
        func note(_ json: JSONValue?) -> [String: JSONValue]?? {
            switch json {
            case nil, .null?: return .some(nil)
            case .object(let object)?: return .some(object)
            default: return nil
            }
        }
        guard let mineNote = note(mine), let theirNote = note(theirs) else { return nil }
        var out: [(field: SyncField, mine: FieldValue, theirs: FieldValue)] = []
        for field in SyncField.allCases {
            func read(_ note: [String: JSONValue]?) -> FieldValue? {
                guard let note else { return .asRead }
                return FieldValue(field, note[field.rawValue])
            }
            guard let mineValue = read(mineNote), let theirsValue = read(theirNote) else { return nil }
            if !mineValue.holds(theirsValue) { out.append((field, mineValue, theirsValue)) }
        }
        return out
    }

    static func conflictIsTrue(mac: Int, item: Int, path: [String], mine: JSONValue?, theirs: JSONValue?,
                               model: SyncModel) throws {
        let name = "Mac \(SyncStep.name(mac)), item \(item)'s \(path.joined(separator: ".")): "
        guard SyncCollectionWorld.prefixes.contains(path.first ?? ""), path.count <= 2 else {
            throw OracleViolation(what: "A conflict on a field nobody edits",
                                  expected: "note or record, its text, rating or tags", observed: name)
        }
        guard let found = Self.pairs(path: path, mine: mine, theirs: theirs) else {
            throw OracleViolation(what: "A conflict without two values of its field", expected: "two values",
                                  observed: name + "mine \(String(describing: mine)), theirs \(String(describing: theirs))")
        }
        guard !found.isEmpty else {
            throw OracleViolation(what: "A conflict between a value and itself", expected: "two different values",
                                  observed: name + "the same in every field")
        }
        // The whole note (D21): true when one of its fields is.
        let rejected = found.map { pair in
            Oracle.rejection { try conflictIsTrue(mac: mac, item: item, pair, under: path[0], model: model) }
        }
        if path.count == 1, rejected.contains(where: { $0 == nil }) { return }
        if let first = rejected.compactMap({ $0 }).first { throw first }
    }

    /// One field's pair.
    private static func conflictIsTrue(mac: Int, item: Int, _ values: (field: SyncField, mine: FieldValue, theirs: FieldValue),
                                       under prefix: String, model: SyncModel) throws {
        let (field, mineValue, theirsValue) = values
        let pair = "Mac \(SyncStep.name(mac)), item \(item)'s \(prefix).\(field): mine \(mineValue), theirs \(theirsValue)"
        guard !mineValue.holds(theirsValue) else {
            throw OracleViolation(what: "A conflict between a value and itself", expected: "two different values", observed: pair)
        }
        // A clear as read is this Mac's if it cleared that field; the other's, any clear.
        let mineNodes = model.nodes(field, mineValue, item: item, typedOn: mineValue == .asRead ? mac : nil)
        let theirNodes = model.nodes(field, theirsValue, item: item)
        guard mineNodes.contains(where: { model.typed($0, item: item, on: mac) }) else {
            let typists = Set(model.nodes(field, mineValue, item: item).flatMap { model.macs(typing: $0, item: item) })
            throw OracleViolation(what: "A conflict whose side for this Mac was typed on another", expected: "typed on this Mac",
                                  observed: "\(pair); \(mineValue) was typed on Mac(s) "
                                      + typists.sorted().map(SyncStep.name).joined(separator: ", "))
        }
        // In hand, whichever clear each stands for.
        func always(_ ancestors: Set<SyncModel.Node>, _ nodes: Set<SyncModel.Node>) -> Bool {
            !ancestors.isEmpty && ancestors.allSatisfy { a in nodes.allSatisfy { model.isAncestorOrSelf(a, of: $0, item: item) } }
        }
        if always(theirNodes, mineNodes) {
            throw OracleViolation(what: "A conflict on a value typed with the other in hand", expected: "two values typed apart",
                                  observed: "\(pair): \(mineValue) was typed with \(theirsValue) in hand")
        }
        if always(mineNodes, theirNodes) {
            throw OracleViolation(what: "A conflict on a value typed with the other in hand", expected: "two values typed apart",
                                  observed: "\(pair): \(theirsValue) was typed with \(mineValue) in hand")
        }
    }

    static func removalShown(_ run: SyncRun) throws {
        for entry in run.model.entries {
            guard case .removal = entry.node, case .item = run.end.storage[entry.item] else { continue }
            guard run.notices.contains(where: { $0.item == entry.item && $0.step >= entry.step }) else {
                throw OracleViolation(
                    what: "An item removed on a Mac stayed, and nothing said so",
                    expected: "a Mac's list saying it was removed",
                    observed: "item \(entry.item), removed on Mac \(SyncStep.name(entry.mac)) at step \(entry.step): no removal notice")
            }
        }
    }

    static func sameOutcome(_ plain: SyncEnd, _ shifted: SyncEnd) throws {
        try Oracle.check(shifted.description, plain.description, "The outcome with one Mac's clock moved")
    }

    static func neverDeletes(_ run: SyncRun) throws {
        try Oracle.check(run.deletes, [], "What Verbinal deleted in storage")
    }

    /// A conflict's identity, the same each time it is shown: a field's by
    /// its two values, each typed once; a removal notice's by the removal
    /// it tells of.
    static func identities(of conflict: SyncConflict, item: Int) -> [String] {
        guard conflict.reason == .bothChanged else {
            return ["item \(item), \(conflict.reason.rawValue), removed by \(conflict.otherDevice ?? "?") at "
                    + "\(conflict.otherChangedAt.map { String($0.timeIntervalSince1970) } ?? "?")"]
        }
        return conflict.fields.map {
            "item \(item)'s \($0.path.joined(separator: ".")): mine \(String(describing: $0.mine)), "
                + "theirs \(String(describing: $0.theirs))"
        }
    }

    static func choiceIsFinal(_ run: SyncRun) throws {
        for choice in run.chosen {
            guard let again = run.shown.first(where: { $0.mac == choice.mac && $0.id == choice.id && $0.step >= choice.step })
            else { continue }
            throw OracleViolation(what: "A choice asked again",
                                  expected: "Mac \(SyncStep.name(choice.mac)) chose at step \(choice.step): \(choice.id)",
                                  observed: "shown again at step \(again.step)")
        }
    }
}

// MARK: - The world the histories play in

/// Every Mac's clock: the history's time, moved for one Mac by S5.
final class WorldClock: @unchecked Sendable {
    private let lock = NSLock()
    private var time = Date(timeIntervalSince1970: 1_800_000_000)

    func tick() { lock.withLock { time = time.addingTimeInterval(7) } }

    func now(_ shift: TimeInterval) -> Date { lock.withLock { time.addingTimeInterval(shift) } }
}

/// The storage the Macs share, dated to the millisecond as VOSpace dates
/// it. It notes what the laws and reaches need: deletes, and a write over
/// another Mac's write that Mac had already read back.
actor OracleStorage {
    private struct File {
        var data: Data
        var modified: Date
        var writer: Int?
        var readBack = false
    }

    private var files: [String: File] = [:]
    private var folders: Set<String> = []
    private var clock = Date(timeIntervalSince1970: 1_800_000_000.637)
    private var writeGap: TimeInterval = 1.001
    private(set) var deletes: [String] = []
    private(set) var checkedWritesOverwritten = 0
    /// How many writes the Macs made.
    private(set) var writes = 0
    /// Each file's writers, in order, since it was last deleted.
    private var writers: [String: [Int]] = [:]
    /// Each file's revisions ("rev:hash"): what each was made from, and
    /// whether it was written where the file had been deleted (D19).
    private var revisions: [String: [String: (madeFrom: String?, writtenBack: Bool)]] = [:]
    /// The paths deleted outside Verbinal.
    private var deletedOutside: Set<String> = []
    /// Mac → the revisions it read or wrote.
    private var had: [Int: Set<String>] = [:]
    /// Mac → file → the revision it read or wrote last.
    private var latest: [Int: [String: String]] = [:]
    /// Mac → the revisions it wrote.
    private var wrote: [Int: Set<String>] = [:]
    /// Each file's revisions 1.4.3 wrote: every one before the update (D22).
    private var by143: [String: Set<String>] = [:]

    /// The most writes of other Macs on top of one of `mac`'s own, in any file.
    func writesOnTop(of mac: Int) -> Int {
        writers.values.map { list in list.lastIndex(of: mac).map { list.count - 1 - $0 } ?? 0 }.max() ?? 0
    }

    func setUp(writeGap: TimeInterval, manifest: Data) {
        self.writeGap = writeGap
        put(StorageManifest.path, manifest, by: nil)
    }

    func advance(_ seconds: TimeInterval) { clock = clock.addingTimeInterval(seconds) }

    func file(_ path: String) -> Data? { files[path]?.data }

    /// Every item's file as 1.4.3 wrote it, without write counts (plan 95
    /// tier 2): its date stays, its size changes. → Each one's size before
    /// and after.
    func forgetWriteCounts() -> [String: (before: Int64, after: Int64)] {
        var sizes: [String: (before: Int64, after: Int64)] = [:]
        for (path, made) in revisions { by143[path, default: []].formUnion(made.keys) }
        for (path, file) in files where path != StorageManifest.path {
            guard case .object(var object)? = try? JSONDecoder().decode(JSONValue.self, from: file.data) else {
                XCTFail("The world: \(path) is not an item's file, to be made 1.4.3's")
                continue
            }
            object["writes"] = nil
            guard let data = try? SyncCoding.encoder(pretty: true).encode(JSONValue.object(object)) else {
                XCTFail("The world: \(path) could not be written as 1.4.3's")
                continue
            }
            files[path]?.data = data
            sizes[path] = (Int64(file.data.count), Int64(data.count))
        }
        return sizes
    }

    func deleteOutside(_ path: String) {
        files.removeValue(forKey: path)
        writers[path] = nil
        deletedOutside.insert(path)
    }

    /// A revision's name and what it was made from, as its file says.
    private static func revision(_ data: Data) -> (name: String, madeFrom: String?, marks: Set<String>)? {
        guard case .object(let object)? = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .int(let rev)? = object["rev"], case .string(let hash)? = object["hash"] else { return nil }
        var madeFrom: String?
        if case .int(let base)? = object["base"], base > 0, case .string(let baseHash)? = object["baseHash"] {
            madeFrom = "\(base):\(baseHash)"
        }
        var marks: Set<String> = []
        if case .object(let writes)? = object["writes"] { marks = Set(writes.keys.filter { $0.hasPrefix("~") }) }
        return ("\(rev):\(hash)", madeFrom, marks)
    }

    /// The mark a write made from revision `name`, which counted no writes,
    /// carries of it.
    private static func mark(_ name: String) -> String {
        let parts = name.split(separator: ":", maxSplits: 1)
        return "~\(parts[0]).\(parts.count > 1 ? parts[1].prefix(16) : "")"
    }

    /// Whether `name`, read by `mac`, was made from a file written back
    /// after a delete, from a revision `mac` never had, with nothing between
    /// it had either (D19).
    private func madeFromOneNeverHad(_ name: String, path: String, by mac: Int) -> Bool {
        var current: String? = name, seen: Set<String> = []
        while let each = current, seen.insert(each).inserted {
            if had[mac]?.contains(each) == true { return false }
            guard let revision = revisions[path]?[each] else { return false }
            if revision.writtenBack {
                guard let from = revision.madeFrom else { return false }
                return had[mac]?.contains(from) != true
            }
            current = revision.madeFrom
        }
        return false
    }

    private func put(_ path: String, _ data: Data, by mac: Int?) {
        let modified = Date(timeIntervalSince1970: (clock.timeIntervalSince1970 * 1000).rounded() / 1000)
        clock = clock.addingTimeInterval(writeGap)
        if let mac, let before = files[path], let writer = before.writer, writer != mac, before.readBack {
            checkedWritesOverwritten += 1
        }
        if let revision = Self.revision(data) {
            let writtenBack = files[path] == nil && deletedOutside.contains(path)
            revisions[path, default: [:]][revision.name] = (revision.madeFrom, writtenBack)
            if let mac {
                had[mac, default: []].insert(revision.name)
                wrote[mac, default: []].insert(revision.name)
                latest[mac, default: [:]][path] = revision.name
            }
        }
        files[path] = File(data: data, modified: modified, writer: mac)
        if let mac {
            writers[path, default: []].append(mac)
            writes += 1
        }
        var parent = (path as NSString).deletingLastPathComponent
        while !parent.isEmpty {
            folders.insert(parent)
            parent = (parent as NSString).deletingLastPathComponent
        }
    }

    func list(_ folder: String) -> [StorageItem]? {
        guard folders.contains(folder) else { return nil }
        let prefix = folder + "/"
        var items: [StorageItem] = []
        for (path, file) in files where path.hasPrefix(prefix) && !path.dropFirst(prefix.count).contains("/") {
            items.append(StorageItem(name: String(path.dropFirst(prefix.count)), size: Int64(file.data.count),
                                     modified: file.modified, isFolder: false))
        }
        for sub in folders where sub.hasPrefix(prefix) && !sub.dropFirst(prefix.count).contains("/") {
            items.append(StorageItem(name: String(sub.dropFirst(prefix.count)), size: nil, modified: nil, isFolder: true))
        }
        return items.sorted { $0.name < $1.name }
    }

    func read(_ path: String, by mac: Int) throws -> Data {
        guard var file = files[path] else { throw URLError(.fileDoesNotExist) }
        if file.writer == mac {
            file.readBack = true
            files[path] = file
        }
        if Self.isUncounted(file.data) { uncountedReads[mac, default: []].insert(path) }
        if let revision = Self.revision(file.data) {
            if madeFromOneNeverHad(revision.name, path: path, by: mac) { unknownBaseReads[mac, default: []].insert(path) }
            if lineGoesThrough143(to: revision, path: path, by: mac) { through143Reads[mac, default: []].insert(path) }
            had[mac, default: []].insert(revision.name)
            latest[mac, default: [:]][path] = revision.name
        }
        return file.data
    }

    /// Mac → the files it read as 1.4.3 wrote them, since the last
    /// checkpoint (plan 95 D18).
    private(set) var uncountedReads: [Int: Set<String>] = [:]
    /// Mac → the files it read that were made from a revision it never had,
    /// written back after a delete, since the last checkpoint (D19).
    private(set) var unknownBaseReads: [Int: Set<String>] = [:]
    /// Mac → the files it read where its own line, back to what both were
    /// made from, goes through a revision 1.4.3 wrote (D22).
    private(set) var through143Reads: [Int: Set<String>] = [:]

    func forgetReads() {
        uncountedReads = [:]
        unknownBaseReads = [:]
        through143Reads = [:]
    }

    /// Whether `mac`'s line on `path`, from what it read or wrote last back
    /// to a revision `read` was made from, passes a revision 1.4.3 wrote; or
    /// ends at this Mac's own 1.4.3 write, which `read` names nowhere.
    private func lineGoesThrough143(to read: (name: String, madeFrom: String?, marks: Set<String>), path: String,
                                    by mac: Int) -> Bool {
        var ancestors: Set<String> = []
        var next: String? = read.name
        while let each = next, ancestors.insert(each).inserted { next = revisions[path]?[each]?.madeFrom }
        var passed = false, seen: Set<String> = []
        next = latest[mac]?[path]
        while let each = next, seen.insert(each).inserted {
            if ancestors.contains(each) {
                if passed { return true }
                // The line's end: this Mac's own write 1.4.3 made, never named by what was read (D22).
                return each != read.name && by143[path]?.contains(each) == true && wrote[mac]?.contains(each) == true
                    && read.madeFrom != each && !read.marks.contains(Self.mark(each))
            }
            if by143[path]?.contains(each) == true { passed = true }
            next = revisions[path]?[each]?.madeFrom
        }
        return false
    }

    /// A revision without write counts: 1.4.3's.
    static func isUncounted(_ data: Data) -> Bool {
        guard case .object(let object)? = try? JSONDecoder().decode(JSONValue.self, from: data), object["rev"] != nil
        else { return false }
        if case .object(let writes)? = object["writes"], !writes.isEmpty { return false }
        return true
    }

    func write(_ data: Data, to path: String, by mac: Int) { put(path, data, by: mac) }

    func delete(_ path: String) {
        deletes.append(path)
        for key in files.keys where key == path || key.hasPrefix(path + "/") {
            files.removeValue(forKey: key)
            writers[key] = nil
        }
    }
}

/// The order of two racing Macs' storage calls: each call waits for its
/// turn, and holds it until it returns, so a history replays the same.
actor CallGate {
    private var racing: [Int] = []
    private var order: [Int] = []
    private var finished: Set<Int> = []
    private var waiting: [Int: CheckedContinuation<Void, Never>] = [:]

    func begin(_ macs: [Int], order: [Int]) {
        racing = macs
        self.order = order
        finished = []
    }

    func end() {
        racing = []
        order = []
    }

    /// Whose call goes now: the order's next Mac still syncing, then the
    /// first still syncing.
    private var turn: Int? {
        while let next = order.first, finished.contains(racing[next]) { order.removeFirst() }
        if let next = order.first { return racing[next] }
        return racing.first { !finished.contains($0) }
    }

    func enter(_ mac: Int) async {
        guard racing.contains(mac), turn != mac else { return }
        // A second wait would take the first one's place, and the first would never go on.
        guard waiting[mac] == nil else { return XCTFail("The world: two storage calls of Mac \(mac) at once; the gate holds one") }
        await withCheckedContinuation { waiting[mac] = $0 }
    }

    func leave(_ mac: Int) {
        guard racing.contains(mac) else { return }
        if let next = order.first, racing[next] == mac { order.removeFirst() }
        wake()
    }

    func finish(_ mac: Int) {
        finished.insert(mac)
        wake()
    }

    private func wake() {
        if let now = turn, let waiter = waiting.removeValue(forKey: now) { waiter.resume() }
    }
}

/// One Mac's way to storage: through the gate.
struct GatedRemote: StorageRemote {
    let storage: OracleStorage
    let gate: CallGate
    let mac: Int

    private func call<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        await gate.enter(mac)
        do {
            let value = try await body()
            await gate.leave(mac)
            return value
        } catch {
            await gate.leave(mac)
            throw error
        }
    }

    func list(_ folder: String) async throws -> [StorageItem]? { try await call { await storage.list(folder) } }
    func read(_ path: String) async throws -> Data { try await call { try await storage.read(path, by: mac) } }
    func write(_ data: Data, to path: String) async throws { try await call { await storage.write(data, to: path, by: mac) } }
    func isPublic(_ folder: String) async throws -> Bool { try await call { false } }
    func hasHome() async throws -> Bool { try await call { true } }
    func delete(_ path: String) async throws { try await call { await storage.delete(path) } }
}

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

/// Plays a history, and records what the laws read.
final class SyncWorld {
    static let folder = SyncCollectionWorld.research.folder
    /// The most rounds the quiet syncs take before the Macs are taken as
    /// never settling.
    static let quietRounds = 8

    static func key(_ item: Int) -> String { "ivo://cadc.nrc.ca/ORACLE?\(item)/oracle-\(item)" }
    static func path(_ item: Int) -> String { folder + "/" + ResearchItem.fileName(for: key(item)) }

    /// Item `item`'s file, in the history's collection.
    private func path(_ item: Int) -> String {
        switch history.world {
        case .research: Self.path(item)
        case .records: history.world.folder + "/" + SyncRecord<OracleRecord>.fileName(for: Self.key(item))
        }
    }

    private let history: SyncHistory
    private let context: OracleContext
    private let storage = OracleStorage()
    private let gate = CallGate()
    private let clock = WorldClock()
    private var macs: [OracleMac] = []
    private let directory: URL
    private var run = SyncRun()
    /// Mac → "item/field" → the pair waiting at the step before.
    private var pairsBefore: [Int: [String: (mine: JSONValue?, theirs: JSONValue?)]] = [:]
    /// Mac → item → the fields in conflict at the step before.
    private var fieldsBefore: [Int: [Int: Set<String>]] = [:]

    init(_ history: SyncHistory, context: OracleContext, directory: URL) {
        self.history = history
        self.context = context
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func play() async throws -> SyncRun {
        for index in 0..<history.macs {
            let shift = history.shift.map { $0.mac == index ? $0.seconds : 0 } ?? 0
            let now: @Sendable () -> Date = { [clock] in clock.now(shift) }
            let store: any OracleStore = switch history.world {
            case .research: ResearchStore(now: now)
            case .records: await RecordStore(now: now)
            }
            macs.append(OracleMac(index, store: store, storage: storage, gate: gate, clock: clock, shift: shift,
                                  directory: directory))
        }
        await storage.setUp(writeGap: Double(history.writeGap) / 1000, manifest: history.world.manifest)
        // Setup: Mac A has the items, and every Mac syncs once, A first.
        for item in 0..<history.items {
            var values: [SyncField: FieldValue] = [:]
            for field in SyncField.allCases {
                let value = run.model.newValue(field)
                values[field] = value
                run.model.enter(.value(field, value), item: item, mac: 0, step: 0, inHand: [])
            }
            await macs[0].store.make(item, key: Self.key(item), values, at: macs[0].now())
        }
        for mac in macs { await mac.sync.sync(.signedIn) }
        if history.from143, history.updatedAfter == 0 { await update143() }
        await checkpoint(0)
        for (index, step) in history.steps.enumerated() {
            await perform(step, number: index + 1)
            clock.tick()
            await checkpoint(index + 1)
            if history.from143, history.updatedAfter == index + 1 { await update143() }
        }
        // Quiet: nobody edits, and every Mac syncs in turn, at least twice,
        // until a round writes nothing: a write answers another (decided 3)
        // that an earlier Mac in the round sees only in the next.
        var round = 0, wrote = true
        while wrote, round < Self.quietRounds {
            let before = await storage.writes
            for (index, mac) in macs.enumerated() {
                await syncs(index)
                await mac.sync.sync(.asked)
                run.model.synced([index])
            }
            round += 1
            wrote = await storage.writes != before || round < 2
            if wrote, round >= 2 { context.reach("a third quiet round") }
        }
        run.settled = !wrote
        await checkpoint(history.steps.count + 1)
        run.deletes = await storage.deletes
        run.end = await end()
        return run
    }

    /// What 1.4.3 left, in storage and on each Mac; then each Mac starts the
    /// build that counts writes.
    private func update143() async {
        let sizes = await storage.forgetWriteCounts()
        for mac in macs {
            Self.forgetWriteCounts(in: mac.stateFile, sizes: sizes, folder: history.world.folder)
            await mac.store.forgetWriteCounts()
            mac.relaunch()
        }
        context.reach(history.updatedAfter == 0 ? "data left by 1.4.3" : "an update from 1.4.3 between steps")
    }

    /// A Mac's state as 1.4.3 kept it: its bases without write counts or
    /// earlier revisions. A stamp of the file as it was is of the file as
    /// it is; one of an older file stays as it was, as 1.4.3 kept it.
    private static func forgetWriteCounts(in file: URL, sizes: [String: (before: Int64, after: Int64)], folder: String) {
        var state = StorageSyncState.load(from: file)
        for (id, var kind) in state.kinds {
            for (key, value) in kind.memory {
                guard var base = try? JSONDecoder().decode(SyncBase.self, from: Data(value.utf8)) else {
                    XCTFail("The world: \(key) is not a base, to be made 1.4.3's")
                    continue
                }
                base.writes = nil
                base.earlier = nil
                base.parent?.writes = nil
                guard let data = try? JSONEncoder().encode(base) else {
                    XCTFail("The world: \(key) could not be written as 1.4.3's")
                    continue
                }
                kind.memory[key] = String(decoding: data, as: UTF8.self)
            }
            // Its stamps to the second, as 1.4.3 kept them (plan 95 D9).
            for (name, stamp) in kind.items {
                let size = sizes[folder + "/" + name].flatMap { $0.before == stamp.size ? $0.after : nil } ?? stamp.size
                kind.items[name] = StorageItem.Stamp(size: size, modified: stamp.modified, exact: false)
            }
            state.kinds[id] = kind
        }
        state.save(to: file)
    }

    private func item(ofFile name: String) -> Int? {
        let item = (0..<history.items).first { path($0).hasSuffix("/" + name) }
        // Skipped, its conflict would be judged by no law.
        if item == nil { XCTFail("The world: a conflict on \(name), which is no item of this history") }
        return item
    }

    // MARK: Steps

    private func perform(_ step: SyncStep, number: Int) async {
        switch step {
        case let .edit(mac, item, field):
            guard let fields = await macs[mac].store.fields(Self.key(item)) else {
                context.reach("an edit of an item the Mac does not have")
                return
            }
            // A cleared field typed in again; a note, a new one, its other fields empty.
            if fields[field]?.isCleared == true { context.reach("an edit after a clear") }
            let value = run.model.newValue(field)
            run.model.enter(.value(field, value), item: item, mac: mac, step: number,
                            inHand: inHand(field, of: fields, on: mac, item: item))
            await macs[mac].store.type(value, in: field, of: Self.key(item), at: macs[mac].now())

        case let .clear(mac, item, field):
            guard let fields = await macs[mac].store.fields(Self.key(item)) else {
                context.reach("a clear of an item the Mac does not have")
                return
            }
            // Research clears the note whole; a record, one field (D16).
            let cleared = history.world == .research ? SyncField.allCases : field.map { [$0] } ?? SyncField.allCases
            guard cleared.contains(where: { fields[$0]?.isCleared != true }) else {
                context.reach(history.world == .research ? "a clear of a note already cleared" : "a clear of a field already cleared")
                return
            }
            context.reach("a clear")
            let clear = run.model.newClear()
            for each in cleared {
                run.model.enter(.value(each, .cleared(clear)), item: item, mac: mac, step: number,
                                inHand: inHand(each, of: fields, on: mac, item: item))
            }
            await macs[mac].store.clear(cleared, of: Self.key(item), at: macs[mac].now())

        case let .remove(mac, item):
            guard let fields = await macs[mac].store.fields(Self.key(item)) else {
                context.reach("a removal of an item the Mac does not have")
                return
            }
            removal(of: item, on: mac, fields: fields, step: number)
            await macs[mac].store.drop(Self.key(item))

        case let .sync(mac):
            await syncs(mac)
            await macs[mac].sync.sync(.changed)
            run.model.synced([mac])

        case let .race(first, second, order):
            context.reach("a race")
            let overwrittenBefore = await storage.checkedWritesOverwritten
            await gate.begin([first, second], order: order)
            let one = macs[first].sync, two = macs[second].sync, gate = self.gate
            async let firstDone: Void = { await one.sync(.changed); await gate.finish(first) }()
            async let secondDone: Void = { await two.sync(.changed); await gate.finish(second) }()
            _ = await (firstDone, secondDone)
            await gate.end()
            run.model.synced([first, second])
            if await storage.checkedWritesOverwritten > overwrittenBefore { context.reach("a checked write overwritten") }

        case let .relaunch(mac):
            context.reach("a relaunch")
            macs[mac].relaunch()

        case let .choose(mac, index, mine):
            await choose(on: mac, index: index, mine: mine, step: number)

        case let .wait(milliseconds):
            await storage.advance(Double(milliseconds) / 1000)

        case let .deleteInStorage(item):
            context.reach("a file deleted in storage")
            await storage.deleteOutside(path(item))
        }
    }

    /// `mac` is about to sync: the situations that reaches.
    private func syncs(_ mac: Int) async {
        if await storage.writesOnTop(of: mac) >= 2 { context.reach("two writes on a Mac's own before it syncs") }
    }

    /// What the person has before them in `field` of an item on `mac`: what
    /// it reads, and what they typed there last.
    private func inHand(_ field: SyncField, of fields: [SyncField: FieldValue], on mac: Int, item: Int) -> Set<SyncModel.Node> {
        var inHand: Set<SyncModel.Node> = [.value(field, fields[field] ?? .asRead)]
        if let own = run.model.latest[mac]?[item]?[field] { inHand.insert(.value(field, own)) }
        return inHand
    }

    /// The person removes `item` on `mac`, with all it holds before them.
    private func removal(of item: Int, on mac: Int, fields: [SyncField: FieldValue], step: Int) {
        let inHand = SyncField.allCases.reduce(into: Set<SyncModel.Node>()) { $0.formUnion(self.inHand($1, of: fields, on: mac, item: item)) }
        run.model.enter(run.model.newRemoval(), item: item, mac: mac, step: step, inHand: inHand)
    }

    private func choose(on mac: Int, index: Int, mine: Bool, step: Int) async {
        let conflicts = await macs[mac].sync.status().conflicts.sorted { $0.id < $1.id }
        guard !conflicts.isEmpty else {
            context.reach("a choice with nothing to choose")
            return
        }
        let conflict = conflicts[index % conflicts.count]
        guard let item = item(ofFile: conflict.fileName) else { return }
        for id in SyncLawChecks.identities(of: conflict, item: item) { run.chosen.append((step, mac, id)) }
        let record = await macs[mac].store.fields(Self.key(item))
        let made = run.model.newChoice(on: mac)
        let choice = mine ? "Keep This Mac's" : "Keep the Other's"
        switch conflict.reason {
        case .bothChanged:
            context.reach(choice)
            var expected: [SyncField: FieldValue] = [:]
            for field in conflict.fields {
                if field.path == ["note"] { context.reach("a choice on the whole note") }
                for (name, shown, theirs) in SyncLawChecks.pairs(path: field.path, mine: field.mine, theirs: field.theirs) ?? [] {
                    // D8 (a): this Mac's side is what it has when the person
                    // chooses: what they typed since, or what waited.
                    let here = record.map { $0[name] ?? .asRead }
                    let now = here.flatMap { $0.holds(theirs) ? nil : $0 } ?? shown
                    if now != shown { context.reach("a choice after a newer edit") }
                    var inHand: Set<SyncModel.Node> = [.value(name, shown), .value(name, theirs), .value(name, now)]
                    if let own = run.model.latest[mac]?[item]?[name] { inHand.insert(.value(name, own)) }
                    let chosen = mine ? now : theirs
                    // A clear as read, chosen: this Mac's own, or the other's, any.
                    if chosen == .asRead, mine, let own = run.model.latest[mac]?[item]?[name], own.isCleared {
                        run.model.supersede(inHand, by: .value(name, own), item: item, choice: made)
                    } else {
                        run.model.supersede(inHand, byRead: chosen, name, item: item, choice: made)
                    }
                    expected[name] = chosen
                }
            }
            await macs[mac].sync.resolve(conflict.id, choosing: mine ? .mine : .theirs)
            let after = await macs[mac].store.fields(Self.key(item))
            for (name, value) in expected.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                let observed = after.map { $0[name] ?? .asRead }
                guard observed?.holds(value) != true else { continue }
                run.choices.append(OracleViolation(
                    what: "\(choice) leaves a field at another value than the one chosen",
                    expected: "Mac \(SyncStep.name(mac)), step \(step), item \(item)'s \(name): \(value)",
                    observed: "Mac \(SyncStep.name(mac)), step \(step), item \(item)'s \(name): \(observed?.description ?? "no item")"))
            }

        case .removedThere, .removedHere:
            // Removed there: "mine" keeps it. Removed here: "mine" removes it again.
            let removes = (conflict.reason == .removedThere) != mine
            context.reach(removes ? "Remove It" : "a removal notice answered OK")
            if removes, let record {
                removal(of: item, on: mac, fields: record, step: step)
            } else if let record {
                // The person keeps the item as it is: every removal of it is answered.
                for entry in run.model.entries where entry.item == item {
                    guard case .removal = entry.node else { continue }
                    for field in SyncField.allCases {
                        run.model.supersede([entry.node], byRead: record[field] ?? .asRead, field, item: item, choice: made)
                    }
                }
            }
            await macs[mac].sync.resolve(conflict.id, choosing: mine ? .mine : .theirs)
        }
    }

    // MARK: Observing

    /// After each step: the conflicts found (S3), the removal notices
    /// shown (S4), and the situations reached.
    private func checkpoint(_ step: Int) async {
        let uncountedReads = await storage.uncountedReads
        let unknownBaseReads = await storage.unknownBaseReads
        let through143Reads = await storage.through143Reads
        await storage.forgetReads()
        for (mac, each) in macs.enumerated() {
            var pairs: [String: (mine: JSONValue?, theirs: JSONValue?)] = [:]
            var fields: [Int: Set<String>] = [:]
            for conflict in await each.sync.status().conflicts {
                guard let item = item(ofFile: conflict.fileName) else { continue }
                for id in SyncLawChecks.identities(of: conflict, item: item) { run.shown.append((step, mac, id)) }
                if conflict.reason != .bothChanged {
                    run.notices.append((step, item))
                    context.reach("a removal notice")
                }
                for field in conflict.fields {
                    let id = "\(item)/\(field.path.joined(separator: "."))"
                    pairs[id] = (field.mine, field.theirs)
                    fields[item, default: []].insert(field.field)
                    if let before = pairsBefore[mac]?[id] {
                        if before.mine == field.mine, before.theirs == field.theirs { continue }
                        if carriesForward(before, to: field, item: item) {
                            context.reach("a conflict carried forward")
                            continue
                        }
                    }
                    context.reach("a conflict")
                    // Found against what 1.4.3 wrote: 1.4.3's (D18).
                    if uncountedReads[mac]?.contains(path(item)) == true {
                        context.reach("a conflict on 1.4.3's writes")
                        continue
                    }
                    // Made from a revision this Mac never had, written back after a delete (D19).
                    if unknownBaseReads[mac]?.contains(path(item)) == true {
                        context.reach("a conflict on a base this Mac never had")
                        continue
                    }
                    // This Mac's line goes through a revision 1.4.3 wrote (D22).
                    if through143Reads[mac]?.contains(path(item)) == true {
                        context.reach("a conflict past a revision 1.4.3 wrote")
                        continue
                    }
                    if field.path == ["note"] { context.reach("a conflict on the whole note") }
                    if let found = Oracle.rejection({
                        try SyncLawChecks.conflictIsTrue(mac: mac, item: item, path: field.path, mine: field.mine,
                                                         theirs: field.theirs, model: run.model)
                    }) {
                        run.falseConflicts.append(OracleViolation(what: found.what, expected: found.expected,
                                                                  observed: "step \(step), " + found.observed))
                    }
                }
            }
            for (item, now) in fields {
                if let earlier = fieldsBefore[mac]?[item], !earlier.isEmpty, !now.isSubset(of: earlier) {
                    context.reach("a second conflict on an item")
                }
                if run.notices.contains(where: { $0.step == step && $0.item == item }) {
                    context.reach("a removal notice beside a field choice")
                }
            }
            pairsBefore[mac] = pairs
            fieldsBefore[mac] = fields
        }
    }

    /// A pair waiting before, moved on to later values of each side: the
    /// person typed again here, or the other side changed again there.
    private func carriesForward(_ before: (mine: JSONValue?, theirs: JSONValue?), to field: SyncMerge.Conflict,
                                item: Int) -> Bool {
        guard let old = SyncLawChecks.pairs(path: field.path, mine: before.mine, theirs: before.theirs),
              let new = SyncLawChecks.pairs(path: field.path, mine: field.mine, theirs: field.theirs), !new.isEmpty else { return false }
        func later(_ name: SyncField, _ old: FieldValue, _ new: FieldValue) -> Bool {
            let olds = run.model.nodes(name, old, item: item), news = run.model.nodes(name, new, item: item)
            return olds.contains { a in news.contains { run.model.isAncestorOrSelf(a, of: $0, item: item, may: true) } }
        }
        return new.allSatisfy { pair in
            old.contains { $0.field == pair.field && later(pair.field, $0.mine, pair.mine) && later(pair.field, $0.theirs, pair.theirs) }
        }
    }

    private func end() async -> SyncEnd {
        var end = SyncEnd()
        for item in 0..<history.items {
            guard let data = await storage.file(path(item)) else {
                end.storage.append(.absent)
                continue
            }
            end.storage.append(history.world.stored(data))
        }
        for mac in macs {
            var records: [[SyncField: FieldValue]?] = []
            for item in 0..<history.items { records.append(await mac.store.fields(Self.key(item))) }
            end.records.append(records)
            var waiting: [SyncEnd.Waiting] = []
            for conflict in await mac.sync.status().conflicts {
                guard let item = item(ofFile: conflict.fileName) else { continue }
                if conflict.fields.isEmpty {
                    waiting.append(.init(item: item, reason: conflict.reason.rawValue, field: "", mine: "", theirs: ""))
                }
                for field in conflict.fields {
                    guard let pairs = SyncLawChecks.pairs(path: field.path, mine: field.mine, theirs: field.theirs) else {
                        waiting.append(.init(item: item, reason: conflict.reason.rawValue, field: field.field,
                                             mine: String(describing: field.mine), theirs: String(describing: field.theirs)))
                        continue
                    }
                    for (name, mine, theirs) in pairs {
                        waiting.append(.init(item: item, reason: conflict.reason.rawValue, field: "\(field.path[0]).\(name)",
                                             mine: mine.description, theirs: theirs.description))
                    }
                }
            }
            end.waiting.append(waiting.sorted())
        }
        return end
    }
}

// MARK: - The oracle

final class SyncOracleTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sync-oracle-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    private func played(_ history: SyncHistory, _ context: OracleContext) async throws -> SyncRun {
        let own = directory.appendingPathComponent(UUID().uuidString)
        // A law plays hundreds of histories, and shrinking thousands: each one's states go with it.
        defer { try? FileManager.default.removeItem(at: own) }
        return try await SyncWorld(history, context: context, directory: own).play()
    }

    private func law(_ law: OracleLaw, cases: [OracleCase<SyncHistory>] = SyncCases.all,
                     file: StaticString = #filePath, line: UInt = #line,
                     _ check: @escaping (SyncRun) throws -> Void) async {
        await Oracle.run(law, in: self, histories: SyncHistory.generator(), cases: cases, describe: { $0.description },
                         file: file, line: line) { history, context in
            try check(try await self.played(history, context))
        }
    }

    func testS1NothingIsLost() async {
        await law(SyncLaws.nothingLost) { try SyncLawChecks.nothingLost($0) }
    }

    func testS2TheMacsAgree() async {
        await law(SyncLaws.macsAgree) {
            try SyncLawChecks.settled($0)
            try SyncLawChecks.macsAgree($0.end)
        }
    }

    func testS3NoFalseConflict() async {
        await law(SyncLaws.noFalseConflict) { run in
            if let first = run.falseConflicts.first { throw first }
        }
    }

    func testS4AChangeBeatsARemoval() async {
        await law(SyncLaws.changeBeatsRemoval) { try SyncLawChecks.removalShown($0) }
    }

    func testS5NeverAClock() async {
        await Oracle.run(SyncLaws.neverAClock, in: self, histories: SyncHistory.generator(shifting: true),
                         describe: { $0.description }) { history, context in
            var plain = history
            plain.shift = nil
            let first = try await self.played(plain, context)
            let second = try await self.played(history, context)
            try SyncLawChecks.sameOutcome(first.end, second.end)
        }
    }

    func testS6NeverDeletes() async {
        await law(SyncLaws.neverDeletes) { try SyncLawChecks.neverDeletes($0) }
    }

    func testS7AChoiceIsFinal() async {
        await law(SyncLaws.choiceIsFinal) { try SyncLawChecks.choiceIsFinal($0) }
    }

    /// Each check, given a wrong answer, rejects it: otherwise it could not
    /// see that kind of bug.
    func testTheChecksRejectWrongAnswers() {
        let text = { FieldValue.numbered($0, .text) }
        var model = SyncModel()
        model.enter(.value(.text, text(1)), item: 0, mac: 0, step: 0, inHand: [])
        model.enter(.value(.text, text(2)), item: 0, mac: 0, step: 1, inHand: [.value(.text, text(1))])
        model.enter(.value(.text, text(3)), item: 0, mac: 1, step: 2, inHand: [.value(.text, text(1))])
        let fields: (FieldValue) -> [SyncField: FieldValue] = { [.text: $0, .rating: .rating(11), .tags: .tags(["g01"])] }

        // S1: text 2 and 3 typed apart; storage holds 3, and 2 waits nowhere.
        var lost = SyncRun(model: model)
        lost.end = SyncEnd(storage: [.item(fields(text(3)))], records: [[fields(text(3))], [fields(text(3))]], waiting: [[], []])
        Oracle.calibrate("S1: a value typed apart, in storage nowhere and waiting nowhere") { try SyncLawChecks.nothingLost(lost) }
        var keptByChoice = lost
        keptByChoice.choices = [OracleViolation(what: "Keep This Mac's", expected: "e02", observed: "e01")]
        keptByChoice.end.waiting = [[.init(item: 0, reason: "bothChanged", field: "note.text", mine: text(2).description,
                                           theirs: text(3).description)], []]
        Oracle.calibrate("S1: Keep This Mac's that keeps an older value") { try SyncLawChecks.nothingLost(keptByChoice) }
        // A record's value waiting is kept, as a note's (D16); one of another field is not it.
        var waitsInARecord = lost
        waitsInARecord.end.waiting = [[.init(item: 0, reason: "bothChanged", field: "record.text", mine: text(2).description,
                                             theirs: text(3).description)], []]
        XCTAssertNil(Oracle.rejection { try SyncLawChecks.nothingLost(waitsInARecord) },
                     "a record's text waiting on the Mac that typed it is not lost")
        waitsInARecord.end.waiting = [[.init(item: 0, reason: "bothChanged", field: "record.tags", mine: text(2).description,
                                             theirs: text(3).description)], []]
        Oracle.calibrate("S1: a value waiting under another field") { try SyncLawChecks.nothingLost(waitsInARecord) }

        // S2: one Mac's item is not storage's.
        let apart = SyncEnd(storage: [.item(fields(text(3)))], records: [[fields(text(2))], [fields(text(3))]], waiting: [[], []])
        Oracle.calibrate("S2: a Mac holding another value than storage") { try SyncLawChecks.macsAgree(apart) }
        let kept = SyncEnd(storage: [.removed], records: [[fields(text(3))]], waiting: [[]])
        Oracle.calibrate("S2: a Mac keeping an item storage removed") { try SyncLawChecks.macsAgree(kept) }
        var restless = SyncRun(model: model)
        restless.settled = false
        Oracle.calibrate("S2: Macs that write in every quiet round") { try SyncLawChecks.settled(restless) }

        // S7: a choice shown again on its Mac after it was made.
        var again = SyncRun(model: model)
        again.chosen = [(3, 1, "item 0's note.text: mine e02, theirs e03")]
        again.shown = [(2, 1, "item 0's note.text: mine e02, theirs e03"), (4, 1, "item 0's note.text: mine e02, theirs e03")]
        Oracle.calibrate("S7: a choice shown again after a relaunch") { try SyncLawChecks.choiceIsFinal(again) }

        // S1 and S3 with a clear (D20): A types text 1; B clears the note with it in hand.
        var clearing = SyncModel()
        clearing.enter(.value(.text, text(1)), item: 0, mac: 0, step: 0, inHand: [])
        let clear = clearing.newClear()
        for field in SyncField.allCases {
            clearing.enter(.value(field, .cleared(clear)), item: 0, mac: 1, step: 1,
                           inHand: field == .text ? [.value(.text, text(1))] : [])
        }
        var clearLost = SyncRun(model: clearing)
        clearLost.end = SyncEnd(storage: [.item(fields(text(1)))], records: [[fields(text(1))], [fields(text(1))]], waiting: [[], []])
        Oracle.calibrate("S1: a clear lost, the note back in storage") { try SyncLawChecks.nothingLost(clearLost) }

        // G28: B clears and types text 2; A types text 3 and clears it. Text 2
        // was typed with a clear in hand: it replaced them all, A's too (D20).
        var typedAfter = SyncModel()
        typedAfter.enter(.value(.text, text(1)), item: 0, mac: 0, step: 0, inHand: [])
        let first = typedAfter.newClear()
        typedAfter.enter(.value(.text, .cleared(first)), item: 0, mac: 1, step: 1, inHand: [.value(.text, text(1))])
        typedAfter.enter(.value(.text, text(2)), item: 0, mac: 1, step: 2, inHand: [.value(.text, .cleared(first))])
        typedAfter.enter(.value(.text, text(3)), item: 0, mac: 0, step: 3, inHand: [.value(.text, text(1))])
        var unclearedHere = SyncRun(model: typedAfter)
        unclearedHere.end = SyncEnd(storage: [.item(fields(text(2)))], records: [[fields(text(2))], [fields(text(2))]],
                                    waiting: [[], []])
        Oracle.calibrate("S1: a text typed here, never cleared, gone under one typed after a clear") {
            try SyncLawChecks.nothingLost(unclearedHere)
        }
        let second = typedAfter.newClear()
        typedAfter.enter(.value(.text, .cleared(second)), item: 0, mac: 0, step: 4, inHand: [.value(.text, text(3))])
        var clearedHere = unclearedHere
        clearedHere.model = typedAfter
        XCTAssertNil(Oracle.rejection { try SyncLawChecks.nothingLost(clearedHere) },
                     "a text typed and cleared here came, by the clear, to one typed after a clear (D20)")
        let none: [SyncField: FieldValue] = [.text: .asRead, .rating: .asRead, .tags: .asRead]
        var clearKept = SyncRun(model: clearing)
        clearKept.end = SyncEnd(storage: [.item(none)], records: [[none], [none]], waiting: [[], []])
        XCTAssertNil(Oracle.rejection { try SyncLawChecks.nothingLost(clearKept) }, "a note cleared everywhere holds the clear")
        Oracle.calibrate("S3: a conflict on the whole note, cleared with this Mac's text in hand") {
            try SyncLawChecks.conflictIsTrue(mac: 0, item: 0, path: ["note"],
                                             mine: .object(["text": .string("e01"), "rating": .int(11), "tags": .array([.string("g01")])]),
                                             theirs: nil, model: clearing)
        }
        var typedApart = clearing
        typedApart.enter(.value(.text, text(2)), item: 0, mac: 0, step: 2, inHand: [.value(.text, text(1))])
        XCTAssertNil(Oracle.rejection {
            try SyncLawChecks.conflictIsTrue(mac: 0, item: 0, path: ["note"],
                                             mine: .object(["text": .string("e02"), "rating": .int(11), "tags": .array([.string("g01")])]),
                                             theirs: nil, model: typedApart)
        }, "a text typed apart from the clear: the whole note's conflict is true (D21)")

        // G30: A clears B's text, then chooses it; B types over its own. Not
        // having heard of the choice, B typed apart from the clear; having
        // synced since, with it in hand.
        for hears in [false, true] {
            var chosen = SyncModel()
            chosen.enter(.value(.text, text(2)), item: 0, mac: 1, step: 1, inHand: [])
            chosen.synced([1])
            chosen.synced([0])
            let gone = chosen.newClear()
            chosen.enter(.value(.text, .cleared(gone)), item: 0, mac: 0, step: 2, inHand: [.value(.text, text(2))])
            chosen.supersede([.value(.text, .cleared(gone))], byRead: text(2), .text, item: 0, choice: chosen.newChoice(on: 0))
            if hears {
                chosen.synced([0])
                chosen.synced([1])
            }
            chosen.enter(.value(.text, text(4)), item: 0, mac: 1, step: 3, inHand: [.value(.text, text(2))])
            let asked = {
                try SyncLawChecks.conflictIsTrue(mac: 1, item: 0, path: ["note", "text"], mine: .string("e04"), theirs: nil, model: chosen)
            }
            if hears {
                Oracle.calibrate("S3: a clear this Mac's text was typed past, by a choice it had read") { try asked() }
            } else {
                XCTAssertNil(Oracle.rejection { try asked() }, "a text typed over one chosen elsewhere, unheard of, is apart from the clear")
            }
        }

        // S3: a pair typed one with the other in hand, a pair typed elsewhere, and a pair the same.
        Oracle.calibrate("S3: this Mac's value typed with the other's in hand") {
            try SyncLawChecks.conflictIsTrue(mac: 0, item: 0, path: ["note", "text"], mine: .string("e02"),
                                             theirs: .string("e01"), model: model)
        }
        Oracle.calibrate("S3: this Mac's side typed on another Mac") {
            try SyncLawChecks.conflictIsTrue(mac: 0, item: 0, path: ["note", "text"], mine: .string("e03"),
                                             theirs: .string("e02"), model: model)
        }
        Oracle.calibrate("S3: a conflict on a field nobody edits") {
            try SyncLawChecks.conflictIsTrue(mac: 0, item: 0, path: ["details", "targetName"], mine: .string("M31"),
                                             theirs: .string("M32"), model: model)
        }
        XCTAssertNil(Oracle.rejection {
            try SyncLawChecks.conflictIsTrue(mac: 0, item: 0, path: ["note", "text"], mine: .string("e02"),
                                             theirs: .string("e03"), model: model)
        }, "a pair typed apart is a true conflict")
        // A record's field, as a note's (D16): its text cleared, gone from the record.
        Oracle.calibrate("S3: a record's value typed with the other's in hand") {
            try SyncLawChecks.conflictIsTrue(mac: 0, item: 0, path: ["record", "text"], mine: .string("e02"),
                                             theirs: .string("e01"), model: model)
        }
        XCTAssertNil(Oracle.rejection {
            try SyncLawChecks.conflictIsTrue(mac: 0, item: 0, path: ["record", "text"], mine: .string("e02"),
                                             theirs: .string("e03"), model: model)
        }, "a record's pair typed apart is a true conflict")
        XCTAssertEqual(SyncLawChecks.pairs(path: ["record", "text"], mine: nil, theirs: .string("e03"))?.first?.mine,
                       .asRead, "a record's text gone reads as cleared")

        // S4: an item removed on a Mac stays, and nothing said so.
        var removed = model
        removed.enter(removed.newRemoval(), item: 0, mac: 1, step: 3, inHand: [.value(.text, text(3))])
        var unsaid = SyncRun(model: removed)
        unsaid.end = SyncEnd(storage: [.item(fields(text(2)))], records: [[fields(text(2))], [fields(text(2))]], waiting: [[], []])
        Oracle.calibrate("S4: an item removed and back, with no notice") { try SyncLawChecks.removalShown(unsaid) }
        unsaid.notices = [(step: 2, item: 0)]
        Oracle.calibrate("S4: a notice before the removal") { try SyncLawChecks.removalShown(unsaid) }

        // S5 and S6.
        Oracle.calibrate("S5: two outcomes apart") { try SyncLawChecks.sameOutcome(apart, lost.end) }
        var deleting = SyncRun()
        deleting.deletes = [SyncWorld.path(0)]
        Oracle.calibrate("S6: a file deleted") { try SyncLawChecks.neverDeletes(deleting) }
    }
}

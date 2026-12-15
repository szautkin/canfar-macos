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
        "One collection, Research's notes: two or three Macs, one or two items, made on Mac A.",
        "Storage answers every call, and a write is whole.",
        "Every value the person types is new: two Macs never type the same one.",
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
        authority: "Plan 45, decided 1 and 2.", limits: limits)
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
}

// MARK: - Values

enum SyncField: String, CaseIterable, Hashable, Sendable, CustomStringConvertible {
    case text, rating, tags

    var description: String { rawValue }

    init?(path: [String]) {
        guard path.count == 2, path[0] == "note", let field = SyncField(rawValue: path[1]) else { return nil }
        self = field
    }
}

/// A field's value. Numbered values of one field are all one size, so two
/// Macs' writes of an item can be the same size.
enum FieldValue: Hashable, Sendable, CustomStringConvertible {
    case text(String), rating(Int), tags([String])

    var description: String {
        switch self {
        case .text(let text): "\"\(text)\""
        case .rating(let rating): "\(rating)"
        case .tags(let tags): "[\(tags.joined(separator: ", "))]"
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
        case (.text, .string(let text)?): self = .text(text)
        case (.rating, .int(let rating)?): self = .rating(rating)
        case (.tags, .array(let list)?):
            var tags: [String] = []
            for element in list {
                guard case .string(let tag) = element else { return nil }
                tags.append(tag)
            }
            self = .tags(tags)
        default: return nil
        }
    }

    static func of(_ note: ResearchItem.Note, _ field: SyncField) -> FieldValue {
        switch field {
        case .text: .text(note.text)
        case .rating: .rating(note.rating)
        case .tags: .tags(note.tags)
        }
    }

    func set(in note: inout ResearchItem.Note) {
        switch self {
        case .text(let text): note.text = text
        case .rating(let rating): note.rating = rating
        case .tags(let tags): note.tags = tags
        }
    }

    static func fields(of note: ResearchItem.Note?) -> [SyncField: FieldValue]? {
        note.map { note in Dictionary(uniqueKeysWithValues: SyncField.allCases.map { ($0, FieldValue.of(note, $0)) }) }
    }
}

// MARK: - Histories

enum SyncStep: Sendable, CustomStringConvertible {
    case edit(mac: Int, item: Int, field: SyncField)
    case remove(mac: Int, item: Int)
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

    var description: String {
        let names = (0..<macs).map(SyncStep.name).joined(separator: ", ")
        var head = "\(macs) Macs (\(names)), \(items) item\(items == 1 ? "" : "s") made on Mac A, "
            + "storage dating writes \(writeGap) ms apart"
        if let shift { head += ", Mac \(SyncStep.name(shift.mac))'s clock moved by \(shift.seconds) s" }
        let lines = steps.enumerated().map { "  \($0.offset + 1). \($0.element)" }
        return ([head + ":"] + (lines.isEmpty ? ["  (no steps: setup, then quiet)"] : lines)).joined(separator: "\n")
    }

    static func generator(shifting: Bool = false) -> Gen<SyncHistory> {
        Gen<Int>.int(2...3).flatMap { macs in
            Gen<Int>.int(1...2).flatMap { items in
                Gen<Int>.element(of: [1001, 1, 400, 999, 2500]).flatMap { gap in
                    step(macs: macs, items: items).array(0...20).flatMap { steps -> Gen<SyncHistory> in
                        guard shifting else { return .constant(SyncHistory(macs: macs, items: items, writeGap: gap, steps: steps)) }
                        return Gen<Int>.int(0...(macs - 1)).flatMap { mac in
                            Gen<Double>.element(of: [1, -1, 0.4, 10_800, -315_360_000, 315_360_000]).map { seconds in
                                SyncHistory(macs: macs, items: items, writeGap: gap, steps: steps,
                                            shift: ClockShift(mac: mac, seconds: seconds))
                            }
                        }
                    }
                }
            }
        }
    }

    private static func step(macs: Int, items: Int) -> Gen<SyncStep> {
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
    /// storage calls: list `.verbinal`, ask whether it is public, list the
    /// folder, read before writing, write, list the folder for the write's
    /// stamp, read back, list the folder again.
    static let raceOrder = [0, 0, 0, 0, 1, 1, 1, 1, 0, 0, 0, 1, 1, 1, 1, 0]
    static let afterTheReadBack = OracleCase(
        "F2a: a same-size write after this Mac's read-back", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .rating), .edit(mac: 1, item: 0, field: .rating),
            .race(first: 0, second: 1, order: raceOrder),
        ]), reaches: ["a race", "a checked write overwritten"])

    /// F2 in the order of calls that found it, before a write listed the
    /// folder for its own stamp (tier 1's probes): kept for that sync.
    static let afterTheReadBackAsFound = OracleCase(
        "F2c: F2a in the order of calls before tier 1", SyncHistory(macs: 2, items: 1, writeGap: 1001, steps: [
            .edit(mac: 0, item: 0, field: .rating), .edit(mac: 1, item: 0, field: .rating),
            .race(first: 0, second: 1, order: [0, 0, 0, 0, 1, 1, 1, 1, 0, 0, 1, 1, 1, 0]),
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
                      choiceOnARemovedItem, twoLinesRead, readAgain]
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

    /// The person typed (or removed) `node` on `mac`, with `inHand` before them.
    mutating func enter(_ node: Node, item: Int, mac: Int, step: Int, inHand: Set<Node>) {
        entries.append(Entry(item: item, node: node, mac: mac, step: step))
        supersede(inHand, by: node, item: item)
        if case let .value(field, value) = node { latest[mac, default: [:]][item, default: [:]][field] = value }
    }

    /// The person put `node` in place of `old`, with both before them: a choice.
    mutating func supersede(_ old: Set<Node>, by node: Node, item: Int) {
        for each in old where each != node { replaced[item, default: [:]][node, default: []].insert(each) }
    }

    func isAncestorOrSelf(_ ancestor: Node, of node: Node, item: Int) -> Bool {
        var seen: Set<Node> = []
        var next = [node]
        while let current = next.popLast() {
            if current == ancestor { return true }
            guard seen.insert(current).inserted else { continue }
            next += replaced[item]?[current] ?? []
        }
        return false
    }

    func descendantsOrSelf(of node: Node, item: Int) -> [Node] {
        var nodes = Set(entries.filter { $0.item == item }.map(\.node))
        for (each, old) in replaced[item] ?? [:] { nodes.insert(each); nodes.formUnion(old) }
        return nodes.filter { isAncestorOrSelf(node, of: $0, item: item) }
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
            && waiting[mac].contains { $0.item == item && $0.field == "note.\(field)" && $0.mine == value.description }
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
                    if case .item(let fields) = run.end.storage[entry.item], fields[field] == value { return true }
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
    static func conflictIsTrue(mac: Int, item: Int, path: [String], mine: JSONValue?, theirs: JSONValue?,
                               model: SyncModel) throws {
        let name = "Mac \(SyncStep.name(mac)), item \(item)'s \(path.joined(separator: ".")): "
        guard let field = SyncField(path: path) else {
            throw OracleViolation(what: "A conflict on a field nobody edits",
                                  expected: "note.text, note.rating or note.tags", observed: name)
        }
        guard let mineValue = FieldValue(field, mine), let theirsValue = FieldValue(field, theirs) else {
            throw OracleViolation(what: "A conflict without two values of its field", expected: "two values",
                                  observed: name + "mine \(String(describing: mine)), theirs \(String(describing: theirs))")
        }
        let mineNode = SyncModel.Node.value(field, mineValue), theirsNode = SyncModel.Node.value(field, theirsValue)
        let pair = name + "mine \(mineValue), theirs \(theirsValue)"
        guard mineValue != theirsValue else {
            throw OracleViolation(what: "A conflict between a value and itself", expected: "two different values", observed: pair)
        }
        guard model.typed(mineNode, item: item, on: mac) else {
            throw OracleViolation(what: "A conflict whose side for this Mac was typed on another", expected: "typed on this Mac",
                                  observed: "\(pair); \(mineValue) was typed on Mac(s) "
                                      + model.macs(typing: mineNode, item: item).sorted().map(SyncStep.name).joined(separator: ", "))
        }
        if model.isAncestorOrSelf(theirsNode, of: mineNode, item: item) {
            throw OracleViolation(what: "A conflict on a value typed with the other in hand", expected: "two values typed apart",
                                  observed: "\(pair): \(mineValue) was typed with \(theirsValue) in hand")
        }
        if model.isAncestorOrSelf(mineNode, of: theirsNode, item: item) {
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

    func deleteOutside(_ path: String) {
        files.removeValue(forKey: path)
        writers[path] = nil
    }

    private func put(_ path: String, _ data: Data, by mac: Int?) {
        let modified = Date(timeIntervalSince1970: (clock.timeIntervalSince1970 * 1000).rounded() / 1000)
        clock = clock.addingTimeInterval(writeGap)
        if let mac, let before = files[path], let writer = before.writer, writer != mac, before.readBack {
            checkedWritesOverwritten += 1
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
        return file.data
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

/// One Mac: its Research, its sync, and its state file, kept across relaunches.
final class OracleMac {
    let research = StorageSyncTests.FakeResearch()
    let remote: GatedRemote
    let stateFile: URL
    let clock: WorldClock
    let shift: TimeInterval
    private(set) var sync: StorageSync

    init(_ index: Int, storage: OracleStorage, gate: CallGate, clock: WorldClock, shift: TimeInterval, directory: URL) {
        remote = GatedRemote(storage: storage, gate: gate, mac: index)
        stateFile = directory.appendingPathComponent("state-\(SyncStep.name(index)).json")
        self.clock = clock
        self.shift = shift
        sync = Self.launch(research, remote, stateFile, clock, shift)
    }

    func now() -> Date { clock.now(shift) }

    func relaunch() { sync = Self.launch(research, remote, stateFile, clock, shift) }

    private static func launch(_ research: StorageSyncTests.FakeResearch, _ remote: GatedRemote, _ stateFile: URL,
                               _ clock: WorldClock, _ shift: TimeInterval) -> StorageSync {
        var kind = CollectionKind(id: "research", defaultFolder: SyncWorld.folder, collection: research)
        kind.now = { clock.now(shift) }
        return StorageSync(remote: remote, catalog: StorageKindCatalog(kinds: [kind]), stateFile: stateFile,
                           now: { clock.now(shift) })
    }
}

/// Plays a history, and records what the laws read.
final class SyncWorld {
    static let folder = ".verbinal/research"
    /// The most rounds the quiet syncs take before the Macs are taken as
    /// never settling.
    static let quietRounds = 8
    static let manifest = Data(#"{ "format": "verbinal.vospace-manifest", "version": 1, "kinds": { "research": { "folder": ".verbinal/research", "format": 1, "since": "2026-10-17T12:00:00Z" } } }"#.utf8)

    static func key(_ item: Int) -> String { "ivo://cadc.nrc.ca/ORACLE?\(item)/oracle-\(item)" }
    static func path(_ item: Int) -> String { folder + "/" + ResearchItem.fileName(for: key(item)) }

    private let history: SyncHistory
    private let context: OracleContext
    private let storage = OracleStorage()
    private let gate = CallGate()
    private let clock = WorldClock()
    private var macs: [OracleMac] = []
    private var run = SyncRun()
    /// Mac → "item/field" → the pair waiting at the step before.
    private var pairsBefore: [Int: [String: (mine: JSONValue?, theirs: JSONValue?)]] = [:]
    /// Mac → item → the fields in conflict at the step before.
    private var fieldsBefore: [Int: [Int: Set<String>]] = [:]

    init(_ history: SyncHistory, context: OracleContext, directory: URL) {
        self.history = history
        self.context = context
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        macs = (0..<history.macs).map { index in
            OracleMac(index, storage: storage, gate: gate, clock: clock,
                      shift: history.shift.map { $0.mac == index ? $0.seconds : 0 } ?? 0, directory: directory)
        }
    }

    func play() async throws -> SyncRun {
        await storage.setUp(writeGap: Double(history.writeGap) / 1000, manifest: Self.manifest)
        // Setup: Mac A has the items, and every Mac syncs once, A first.
        for item in 0..<history.items {
            var note = ResearchItem.Note(text: "", rating: 0, tags: [])
            for field in SyncField.allCases {
                let value = run.model.newValue(field)
                value.set(in: &note)
                run.model.enter(.value(field, value), item: item, mac: 0, step: 0, inHand: [])
            }
            await macs[0].research.set(Self.record(item, note, at: macs[0].now()))
        }
        for mac in macs { await mac.sync.sync(.signedIn) }
        await checkpoint(0)
        for (index, step) in history.steps.enumerated() {
            await perform(step, number: index + 1)
            clock.tick()
            await checkpoint(index + 1)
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

    private static func record(_ item: Int, _ note: ResearchItem.Note, at date: Date) -> ResearchItem {
        ResearchItem(recordKey: key(item), changedAt: date,
                     details: .init(publisherID: key(item), collection: "ORACLE", observationID: "oracle-\(item)",
                                    targetName: "M\(31 + item)", instrument: "MegaPrime", filter: "r", ra: "", dec: "",
                                    startDate: "", calLevel: "2"),
                     note: note)
    }

    private func item(ofFile name: String) -> Int? {
        (0..<history.items).first { Self.path($0).hasSuffix("/" + name) }
    }

    // MARK: Steps

    private func perform(_ step: SyncStep, number: Int) async {
        switch step {
        case let .edit(mac, item, field):
            guard var record = await macs[mac].research.records[Self.key(item)], var note = record.note else {
                context.reach("an edit of an item the Mac does not have")
                return
            }
            let value = run.model.newValue(field)
            var inHand: Set<SyncModel.Node> = [.value(field, .of(note, field))]
            if let own = run.model.latest[mac]?[item]?[field] { inHand.insert(.value(field, own)) }
            run.model.enter(.value(field, value), item: item, mac: mac, step: number, inHand: inHand)
            value.set(in: &note)
            record.note = note
            record.changedAt = macs[mac].now()
            await macs[mac].research.set(record)

        case let .remove(mac, item):
            guard let note = await macs[mac].research.records[Self.key(item)]?.note else {
                context.reach("a removal of an item the Mac does not have")
                return
            }
            removal(of: item, on: mac, note: note, step: number)
            await macs[mac].research.drop(Self.key(item))

        case let .sync(mac):
            await syncs(mac)
            await macs[mac].sync.sync(.changed)

        case let .race(first, second, order):
            context.reach("a race")
            let overwrittenBefore = await storage.checkedWritesOverwritten
            await gate.begin([first, second], order: order)
            let one = macs[first].sync, two = macs[second].sync, gate = self.gate
            async let firstDone: Void = { await one.sync(.changed); await gate.finish(first) }()
            async let secondDone: Void = { await two.sync(.changed); await gate.finish(second) }()
            _ = await (firstDone, secondDone)
            await gate.end()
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
            await storage.deleteOutside(Self.path(item))
        }
    }

    /// `mac` is about to sync: the situations that reaches.
    private func syncs(_ mac: Int) async {
        if await storage.writesOnTop(of: mac) >= 2 { context.reach("two writes on a Mac's own before it syncs") }
    }

    /// The person removes `item` on `mac`, with all it holds before them.
    private func removal(of item: Int, on mac: Int, note: ResearchItem.Note, step: Int) {
        var inHand = Set(SyncField.allCases.map { SyncModel.Node.value($0, .of(note, $0)) })
        for (field, value) in run.model.latest[mac]?[item] ?? [:] { inHand.insert(.value(field, value)) }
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
        let note = await macs[mac].research.records[Self.key(item)]?.note
        let choice = mine ? "Keep This Mac's" : "Keep the Other's"
        switch conflict.reason {
        case .bothChanged:
            context.reach(choice)
            var expected: [SyncField: FieldValue] = [:]
            for field in conflict.fields {
                guard let name = SyncField(path: field.path), let shown = FieldValue(name, field.mine),
                      let theirs = FieldValue(name, field.theirs) else { continue }
                // D8 (a): this Mac's side is what the person typed here last.
                let now = run.model.latest[mac]?[item]?[name] ?? shown
                if now != shown { context.reach("a choice after a newer edit") }
                var inHand: Set<SyncModel.Node> = [.value(name, shown), .value(name, theirs), .value(name, now)]
                if let note { inHand.insert(.value(name, .of(note, name))) }
                let chosen = mine ? now : theirs
                run.model.supersede(inHand, by: .value(name, chosen), item: item)
                expected[name] = chosen
            }
            await macs[mac].sync.resolve(conflict.id, choosing: mine ? .mine : .theirs)
            let after = await macs[mac].research.records[Self.key(item)]?.note
            for (name, value) in expected.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                let observed = after.map { FieldValue.of($0, name) }
                guard observed != value else { continue }
                run.choices.append(OracleViolation(
                    what: "\(choice) leaves a field at another value than the one chosen",
                    expected: "Mac \(SyncStep.name(mac)), step \(step), item \(item)'s \(name): \(value)",
                    observed: "Mac \(SyncStep.name(mac)), step \(step), item \(item)'s \(name): \(observed?.description ?? "no item")"))
            }

        case .removedThere, .removedHere:
            // Removed there: "mine" keeps it. Removed here: "mine" removes it again.
            let removes = (conflict.reason == .removedThere) != mine
            context.reach(removes ? "Remove It" : "a removal notice answered OK")
            if removes, let note {
                removal(of: item, on: mac, note: note, step: step)
            } else if let note {
                // The person keeps the item as it is: every removal of it is answered.
                for entry in run.model.entries where entry.item == item {
                    guard case .removal = entry.node else { continue }
                    for field in SyncField.allCases { run.model.supersede([entry.node], by: .value(field, .of(note, field)), item: item) }
                }
            }
            await macs[mac].sync.resolve(conflict.id, choosing: mine ? .mine : .theirs)
        }
    }

    // MARK: Observing

    /// After each step: the conflicts found (S3), the removal notices
    /// shown (S4), and the situations reached.
    private func checkpoint(_ step: Int) async {
        for (mac, each) in macs.enumerated() {
            var pairs: [String: (mine: JSONValue?, theirs: JSONValue?)] = [:]
            var fields: [Int: Set<String>] = [:]
            for conflict in await each.sync.status().conflicts {
                guard let item = item(ofFile: conflict.fileName) else { continue }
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
        guard let name = SyncField(path: field.path),
              let oldMine = FieldValue(name, before.mine), let oldTheirs = FieldValue(name, before.theirs),
              let newMine = FieldValue(name, field.mine), let newTheirs = FieldValue(name, field.theirs) else { return false }
        return run.model.isAncestorOrSelf(.value(name, oldMine), of: .value(name, newMine), item: item)
            && run.model.isAncestorOrSelf(.value(name, oldTheirs), of: .value(name, newTheirs), item: item)
    }

    private func end() async -> SyncEnd {
        var end = SyncEnd()
        for item in 0..<history.items {
            guard let data = await storage.file(Self.path(item)), let stored = try? ResearchItem.decode(data) else {
                end.storage.append(.absent)
                continue
            }
            end.storage.append(stored.removedAt != nil ? .removed : FieldValue.fields(of: stored.note).map(SyncEnd.Stored.item) ?? .absent)
        }
        for mac in macs {
            var records: [[SyncField: FieldValue]?] = []
            for item in 0..<history.items { records.append(FieldValue.fields(of: await mac.research.records[Self.key(item)]?.note)) }
            end.records.append(records)
            var waiting: [SyncEnd.Waiting] = []
            for conflict in await mac.sync.status().conflicts {
                guard let item = item(ofFile: conflict.fileName) else { continue }
                if conflict.fields.isEmpty {
                    waiting.append(.init(item: item, reason: conflict.reason.rawValue, field: "", mine: "", theirs: ""))
                }
                for field in conflict.fields {
                    let name = SyncField(path: field.path)
                    func shown(_ value: JSONValue?) -> String {
                        name.flatMap { FieldValue($0, value) }?.description ?? String(describing: value)
                    }
                    waiting.append(.init(item: item, reason: conflict.reason.rawValue, field: field.field,
                                         mine: shown(field.mine), theirs: shown(field.theirs)))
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
        try await SyncWorld(history, context: context, directory: directory.appendingPathComponent(UUID().uuidString)).play()
    }

    private func law(_ law: OracleLaw, cases: [OracleCase<SyncHistory>] = SyncCases.all,
                     file: StaticString = #filePath, line: UInt = #line,
                     _ check: @escaping (SyncRun) throws -> Void) async {
        await Oracle.run(law, in: self, histories: SyncHistory.generator(), cases: cases, describe: { $0.description },
                         file: file, line: line) { history, context in
            try check(try await self.played(history, context))
        }
    }

    /// Each case against each law, alone: which hold (plan 95, a temporary look).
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

        // S2: one Mac's item is not storage's.
        let apart = SyncEnd(storage: [.item(fields(text(3)))], records: [[fields(text(2))], [fields(text(3))]], waiting: [[], []])
        Oracle.calibrate("S2: a Mac holding another value than storage") { try SyncLawChecks.macsAgree(apart) }
        let kept = SyncEnd(storage: [.removed], records: [[fields(text(3))]], waiting: [[]])
        Oracle.calibrate("S2: a Mac keeping an item storage removed") { try SyncLawChecks.macsAgree(kept) }
        var restless = SyncRun(model: model)
        restless.settled = false
        Oracle.calibrate("S2: Macs that write in every quiet round") { try SyncLawChecks.settled(restless) }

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

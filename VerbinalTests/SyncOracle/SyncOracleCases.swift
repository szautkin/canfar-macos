// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import OracleKit
@testable import Verbinal

// The oracle of the sync across Macs (O1): the histories made by hand, one a finding.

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

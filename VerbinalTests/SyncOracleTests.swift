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

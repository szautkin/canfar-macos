// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import OracleKit
@testable import Verbinal

// The oracle of the sync across Macs (O1): the laws' checks.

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

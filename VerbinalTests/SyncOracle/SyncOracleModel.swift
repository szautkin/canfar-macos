// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import OracleKit
@testable import Verbinal

// The oracle of the sync across Macs (O1): what the person typed, with what in hand.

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

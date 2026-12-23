// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import OracleKit
@testable import Verbinal

// The oracle of the sync across Macs (O1): the values and the steps a history is made of.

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

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O1 (SyncOracleTests): read docs/oracles.md before changing it.

import Foundation
import MCPCore

/// Three versions of an item, as JSON — the one both sides started from
/// (its base), this Mac's and storage's — merged field by field (plan 45).
/// A field one side changed takes that side's value (decided 2); one both
/// changed alike is that value; one both changed differently keeps
/// storage's, the first to reach it, and this Mac's waits as a conflict for
/// the person (decided 1). Objects merge key by key; a value or a list is
/// one field — a note's text, or its tags. Nothing here knows a clock.
enum SyncMerge {
    /// A field both sides changed differently: where it is, and each side's
    /// value (nil: the side removed it).
    struct Conflict: Codable, Equatable, Sendable {
        let path: [String]
        let mine: JSONValue?
        let theirs: JSONValue?

        /// The field as the person reads it: "name", not the file's
        /// "record.name" — a record's fields are its own.
        var field: String {
            (path.first == "record" && path.count > 1 ? path.dropFirst() : path[...]).joined(separator: ".")
        }
    }

    struct Result: Equatable, Sendable {
        /// The item as it goes on: storage's value where they conflict.
        let merged: [String: JSONValue]
        let conflicts: [Conflict]
    }

    /// Merges `mine` and `theirs` from `base`; nil: no common past, so every
    /// field both have and that differs is a conflict, and one only a side
    /// has is that side's.
    static func merge(base: [String: JSONValue]?, mine: [String: JSONValue],
                      theirs: [String: JSONValue]) -> Result {
        var conflicts: [Conflict] = []
        let merged = object(base: base ?? [:], mine: mine, theirs: theirs, at: [],
                            known: base != nil, new: false, &conflicts)
        return Result(merged: merged, conflicts: conflicts)
    }

    /// `known`: there is a common past. `new`: this structure was not in it,
    /// so each side made its own (plan 95 D21).
    private static func object(base: [String: JSONValue], mine: [String: JSONValue], theirs: [String: JSONValue],
                               at path: [String], known: Bool, new: Bool, _ conflicts: inout [Conflict]) -> [String: JSONValue] {
        var out: [String: JSONValue] = [:]
        for key in Set(base.keys).union(mine.keys).union(theirs.keys).sorted() {
            if let value = field(base: base[key], mine: mine[key], theirs: theirs[key], at: path + [key],
                                 known: known, new: new, &conflicts) {
                out[key] = value
            }
        }
        return out
    }

    /// One field's value after the merge; nil: absent.
    private static func field(base: JSONValue?, mine: JSONValue?, theirs: JSONValue?,
                              at path: [String], known: Bool, new: Bool, _ conflicts: inout [Conflict]) -> JSONValue? {
        if mine == theirs { return mine }
        // Both still objects: their keys merge one by one.
        if case .object(let mineObject)? = mine, case .object(let theirObject)? = theirs {
            let baseObject: [String: JSONValue]
            if case .object(let object)? = base { baseObject = object } else { baseObject = [:] }
            return .object(object(base: baseObject, mine: mineObject, theirs: theirObject, at: path,
                                  known: known, new: new || (known && (base == nil || base == .null)), &conflicts))
        }
        // In a structure each side made anew (a note cleared, then typed in on
        // each Mac), a field left as a new one starts was not typed: the
        // other side's stands (plan 95 D21).
        if new {
            let mineUntyped = mine.map(isEmpty) ?? true, theirsUntyped = theirs.map(isEmpty) ?? true
            if mineUntyped, !theirsUntyped { return theirs }
            if theirsUntyped, !mineUntyped { return mine }
        }
        if mine == base { return theirs }
        if theirs == base { return mine }
        // A whole structure one side cleared, and all the other changed in it
        // was to empty fields: both cleared those, and the clear stands (plan
        // 95 D21, G29).
        if path.count == 1, case .object(let was)? = base {
            if isCleared(mine), case .object(let now)? = theirs, onlyEmptied(now, since: was) { return mine }
            if isCleared(theirs), case .object(let now)? = mine, onlyEmptied(now, since: was) { return theirs }
        }
        conflicts.append(Conflict(path: path, mine: mine, theirs: theirs))
        return theirs
    }

    private static func isCleared(_ value: JSONValue?) -> Bool { value == nil || value == .null }

    /// Whether every field of `now` that is not as it `was` is empty.
    private static func onlyEmptied(_ now: [String: JSONValue], since was: [String: JSONValue]) -> Bool {
        Set(was.keys).union(now.keys).allSatisfy { now[$0] == was[$0] || now[$0].map(isEmpty) ?? true }
    }

    /// A value a new one starts with, not one typed: "", 0, false, nothing.
    static func isEmpty(_ value: JSONValue) -> Bool {
        switch value {
        case .null, .bool(false), .int(0), .string(""): true
        case .double(let number): number == 0
        case .array(let list): list.isEmpty
        case .object(let object): object.isEmpty
        default: false
        }
    }
}

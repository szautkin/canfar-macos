// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 96's oracle O6 (EventsStreamOracleTests): read docs/oracles.md before changing it.

import Foundation
import MCPCore

/// A field of an event's data (plan 96): what it holds is said by its kind, and E5 holds every kind
/// to ids, states, numbers and the app's own words.
public struct EventField: Sendable {
    public enum Kind: Sendable, Equatable {
        /// An id: a UUID, a token, a service's or a kind's name in the app.
        case id
        /// One of these words.
        case word([String])
        case integer
        case number
        case boolean
    }

    public let name: String
    public let kind: Kind
    public let description: String
    /// Every event of its type has it.
    public let required: Bool

    public init(_ name: String, _ kind: Kind, _ description: String, required: Bool = true) {
        self.name = name
        self.kind = kind
        self.description = description
        self.required = required
    }
}

/// What a reader can ask of an event type: a filter on its data, or on whose work it was.
public struct EventArgument: Sendable {
    public enum Test: Sendable, Equatable {
        /// The data's field of this name is the argument's text.
        case equals(String)
        /// True: the event is the reading session's own work.
        case mine
        /// True: the data's field of this name is true.
        case onlyTrue(String)
        /// The data's field of this name is the argument's whole number: a line of the activity bar (plan 97).
        case number(String)
    }

    public let name: String
    public let test: Test
    public let description: String
    /// The texts `equals` takes; nil takes any.
    public let values: [String]?
    /// A true-or-false argument's value when the reader gives none.
    public let byDefault: Bool

    public init(_ name: String, _ test: Test, _ description: String, values: [String]? = nil, byDefault: Bool = false) {
        self.name = name
        self.test = test
        self.description = description
        self.values = values
        self.byDefault = byDefault
    }

    var isFlag: Bool { test == .mine || { if case .onlyTrue = test { return true } else { return false } }() }

    /// Whether it takes `value`.
    func accepts(_ value: JSONValue) -> Bool {
        if isFlag { return value.flag != nil }
        if case .number = test { return value.wholeNumber != nil }
        guard case .string(let text) = value else { return false }
        return values?.contains(text) ?? true
    }

    /// What it takes, in words.
    var takes: String {
        if isFlag { return "true or false" }
        if case .number = test { return "a whole number" }
        return values.map { "one of \($0.joined(separator: ", "))" } ?? "a text"
    }
}

/// One kind of event: its name, what it means, what a reader can filter it by, and its data.
public struct EventType: Sendable {
    public let name: String
    public let description: String
    public let arguments: [EventArgument]
    public let fields: [EventField]
    /// Kept in the app's stream, to poll or read with `list_events`; false for what only the bridge
    /// tells, on a stream (plan 96 tier 3).
    public let kept: Bool
    /// Told only to the session it is about, whatever the reader asks: its own idle end (plan 96 tier 4).
    public let ownOnly: Bool

    public init(_ name: String, _ description: String, arguments: [EventArgument] = [], kept: Bool = true,
                ownOnly: Bool = false, fields: [EventField]) {
        self.name = name
        self.description = description
        self.arguments = arguments
        self.kept = kept
        self.ownOnly = ownOnly
        self.fields = fields
    }

    /// The part of its name before the first dot: `request` of `request.finished`.
    public var family: String { String(name.prefix { $0 != "." }) }

    /// The arguments as a JSON Schema (the Events extension's `inputSchema`).
    public var inputSchema: JSONValue {
        var properties: [String: JSONValue] = [:]
        for argument in arguments {
            var property: [String: JSONValue] = ["description": .string(argument.description)]
            if argument.isFlag {
                property["type"] = .string("boolean")
                property["default"] = .bool(argument.byDefault)
            } else if case .number = argument.test {
                property["type"] = .string("integer")
            } else {
                property["type"] = .string("string")
                if let values = argument.values { property["enum"] = .array(values.map(JSONValue.string)) }
            }
            properties[argument.name] = .object(property)
        }
        return .object(["type": .string("object"), "properties": .object(properties), "additionalProperties": .bool(false)])
    }

    /// The data as a JSON Schema (the Events extension's `payloadSchema`).
    public var payloadSchema: JSONValue {
        var properties: [String: JSONValue] = [:]
        for field in fields {
            var property: [String: JSONValue] = ["description": .string(field.description)]
            switch field.kind {
            case .id: property["type"] = .string("string")
            case .word(let words):
                property["type"] = .string("string")
                property["enum"] = .array(words.map(JSONValue.string))
            case .integer: property["type"] = .string("integer")
            case .number: property["type"] = .string("number")
            case .boolean: property["type"] = .string("boolean")
            }
            properties[field.name] = .object(property)
        }
        let required = fields.filter(\.required).map { JSONValue.string($0.name) }
        return .object(["type": .string("object"), "properties": .object(properties), "required": .array(required),
                        "additionalProperties": .bool(false)])
    }

    /// Whether `occurrence`, of this type, matches the arguments `given` by a reader, `session`.
    func matches(_ occurrence: EventOccurrence, _ given: [String: JSONValue], session: UUID?) -> Bool {
        if ownOnly, session == nil || occurrence.session != session { return false }
        for argument in arguments {
            // A value this type does not take, though another of those named does, matches none of its events.
            if let value = given[argument.name], !argument.accepts(value) { return false }
            switch argument.test {
            case .equals(let field):
                guard case .string(let wanted) = given[argument.name] else { continue }
                guard occurrence.data[field] == .string(wanted) else { return false }
            case .mine:
                let on = given[argument.name].flatMap(\.flag) ?? argument.byDefault
                guard !on || (session != nil && occurrence.session == session) else { return false }
            case .onlyTrue(let field):
                let on = given[argument.name].flatMap(\.flag) ?? argument.byDefault
                guard !on || occurrence.data[field] == .bool(true) else { return false }
            case .number(let field):
                guard let wanted = given[argument.name]?.wholeNumber else { continue }
                guard occurrence.data[field]?.wholeNumber == wanted else { return false }
            }
        }
        return true
    }
}

/// Why a reader's names or arguments were refused, in words it can act on.
public enum EventReadError: Error, Equatable, CustomStringConvertible {
    case unknownEvent(String, known: [String])
    case unknownArgument(String)
    case notAValue(argument: String, expected: String)
    case notKept(String)

    public var description: String {
        switch self {
        case .unknownEvent(let name, let known):
            "There is no event \(name). Events: \(known.joined(separator: ", ")); a family is named as request.*."
        case .unknownArgument(let name):
            "None of the events named takes the argument \(name)."
        case .notAValue(let argument, let expected):
            "The argument \(argument) takes \(expected)."
        case .notKept(let name):
            "\(name) is told only on a stream, by Verbinal's MCP server (events/stream), and kept nowhere: "
                + "Verbinal cannot tell that it has quit."
        }
    }
}

/// Every event an assistant can be told of (plan 96): the app's, given at its start.
public struct EventCatalogue: Sendable {
    public let types: [EventType]

    public init(_ types: [EventType]) {
        self.types = types
    }

    /// What only the bridge (`Verbinal mcp`) can tell (plan 96 tier 3): pushed on a stream, kept nowhere.
    public static let bridge: [EventType] = [
        EventType(EventsWire.closedEvent,
                  "Your bridge to Verbinal (Verbinal mcp) lost it: Verbinal quit, or cannot be reached. Your streams "
                      + "stay open, with heartbeats, until it is back.",
                  kept: false, fields: []),
        EventType(EventsWire.backEvent,
                  "Verbinal is back. Each of your streams goes on with a new active first: truncated when what came "
                      + "while Verbinal was away, or as it quit, may be missing.",
                  kept: false, fields: []),
    ]

    /// The kept types `names` name — exact names, or a family as `request.*` — and every kept type for none.
    public func select(_ names: [String]?) throws -> [EventType] {
        let readable = types.filter(\.kept)
        guard let names, !names.isEmpty else { return readable }
        var chosen: [EventType] = []
        for name in names {
            let found = name.hasSuffix(".*") ? types.filter { $0.family == String(name.dropLast(2)) } : types.filter { $0.name == name }
            guard !found.isEmpty else { throw EventReadError.unknownEvent(name, known: readable.map(\.name)) }
            let kept = found.filter(\.kept)
            guard !kept.isEmpty else { throw EventReadError.notKept(name) }
            for type in kept where !chosen.contains(where: { $0.name == type.name }) { chosen.append(type) }
        }
        return chosen
    }

    /// What a reader reading `types` with `arguments` as `session` is given: each argument is one at
    /// least one of the types takes, with a value one of those takes, and each type reads those it takes.
    /// A type that takes the argument but not its value matches none of its events.
    public func filter(_ types: [EventType], arguments: [String: JSONValue],
                       session: UUID?) throws -> @Sendable (EventOccurrence) -> Bool {
        for name in arguments.keys.sorted() {
            let value = arguments[name]!
            let declared = types.flatMap(\.arguments).filter { $0.name == name }
            guard !declared.isEmpty else { throw EventReadError.unknownArgument(name) }
            guard declared.contains(where: { $0.accepts(value) }) else {
                var takes: [String] = []
                for argument in declared where !takes.contains(argument.takes) { takes.append(argument.takes) }
                throw EventReadError.notAValue(argument: name, expected: takes.joined(separator: ", or "))
            }
        }
        let byName = Dictionary(uniqueKeysWithValues: types.map { ($0.name, $0) })
        return { occurrence in
            byName[occurrence.name]?.matches(occurrence, arguments, session: session) ?? false
        }
    }
}

private extension JSONValue {
    var flag: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    /// A whole number, as JSON gives it: 28, or 28.0.
    var wholeNumber: Int? {
        switch self {
        case .int(let value): value
        case .double(let value) where value.rounded() == value && abs(value) < 1e15: Int(value)
        default: nil
        }
    }
}

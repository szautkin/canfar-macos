// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// JSON Schema helpers for the MCP tool surface.
///
/// Two bugs this exists to close:
///  1. Every schema said `additionalProperties: false` and nothing enforced
///     it, so a misspelled argument was accepted and ignored. ``check(schema:arguments:)``
///     refuses it by name.
///  2. One malformed `inputSchema` (not an object) made a client reject the
///     whole server. Arguments are a named map, so the schema must describe
///     an object, `properties` must be a map, and `required` can only name
///     keys that `properties` declares.
public enum ToolInputSchema {

    /// Problems that would make a client reject this schema (or the whole list).
    public static func problems(in schema: JSONValue) -> [String] {
        guard let obj = schema.objectValue else {
            return ["schema must be a JSON object"]
        }
        var issues: [String] = []
        switch obj["type"] {
        case .string("object")?:
            break
        case nil:
            issues.append("missing type: object")
        default:
            issues.append("type must be \"object\" (tool arguments are a named map)")
        }
        let props: [String: JSONValue]
        switch obj["properties"] {
        case nil:
            props = [:]
        case .object(let p)?:
            props = p
        default:
            issues.append("properties must be a map")
            props = [:]
        }
        if let required = obj["required"] {
            guard let names = required.arrayValue else {
                issues.append("required must be an array of property names")
                return issues
            }
            for item in names {
                guard let name = item.stringValue else {
                    issues.append("required entries must be strings")
                    continue
                }
                if props[name] == nil {
                    issues.append("required \"\(name)\" is not declared in properties")
                }
            }
        }
        return issues
    }

    /// Outcome of checking one call's arguments against its tool's schema.
    public enum ArgumentCheck: Sendable, Equatable {
        /// Hand these bytes to the tool: the originals, or a copy with each
        /// alias renamed to the spelling the schema declares.
        case accepted(Data)
        /// Refused; the message names the offending keys.
        case refused(String)
    }

    /// Checks `arguments` against a schema that sets
    /// `additionalProperties: false`, and canonicalises aliases — at every
    /// level: an object argument, and each item of an array argument, is
    /// checked against its own schema (plan 30 S2). An item that took a key
    /// its schema does not declare was accepted, decoded with none of its
    /// fields, and wrote nothing while the call said it had.
    ///
    /// The camelCase and snake_case twins of a declared name are accepted —
    /// the Ubuntu and Windows bridges honour both — but tools decode with a
    /// plain `JSONDecoder`, which reads only the declared spelling. So an
    /// alias is *renamed*, not merely allowed: were it passed through, an
    /// optional argument would be accepted here and then silently ignored.
    /// Unknown keys, and one argument given under two spellings, are refused.
    /// Arguments that are not a JSON object pass through for the tool's own
    /// decoder to reject.
    public static func check(schema: JSONValue, arguments: Data) -> ArgumentCheck {
        check(schema: schema, object: argumentObject(in: arguments), arguments: arguments)
    }

    /// `check`, for a caller that has decoded `arguments` already: `object` is
    /// their `argumentObject`.
    static func check(schema: JSONValue, object: [String: JSONValue]?, arguments: Data) -> ArgumentCheck {
        guard let given = object else { return .accepted(arguments) }
        switch canonical(.object(given), schema: schema, path: "") {
        case .refused(let why):
            return .refused(why)
        case .value(let value, let changed):
            guard changed, let data = try? JSONEncoder().encode(value) else { return .accepted(arguments) }
            return .accepted(data)
        }
    }

    private enum Canonical {
        case value(JSONValue, changed: Bool)
        case refused(String)
    }

    /// `value` as `schema` declares it: an object's aliases renamed and, where
    /// the schema forbids others, its unknown keys refused, naming where they
    /// are — and the same for each value it holds and each item of an array.
    private static func canonical(_ value: JSONValue, schema: JSONValue, path: String) -> Canonical {
        // A count, a limit, a page out of its range: refused, as `{}` is — get_session_log took
        // limit 0, −1 and 1e9 and answered 1, 1 and 500 unsaid (75-FIX-1). A measurement's
        // range is its tool's to word, with what to do instead.
        if let why = outOfRange(value, schema: schema, at: path) { return .refused(why) }
        if let items = value.arrayValue {
            guard let itemSchema = schema.objectValue?["items"] else { return .value(value, changed: false) }
            var checked: [JSONValue] = []
            var changed = false
            for (index, item) in items.enumerated() {
                switch canonical(item, schema: itemSchema, path: "\(path)[\(index)]") {
                case .refused(let why): return .refused(why)
                case .value(let item, let itemChanged):
                    checked.append(item)
                    changed = changed || itemChanged
                }
            }
            return .value(.array(checked), changed: changed)
        }
        // An object schema that lists no properties declares none.
        let declared = properties(schema) ?? (schema.objectValue?["type"] == .string("object") ? [:] : nil)
        guard let given = value.objectValue, let props = declared else { return .value(value, changed: false) }
        let forbidden = additionalPropertiesForbidden(schema)
        let spellings = declaredSpellings(props)
        var canonical: [String: JSONValue] = [:]
        var sourceKey: [String: String] = [:]
        var unknown: [String] = []
        var changed = false
        for (key, child) in given {
            guard let name = spellings[key], let childSchema = props[name] else {
                if forbidden { unknown.append(key) } else { canonical[key] = child }
                continue
            }
            if let earlier = sourceKey[name] {
                let both = [earlier, key].sorted().joined(separator: "` and `")
                return .refused("`\(both)` are two spellings of `\(path.isEmpty ? name : "\(path).\(name)")`; pass it once")
            }
            let at = path.isEmpty ? name : "\(path).\(name)"
            switch Self.canonical(child, schema: childSchema, path: at) {
            case .refused(let why): return .refused(why)
            case .value(let checked, let childChanged):
                canonical[name] = checked
                changed = changed || childChanged || key != name
            }
            sourceKey[name] = key
        }
        guard unknown.isEmpty else {
            let at = path.isEmpty ? "" : " in `\(path)`"
            // A tool's own argument moved to another tool (plan 69: Spec Viewer's panes to Remote Analysis's
            // twin): the way to it first, before a long list a log cuts short.
            let way = path.isEmpty ? " (list_apps says which tool takes what)" : ""
            return .refused("unknown argument(s)\(at) \(unknown.sorted())\(way); it takes \(Array(props.keys).sorted())")
        }
        // What the schema requires, named before the tool decodes (plan 74 A-B1): a call with
        // `{}` answered in the decoder's words, "DecodingError.keyNotFound … CodingKeys(…)".
        let missing = requiredNames(schema).filter { canonical[$0] == nil }
        guard missing.isEmpty else {
            let named = missing.map { name in
                "`\(path.isEmpty ? name : "\(path).\(name)")`" + (props[name].flatMap(hint).map { " (\($0))" } ?? "")
            }
            return .refused(named.count == 1 ? "\(named[0]) is required" : "\(named.joined(separator: ", ")) are required")
        }
        return .value(.object(canonical), changed: changed)
    }

    /// Why a whole number is outside the range its schema gives, or is not
    /// whole; nil when it is inside, has no range, or is not a whole-number
    /// argument.
    static func outOfRange(_ value: JSONValue, schema: JSONValue, at path: String) -> String? {
        // "integer", or ["integer", "null"] for one that may be left out.
        guard let object = schema.objectValue,
              object["type"]?.stringValue == "integer" || object["type"]?.arrayValue?.contains(.string("integer")) == true
        else { return nil }
        let given: Int
        switch value {
        case .int(let whole): given = whole
        case .double(let number):
            // The decoder says 1.5 for a whole number is "not valid JSON", naming no argument (QA 76-C-2).
            guard let whole = Int(exactly: number) else { return "`\(path)` is a whole number, not \(number)" }
            given = whole
        default: return nil
        }
        func bound(_ key: String) -> Double? {
            switch object[key] {
            case .int(let whole)?: Double(whole)
            case .double(let number)?: number
            default: nil
            }
        }
        // The first and last whole numbers inside, the stricter bound winning.
        let low = [bound("minimum")?.rounded(.up), bound("exclusiveMinimum").map { $0.rounded(.down) + 1 }]
            .compactMap { $0 }.max()
        let high = [bound("maximum")?.rounded(.down), bound("exclusiveMaximum").map { $0.rounded(.up) - 1 }]
            .compactMap { $0 }.min()
        let inside = (low.map { Double(given) >= $0 } ?? true) && (high.map { Double(given) <= $0 } ?? true)
        guard !inside else { return nil }
        func said(_ number: Double) -> String {
            abs(number) < 1e15 ? String(Int(number)) : String(number)
        }
        let range = switch (low, high) {
        case let (low?, high?): "from \(said(low)) to \(said(high))"
        case let (low?, nil): "at least \(said(low))"
        case let (nil, high?): "at most \(said(high))"
        case (nil, nil): "in its range"
        }
        return "`\(path)` is \(range), not \(given)"
    }

    /// What `schema` requires, in its order.
    public static func requiredNames(_ schema: JSONValue) -> [String] {
        schema.objectValue?["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
    }

    /// What an argument is, in a few words: the values it takes, else its
    /// description's first sentence, else its type.
    static func hint(_ schema: JSONValue) -> String? {
        guard let object = schema.objectValue else { return nil }
        if let values = object["enum"]?.arrayValue?.compactMap(\.stringValue), !values.isEmpty {
            let shown = values.prefix(12).joined(separator: ", ")
            return "one of \(shown)\(values.count > 12 ? ", …" : "")"
        }
        if let description = object["description"]?.stringValue, !description.isEmpty {
            let sentence = description.components(separatedBy: ". ").first ?? description
            return sentence.count > 140 ? String(sentence.prefix(139)) + "…" : sentence
        }
        switch object["type"]?.stringValue {
        case "string": return "a string"
        case "number": return "a number"
        case "integer": return "a whole number"
        case "boolean": return "true or false"
        case "array": return "a list"
        case "object": return "an object"
        default: return nil
        }
    }

    public static func propertyNames(_ schema: JSONValue) -> [String] {
        properties(schema).map { Array($0.keys).sorted() } ?? []
    }

    // MARK: - Internals

    static func additionalPropertiesForbidden(_ schema: JSONValue) -> Bool {
        schema.objectValue?["additionalProperties"] == .bool(false)
    }

    static func properties(_ schema: JSONValue) -> [String: JSONValue]? {
        schema.objectValue?["properties"]?.objectValue
    }

    /// `null`, empty, or missing arguments parse as an empty object; nil
    /// when the bytes are not a JSON object.
    static func argumentObject(in arguments: Data) -> [String: JSONValue]? {
        if arguments.isEmpty { return [:] }
        if let text = String(data: arguments, encoding: .utf8) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == "null" { return [:] }
        }
        return (try? JSONDecoder().decode(JSONValue.self, from: arguments))?.objectValue
    }

    /// Every accepted spelling → the declared name it stands for. A declared
    /// name always maps to itself, even when it is another's twin.
    static func declaredSpellings(_ props: [String: JSONValue]) -> [String: String] {
        var map: [String: String] = [:]
        for name in props.keys { map[name] = name }
        // In order, so a twin two names share goes to the same one every run.
        for name in props.keys.sorted() {
            let camel = camelCase(name)
            for alias in [camel, snakeCase(name), idSpelling(name), idSpelling(camel)].compactMap({ $0 }) where map[alias] == nil {
                map[alias] = name
            }
        }
        return map
    }

    /// `proposalId` ↔ `proposalID`: an id as one answer spells it, passed
    /// back as another tool spells it (handout 31).
    static func idSpelling(_ name: String) -> String? {
        if name.hasSuffix("Id") { return name.dropLast(2) + "ID" }
        if name.hasSuffix("ID"), name.count > 2 { return name.dropLast(2) + "Id" }
        return nil
    }

    /// `foo_bar` → `fooBar`; a name without underscores is returned as is.
    static func camelCase(_ name: String) -> String {
        let parts = name.split(separator: "_", omittingEmptySubsequences: true)
        guard parts.count > 1, let first = parts.first else { return name }
        return String(first) + parts.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
    }

    /// `fooBar` → `foo_bar`, an acronym kept whole: `observationID` → `observation_id`,
    /// `ADQLQuery` → `adql_query`, `rowIDs` → `row_ids`.
    static func snakeCase(_ name: String) -> String {
        let letters = Array(name)
        var out = ""
        for (i, ch) in letters.enumerated() {
            guard ch.isUppercase else {
                out.append(ch)
                continue
            }
            if i > 0, letters[i - 1] != "_" {
                let next = i + 1 < letters.count ? letters[i + 1] : nil
                let plural = next == "s" && (i + 2 == letters.count || letters[i + 2].isUppercase)
                let endsAcronym = next?.isLowercase == true && !plural
                if !letters[i - 1].isUppercase || endsAcronym { out.append("_") }
            }
            out.append(contentsOf: ch.lowercased())
        }
        return out
    }
}

extension JSONValue {
    var objectValue: [String: JSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }
}

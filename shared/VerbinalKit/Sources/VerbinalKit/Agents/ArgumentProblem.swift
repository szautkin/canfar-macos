// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Why a tool could not read its arguments, in words (plan 74 A-B1): the
/// decoder's own text — "DecodingError.keyNotFound: Key 'mode' not found in
/// keyed decoding container … CodingKeys(stringValue: "mode", intValue:
/// nil)" — is the code's inside, not an answer. The router names what a
/// schema requires before a tool decodes; this words what is left: a value
/// of the wrong kind, a null, a word a tool does not take, or an argument a
/// tool needs that its schema does not say.
public enum ArgumentProblem {
    /// `error` in words when it is the decoder's; else as it describes itself.
    public static func said(_ error: any Error) -> String {
        guard let decoding = error as? DecodingError else { return "\(error)" }
        switch decoding {
        case .keyNotFound(let key, let context):
            return "`\(path(context.codingPath + [key]))` is required"
        case .typeMismatch(let type, let context):
            return "`\(path(context.codingPath))` must be \(kind(type))"
        case .valueNotFound(let type, let context):
            return "`\(path(context.codingPath))` must be \(kind(type)), not null"
        case .dataCorrupted(let context):
            guard !context.codingPath.isEmpty else {
                // 1.5 for a whole number: "not valid JSON", naming no argument (QA 76-C-2).
                if let number = unrepresentable(context.underlyingError) {
                    return "\(number) does not fit the argument it is given for: a whole number takes no fraction (man gives each argument's type)"
                }
                return "the arguments are not JSON: give an object of named arguments"
            }
            // A word an enum does not have: "Cannot initialize Mode from invalid String value foo".
            if context.debugDescription.hasPrefix("Cannot initialize") {
                return "`\(path(context.codingPath))` is not one of the values it takes (man lists them)"
            }
            return "`\(path(context.codingPath))`: \(context.debugDescription)"
        @unknown default:
            return "\(error)"
        }
    }

    /// The number in the decoder's "Number 1.5 is not representable in Swift.".
    static func unrepresentable(_ error: (any Error)?) -> String? {
        guard let detail = (error as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String,
              detail.hasPrefix("Number "), detail.hasSuffix(" is not representable in Swift.") else { return nil }
        return String(detail.dropFirst("Number ".count).dropLast(" is not representable in Swift.".count))
    }

    /// `items[0].rating`, as an argument is written.
    static func path(_ keys: [any CodingKey]) -> String {
        var written = ""
        for key in keys {
            if let index = key.intValue, key.stringValue.hasPrefix("Index") || key.stringValue == "\(index)" {
                written += "[\(index)]"
            } else {
                written += written.isEmpty ? key.stringValue : ".\(key.stringValue)"
            }
        }
        return written.isEmpty ? "arguments" : written
    }

    /// What a value of `type` is, as a JSON argument.
    static func kind(_ type: Any.Type) -> String {
        let name = String(describing: type)
        if name.hasPrefix("Array") || name.hasPrefix("[") { return "a list" }
        if name.hasPrefix("Dictionary") { return "an object" }
        if name.contains("Int") { return "a whole number" }
        if name.contains("Double") || name.contains("Float") || name.contains("Decimal") { return "a number" }
        if name.contains("Bool") { return "true or false" }
        if name.contains("String") { return "a string" }
        return "a \(name)"
    }
}

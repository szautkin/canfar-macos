// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import OracleKit
import VerbinalKit
@testable import Verbinal

/// E5 (plan 96), as both events oracles hold an event's data to it.
enum EventPayloadCheck {
    /// The event is one of the catalogue's, and its data holds its type's declared fields, of their
    /// kinds and words, and no CANARY.
    static func require(_ name: String, _ data: [String: JSONValue]) throws {
        guard let type = AppEventCatalogue.catalogue.types.first(where: { $0.name == name }) else {
            return try Oracle.require(false, "Every event told is one of the catalogue's", observed: name)
        }
        let text = String(decoding: try JSONEncoder().encode(data), as: UTF8.self)
        try Oracle.require(!text.localizedCaseInsensitiveContains("canary"),
                           "\(name)'s data holds no word a person or a service wrote", observed: text)
        let declared = Set(type.fields.map(\.name))
        try Oracle.require(Set(data.keys).isSubset(of: declared), "\(name) holds only its declared fields",
                           observed: "\(Set(data.keys).subtracting(declared).sorted())")
        for field in type.fields {
            guard let value = data[field.name] else {
                try Oracle.require(!field.required, "\(name) always has \(field.name)", observed: text)
                continue
            }
            let fits: Bool = switch (field.kind, value) {
            case (.id, .string(let id)): !id.isEmpty && !id.contains(" ")
            case (.word(let words), .string(let word)): words.contains(word)
            case (.integer, .int), (.boolean, .bool): true
            case (.number, .int), (.number, .double): true
            default: false
            }
            try Oracle.require(fits, "\(name)'s \(field.name) is \(field.kind)", observed: "\(value)")
        }
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// A tool's arguments with the names it was called by (plan 69): a tool that
/// steers a screen all or nothing refuses an argument its schema does not
/// have, as it refuses a value it does not have, rather than doing the rest.
struct NamedArgs<Inner: Decodable & Sendable>: Decodable, Sendable {
    let args: Inner
    let names: Set<String>

    private struct Name: CodingKey {
        let stringValue: String
        init?(stringValue: String) { self.stringValue = stringValue }
        var intValue: Int? { nil }
        init?(intValue: Int) { nil }
    }

    init(from decoder: any Decoder) throws {
        args = try Inner(from: decoder)
        names = Set(try decoder.container(keyedBy: Name.self).allKeys.map(\.stringValue))
    }

    /// The names given that `definition`'s schema does not have, in order.
    func unknown(to definition: AIToolDefinition) -> [String] {
        guard case .object(let schema) = definition.inputSchema, case .object(let properties)? = schema["properties"] else { return [] }
        return names.subtracting(properties.keys).sorted()
    }

    /// Why `definition`'s tool refuses this call: an argument it does not take, named; nil when it takes them all.
    func refusal(by definition: AIToolDefinition) -> ToolFailureReason? {
        let unknown = unknown(to: definition)
        guard !unknown.isEmpty else { return nil }
        let said = unknown.map { "`\($0)`" }.joined(separator: ", ")
        return .invalidArgument("\(definition.name) takes no \(said): list_apps says which screen's tools take what")
    }
}

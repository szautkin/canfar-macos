// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What a service says of itself at its VOSI `/availability`: whether it is
/// available, and its note — "service is in read-only mode". A service can
/// answer 200 and still say it is not available (plan 52 E4).
public struct VOSIAvailability: Equatable, Sendable {
    public let available: Bool
    public let note: String?

    public init(available: Bool, note: String?) {
        self.available = available
        self.note = note
    }

    /// Nil when `data` is not an availability document.
    public init?(_ data: Data) {
        guard let root = try? XMLTreeElement.parse(data) else { return nil }
        let elements = [root] + root.descendants
        func text(_ name: String) -> String? {
            let value = elements.first { $0.name == name }?.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return value?.isEmpty == false ? value : nil
        }
        // An `xs:boolean`, and nothing else.
        switch text("available")?.lowercased() {
        case "true", "1": available = true
        case "false", "0": available = false
        default: return nil
        }
        note = text("note")
    }
}

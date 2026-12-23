// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit

/// A viewer's recently opened files, newest first — what its empty screen offers.
/// Each viewer adds its own tool in an extension.
struct ListRecentFilesTool: JSONReadTool {
    typealias Args = EmptyArgs
    struct Entry: Encodable, Sendable { let name: String; let path: String }
    let definition: AIToolDefinition
    let snapshot: @Sendable () async -> [Entry]
    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> [Entry] { await snapshot() }

    static func definition(_ name: String, _ description: String) -> AIToolDefinition {
        AIToolDefinition.withStaticSchema(name: name, description: description,
                                          schema: #"{"type":"object","properties":{},"additionalProperties":false}"#)
    }
}

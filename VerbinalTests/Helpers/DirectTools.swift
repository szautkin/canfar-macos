// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// The app's tools run directly, their replies read. A call held to the tool's
/// schema, as an assistant's is, goes through `RoutedCall`.
@MainActor
struct DirectTools {
    typealias Reply = (ok: Bool, body: [String: Any], text: String)
    private let tools: [String: any AITool]
    private let context = AIToolContext(origin: .external(clientID: "t"), proposals: InMemoryProposalStore(),
                                        budget: ProposalBudget(limit: 999))

    init(_ state: AppState) {
        tools = Dictionary(state.makeAgentTools().map { ($0.definition.name, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func call(_ name: String, _ json: String) async throws -> Reply {
        try await call(name, data: Data(json.utf8))
    }

    func call(_ name: String, _ arguments: [String: JSONValue]) async throws -> Reply {
        try await call(name, data: try JSONEncoder().encode(arguments))
    }

    private func call(_ name: String, data arguments: Data) async throws -> Reply {
        let tool = try XCTUnwrap(tools[name], name)
        let result = await tool.invoke(arguments: arguments, context: context)
        if case .data(let data) = result {
            return (true, (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:], String(decoding: data, as: UTF8.self))
        }
        return (false, [:], "\(result)")
    }
}

extension AppState {
    /// One tool of this app's, run directly.
    func callDirectly(_ name: String, _ json: String) async throws -> DirectTools.Reply {
        try await DirectTools(self).call(name, json)
    }
}

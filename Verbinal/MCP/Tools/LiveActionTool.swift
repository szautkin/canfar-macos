// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// A live UI action for an agent — a click, not a proposal: decode the
/// arguments, perform, and answer `{ "applied": true }` or the reason it
/// could not. One implementation instead of the same forty lines per tool.
struct LiveActionTool<Args: Decodable & Sendable>: AITool {
    static var verbClass: VerbClass { .viewState }
    static var agentSafe: Bool { true }

    struct Output: Encodable, Sendable {
        let applied: Bool
    }

    let definition: AIToolDefinition
    /// Returns why the action could not be done, or nil when it was.
    let perform: @Sendable (Args) async -> String?

    func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
        let perform = perform
        return await LiveViewTool<Args, Output>(definition: definition) { args in
            if let reason = await perform(args) { return .failure(.invalidArgument(reason)) }
            return .success(Output(applied: true))
        }.invoke(arguments: arguments, context: context)
    }
}

struct LiveViewTool<Args: Decodable & Sendable, Output: Encodable & Sendable>: AITool {
    static var verbClass: VerbClass { .viewState }
    static var agentSafe: Bool { true }

    let definition: AIToolDefinition
    /// The view after the change, or why it could not be made.
    let perform: @Sendable (Args) async -> Result<Output, ToolFailureReason>

    func invoke(arguments: Data, context: AIToolContext) async -> ToolResult {
        let args: Args
        do {
            args = try decodedArguments(Args.self, from: arguments)
        } catch {
            return .failed(.invalidArgument(ArgumentProblem.said(error)))
        }
        switch await perform(args) {
        case .failure(let reason): return .failed(reason)
        case .success(let output):
            // Dates as every other tool's answer writes them.
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            do { return .data(try encoder.encode(output)) } catch { return .failed(.backendError(errorWords(error))) }
        }
    }
}

// MARK: - Tabs and observation detail

enum ViewerTabActions {
    struct CloseArgs: Decodable, Sendable {
        let kind: String
        var index: Int?
    }

    static func closeTab(perform: @escaping @Sendable (CloseArgs) async -> String?) -> LiveActionTool<CloseArgs> {
        LiveActionTool(
            definition: AIToolDefinition.withStaticSchema(
                name: "close_tab",
                description: "Close a viewer tab. `kind`: fits or cube. `index` is the 0-based position list_open_tabs reports; omit it to close the active tab. Closing shifts the indices of later tabs, so close from the highest index down when closing several. The last cube closed leaves the Cube Viewer one empty tab. Live-applied; no proposal.",
                schema: #"""
                {
                  "type": "object",
                  "required": ["kind"],
                  "properties": {
                    "kind": { "type": "string", "enum": ["fits", "cube"] },
                    "index": { "type": "integer", "minimum": 0 }
                  },
                  "additionalProperties": false
                }
                """#),
            perform: perform)
    }
}

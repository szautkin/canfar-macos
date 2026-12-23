// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// Thin Windows-wire tools that aren't 1:1 renames of a Mac tool.
// 1:1 renames use `AliasedToolBox` in AppState+AgentTools.

// MARK: - run_search

/// Execute the current Search form (the Search button) — Windows wire name.
struct RunSearchTool: LiveStateTool {
    typealias Args = EmptyArgs
    typealias Output = SetSearchFormTool.Output


    let definition = AIToolDefinition.withStaticSchema(
        name: "run_search",
        description: "Press the Search button: run the current Search form (form → ADQL → Results tab + Recent Searches entry). Equivalent to `set_search_form` with `execute: true` and no field patches. Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    let execute: @Sendable () async -> SetSearchFormTool.Outcome

    func answer(_ args: EmptyArgs) async throws -> Output {
        let outcome = await execute()
        if let message = outcome.error { throw ToolFailureReason.invalidArgument(message) }
        return Output(outcome)
    }
}

// MARK: - set_search_constraints

/// Patch only the data-train facet selections — Windows wire name.
struct SetSearchConstraintsTool: LiveStateTool {

    struct Args: Decodable, Sendable {
        var bands: [String]?
        var collections: [String]?
        var instruments: [String]?
        var filters: [String]?
        var calLevels: [String]?
        var dataTypes: [String]?
        var obsTypes: [String]?
    }

    struct Output: Encodable, Sendable {
        let applied: Bool
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "set_search_constraints",
        description: "Set/clear the Search form's Additional Constraints data-train facet selections (bands, collections, instruments, filters, calLevels, dataTypes, obsTypes). Arrays replace the current selection; setting a column unticks, in the columns to its right not given in the same call, what no longer goes with it (the panel's rule). Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            \#(SetSearchFormTool.dataTrainProperties)
          },
          "additionalProperties": false
        }
        """#
    )

    let apply: @Sendable (SetSearchFormTool.Args) async -> SetSearchFormTool.Outcome

    func answer(_ args: Args) async throws -> Output {
        var patch = SetSearchFormTool.Args()
        patch.bands = args.bands
        patch.collections = args.collections
        patch.instruments = args.instruments
        patch.filters = args.filters
        patch.calLevels = args.calLevels
        patch.dataTypes = args.dataTypes
        patch.obsTypes = args.obsTypes
        let outcome = await apply(patch)
        if let message = outcome.error { throw ToolFailureReason.invalidArgument(message) }
        return Output(applied: true)
    }
}

// MARK: - execute_adql_query

/// Run the ADQL editor contents — Windows wire name.
struct ExecuteADQLQueryTool: LiveStateTool {
    typealias Output = SetADQLEditorTool.Output


    struct Args: Decodable, Sendable {
        var adql: String?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "execute_adql_query",
        description: "Execute ADQL from the editor tab. Optional `adql` replaces the editor text first; omit to run the current editor contents. Switches to the ADQL tab. Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "adql": { "type": "string", "minLength": 1 }
          },
          "additionalProperties": false
        }
        """#
    )

    let apply: @Sendable (SetADQLEditorTool.Args) async -> SetADQLEditorTool.Outcome

    func answer(_ args: Args) async throws -> Output {
        let outcome = await apply(SetADQLEditorTool.Args(adql: args.adql, execute: true))
        if let message = outcome.error { throw ToolFailureReason.invalidArgument(message) }
        return Output(outcome)
    }
}

// MARK: - load_recent_search / run_saved_query

struct LoadRecentSearchTool: LiveStateTool {

    struct Args: Decodable, Sendable {
        /// 0-based index into `list_recent_searches`, or a recent-search UUID.
        var index: Int?
        var recentSearchID: String?
    }

    struct Output: Encodable, Sendable {
        let applied: Bool
        let target: String
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "load_recent_search",
        description: "Load a recent search into the Search form (side-panel Load). Pass `index` (0-based from `list_recent_searches`) or `recentSearchID` (UUID). Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "index": { "type": "integer", "minimum": 0 },
            "recentSearchID": { "type": "string" }
          },
          "additionalProperties": false
        }
        """#
    )

    let apply: @Sendable (Args) async -> ToolFailureReason?

    func answer(_ args: Args) async throws -> Output {
        let target: String
        switch (args.index, args.recentSearchID) {
        case (nil, nil):
            throw ToolFailureReason.invalidArgument("provide index or recentSearchID")
        case (.some, .some):
            throw ToolFailureReason.invalidArgument("provide index or recentSearchID, not both")
        case (let index?, nil):
            target = "index \(index)"
        case (nil, let id?):
            target = id
        }
        if let failure = await apply(args) { throw failure }
        return Output(applied: true, target: target)
    }
}

struct RunSavedQueryTool: LiveStateTool {

    struct Args: Decodable, Sendable {
        var name: String?
        var savedQueryID: String?
    }

    struct Output: Encodable, Sendable {
        let applied: Bool
        let target: String
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "run_saved_query",
        description: "Load a saved ADQL query into the editor and run it (side-panel Run). Pass `name` (exact title from `list_saved_queries`) or `savedQueryID` (UUID). Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "name": { "type": "string", "minLength": 1 },
            "savedQueryID": { "type": "string" }
          },
          "additionalProperties": false
        }
        """#
    )

    let apply: @Sendable (Args) async -> ToolFailureReason?

    func answer(_ args: Args) async throws -> Output {
        let target: String
        switch (args.name, args.savedQueryID) {
        case (nil, nil):
            throw ToolFailureReason.invalidArgument("provide name or savedQueryID")
        case (.some, .some):
            throw ToolFailureReason.invalidArgument("provide name or savedQueryID, not both")
        case (let name?, nil):
            target = name
        case (nil, let id?):
            target = id
        }
        if let failure = await apply(args) { throw failure }
        return Output(applied: true, target: target)
    }
}

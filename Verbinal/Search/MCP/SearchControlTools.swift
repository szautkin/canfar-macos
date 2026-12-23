// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Search-form control tools — read and steer the live search form the
/// user sees: constraint fields, the data-train cascade (`DataTrainTools.swift`),
/// the ADQL editor (`SetADQLEditorTool.swift`), the Search/Results/ADQL sub-tab,
/// quick-search links, and the recent-searches side panel
/// (`RecentSearchWriteTools.swift`). Capability
/// closures are injected by the app at wiring time; the tools themselves
/// stay UI-framework-free.

// MARK: - get_search_form

/// Read the live search form: every constraint field, data-train
/// selections, resolver status, the selected sub-tab, and the ADQL the
/// form would generate.
struct GetSearchFormTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable {
        // Observation constraints
        let observationID: String
        let piName: String
        let proposalID: String
        let proposalTitle: String
        let proposalKeywords: String
        let dataRelease: String
        let publicOnly: Bool
        let intent: String

        // Spatial constraints
        let target: String
        let resolver: String
        let pixelScale: String
        /// The cone's radius in degrees: the Radius field's, else 1′ (plan
        /// 30 R1). A radius typed after the target takes precedence.
        var searchRadius: Double = ADQL.defaultSearchRadius
        /// Downloads from the results cut to the search's circle.
        let spatialCutout: Bool
        let resolverStatus: String
        let resolvedRA: String?
        let resolvedDec: String?

        // Temporal constraints
        let observationDate: String
        let datePreset: String
        let integrationTime: String
        let timeSpan: String

        // Spectral constraints
        let spectralCoverage: String
        let spectralSampling: String
        let resolvingPower: String
        let bandpassWidth: String
        let restFrameEnergy: String
        /// Downloads from the results cut to the search's wavelengths.
        let spectralCutout: Bool

        // Data-train (additional constraints) multi-selections
        let bands: [String]
        let collections: [String]
        let instruments: [String]
        let filters: [String]
        let calLevels: [String]
        let dataTypes: [String]
        let obsTypes: [String]

        // Meta
        let selectedTab: String
        let isSearching: Bool
        let searchError: String?
        /// The ADQL `executeSearch` would run right now.
        let generatedADQL: String
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_search_form",
        description: "Read the live Search form the user sees: every constraint field (observation, spatial, temporal, spectral), the data-train multi-selections (bands/collections/instruments/filters/calLevels/dataTypes/obsTypes), target-resolver status, the selected sub-tab (search/results/adql), whether a search is running, and `generatedADQL` — the query the form would execute right now. Use with `set_search_form` to fill the form the same way the user would.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    let snapshot: @Sendable () async -> Output

    func handle(_ args: EmptyArgs, context: AIToolContext) async throws -> Output {
        await snapshot()
    }
}

// MARK: - set_search_form

/// Fill the live search form's fields (any subset), optionally executing
/// the search — exactly what the user does by typing and pressing Search.
/// Live-applied view state; no proposal.
struct SetSearchFormTool: LiveStateTool {

    struct Args: Decodable, Sendable {
        // Observation
        var observationID: String?
        var piName: String?
        var proposalID: String?
        var proposalTitle: String?
        var proposalKeywords: String?
        var dataRelease: String?
        var publicOnly: Bool?
        var intent: String?
        // Spatial
        var target: String?
        var resolver: String?
        var pixelScale: String?
        var searchRadius: Double?
        var spatialCutout: Bool?
        // Temporal
        var observationDate: String?
        var datePreset: String?
        var integrationTime: String?
        var timeSpan: String?
        // Spectral
        var spectralCoverage: String?
        var spectralSampling: String?
        var resolvingPower: String?
        var bandpassWidth: String?
        var restFrameEnergy: String?
        var spectralCutout: Bool?
        // Data train
        var bands: [String]?
        var collections: [String]?
        var instruments: [String]?
        var filters: [String]?
        var calLevels: [String]?
        var dataTypes: [String]?
        var obsTypes: [String]?
        // Action
        var execute: Bool?
        /// With `execute`, false: answer at once that it has started.
        var wait: Bool?

        init() {}
    }

    /// What the wiring reports back after applying (and optionally
    /// executing) the form change.
    struct Outcome: Sendable {
        var error: String? = nil
        var executed: Bool = false
        var resultCount: Int? = nil
        var searchError: String? = nil
        /// The person pressed Cancel while it ran.
        var cancelled: Bool = false
        /// Run without waiting (`wait: false`): it has started, and goes on.
        var started: Bool = false
    }

    /// Also `run_search`'s reply — the same button, reached two ways.
    struct Output: Encodable, Sendable {
        let applied: Bool
        let executed: Bool
        let resultCount: Int?
        let searchError: String?
        let cancelled: Bool
        /// It runs on; `cancel_search` stops it (plan 30 R2).
        let started: Bool

        init(_ outcome: Outcome) {
            applied = true
            executed = outcome.executed
            resultCount = outcome.resultCount
            searchError = outcome.searchError
            cancelled = outcome.cancelled
            started = outcome.started
        }
    }

    /// The data-train selections, as `set_search_constraints` takes them too.
    static let dataTrainProperties = #"""
    "bands":       { "type": "array", "items": { "type": "string" } },
    "collections": { "type": "array", "items": { "type": "string" } },
    "instruments": { "type": "array", "items": { "type": "string" } },
    "filters":     { "type": "array", "items": { "type": "string" } },
    "calLevels":   { "type": "array", "items": { "type": "string" } },
    "dataTypes":   { "type": "array", "items": { "type": "string" } },
    "obsTypes":    { "type": "array", "items": { "type": "string" } }
    """#

    let definition = AIToolDefinition.withStaticSchema(
        name: "set_search_form",
        description: "Fill the live Search form's fields — the same fields the user types into. All fields optional; provide only what should change. Field syntax matches the UI: ranges like `2020..2021`, operators like `> 2019`, wildcards like `ia*`. Data-train arrays (bands, collections, instruments, filters, calLevels, dataTypes, obsTypes) replace the current selection; setting a column unticks, in the columns to its right not given in the same call, what no longer goes with it (the panel's rule). Pass `execute: true` to run the search afterwards (results land in the Results tab, and the search is auto-saved to Recent Searches like a user-run search). Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "properties": {
            "observationID":    { "type": "string" },
            "piName":           { "type": "string" },
            "proposalID":       { "type": "string" },
            "proposalTitle":    { "type": "string" },
            "proposalKeywords": { "type": "string" },
            "dataRelease":      { "type": "string" },
            "publicOnly":       { "type": "boolean" },
            "intent":           { "type": "string", "enum": ["any", "science", "calibration"] },
            "target":           { "type": "string", "description": "Target name or coordinates, as the user would type them." },
            "resolver":         { "type": "string", "enum": ["all", "simbad", "ned", "vizier", "none"] },
            "pixelScale":       { "type": "string" },
            "searchRadius":     { "type": "number", "minimum": 0, "description": "The cone's radius in degrees (the Radius field); 0 clears it to the default 1′. A radius typed after the target (\"M101 0.2deg\") takes precedence." },
            "spatialCutout":    { "type": "boolean", "description": "Downloads from the results take only the part of each file within the search's circle (cut on CADC's side), as CADC's search page offers." },
            "observationDate":  { "type": "string" },
            "datePreset":       { "type": "string", "enum": ["none", "past24Hours", "pastWeek", "pastMonth"] },
            "integrationTime":  { "type": "string" },
            "timeSpan":         { "type": "string" },
            "spectralCoverage": { "type": "string" },
            "spectralSampling": { "type": "string" },
            "resolvingPower":   { "type": "string" },
            "bandpassWidth":    { "type": "string" },
            "restFrameEnergy":  { "type": "string" },
            "spectralCutout":   { "type": "boolean", "description": "Downloads from the results take only the search's wavelengths of each file that has them." },
            \#(SetSearchFormTool.dataTrainProperties),
            "execute":     { "type": "boolean", "description": "Run the search after applying the fields." },
            "wait":        { "type": "boolean", "description": "With `execute`: false answers at once that it has started (`started: true`) — get_search_results then says `state: searching` until its results are there; cancel_search stops it. Default true: the answer waits for the results." }
          },
          "additionalProperties": false
        }
        """#
    )

    let apply: @Sendable (Args) async -> Outcome

    func answer(_ args: Args) async throws -> Output {
        let outcome = await apply(args)
        if let message = outcome.error { throw ToolFailureReason.invalidArgument(message) }
        return Output(outcome)
    }
}

// MARK: - reset_search_form

/// Clear every search-form field — the form's Reset button.
struct ResetSearchFormTool: LiveStateTool {
    typealias Args = EmptyArgs


    struct Output: Encodable, Sendable {
        let applied: Bool
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "reset_search_form",
        description: "Clear every Search form field and data-train selection — the form's Reset button. Does not touch loaded results, saved queries, or recent searches. Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    let reset: @Sendable () async -> Void

    func answer(_ args: EmptyArgs) async throws -> Output {
        await reset()
        return Output(applied: true)
    }
}

// MARK: - cancel_search

/// The Cancel button beside the search spinner (form and ADQL editor).
struct CancelSearchTool: LiveStateTool {
    typealias Args = EmptyArgs


    struct Output: Encodable, Sendable {
        /// False when no search was running — nothing was stopped.
        let cancelled: Bool
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "cancel_search",
        description: "Stop the search that is running — the Cancel button beside the Search spinner, on the form and in the ADQL editor. The results already shown stay, and a cancelled search is not kept in Recent Searches. `cancelled` is false when no search was running. A `run_search` / `execute_adql_query` that was waiting reports `cancelled: true`. Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    let cancel: @Sendable () async -> Bool

    func answer(_ args: EmptyArgs) async throws -> Output {
        Output(cancelled: await cancel())
    }
}

// MARK: - select_search_tab

/// Switch the Search view's sub-tab (Search form / Results / ADQL).
struct SelectSearchTabTool: LiveStateTool {

    struct Args: Decodable, Sendable {
        let tab: String
    }

    struct Output: Encodable, Sendable {
        let applied: Bool
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "select_search_tab",
        description: "Switch the Search view's sub-tab: `search` (the constraint form), `results` (the results table), or `adql` (the raw-query editor). Also navigates the app to Search if it's elsewhere. Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "required": ["tab"],
          "properties": {
            "tab": { "type": "string", "enum": ["search", "results", "adql"] }
          },
          "additionalProperties": false
        }
        """#
    )

    /// Returns an error message on failure, or nil when applied.
    let select: @Sendable (String) async -> String?

    func answer(_ args: Args) async throws -> Output {
        if let message = await select(args.tab) { throw ToolFailureReason.invalidArgument(message) }
        return Output(applied: true)
    }
}

// MARK: - quick_search

/// One-click "narrow by this value" — the results table's quick-search
/// cell links. Overwrites just that form field and re-runs the search.
struct QuickSearchTool: LiveStateTool {

    struct Args: Decodable, Sendable {
        let columnID: String
        let value: String
    }

    struct Outcome: Sendable {
        var error: String? = nil
        var resultCount: Int? = nil
        var searchError: String? = nil
    }

    struct Output: Encodable, Sendable {
        let applied: Bool
        let resultCount: Int?
        let searchError: String?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "quick_search",
        description: "The results table's one-click \"narrow by this value\" links, as a tool: overwrite a single quick-searchable form field (piname, proposalid, targetname, collection, or instrument) with `value` and re-run the search — leaving all other constraints in place so you drill into the current result set. Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "required": ["columnID", "value"],
          "properties": {
            "columnID": { "type": "string", "enum": ["piname", "proposalid", "targetname", "collection", "instrument"] },
            "value":    { "type": "string", "minLength": 1 }
          },
          "additionalProperties": false
        }
        """#
    )

    let run: @Sendable (String, String) async -> Outcome

    func answer(_ args: Args) async throws -> Output {
        let outcome = await run(args.columnID, args.value)
        if let message = outcome.error { throw ToolFailureReason.invalidArgument(message) }
        return Output(applied: true, resultCount: outcome.resultCount, searchError: outcome.searchError)
    }
}

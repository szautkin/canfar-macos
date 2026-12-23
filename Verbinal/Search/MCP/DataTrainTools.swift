// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

// MARK: - get_data_train_options

/// Read the data-train cascade's available options per column, filtered
/// by the current upstream selections (what the user sees in the
/// "Additional Constraints" checkboxes).
struct GetDataTrainOptionsTool: JSONReadTool {
    typealias Args = EmptyArgs

    struct Output: Encodable, Sendable {
        let columns: [Column]
        let lastRefreshedISO: String?
        let isRefreshing: Bool
        let error: String?

        struct Column: Encodable, Sendable {
            let index: Int
            let id: String
            let title: String
            let options: [String]
            let selected: [String]
            let truncated: Bool
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_search_constraints",
        description: "Read the Search form's Additional Constraints data-train cascade: for each of the 7 columns (band, collection, instrument, filter, calLevel, dataType, obsType) the currently-available options — filtered by upstream selections, exactly what the user sees — plus the current selections and when the facet data was last refreshed from CADC. Long option lists are capped per column (`truncated: true`). Use the values with `set_search_constraints` / `set_search_form`.",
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

// MARK: - refresh_data_train

/// Re-fetch the data-train facet data from CADC — the panel's refresh
/// button.
struct RefreshDataTrainTool: LiveStateTool {
    typealias Args = EmptyArgs


    struct Refreshed: Sendable {
        let error: String?
        let lastRefreshedISO: String?
    }

    struct Output: Encodable, Sendable {
        let applied: Bool
        let lastRefreshedISO: String?
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "refresh_data_train",
        description: "Re-fetch the data-train facet data (bands/collections/instruments/…) from CADC — the \"Additional Constraints\" panel's refresh button. Blocks until the fetch completes. Live-applied; no proposal.",
        schema: #"""
        {
          "type": "object",
          "properties": {},
          "additionalProperties": false
        }
        """#
    )

    let refresh: @Sendable () async -> Refreshed

    func answer(_ args: EmptyArgs) async throws -> Output {
        let result = await refresh()
        if let message = result.error { throw ToolFailureReason.backendError(message) }
        return Output(applied: true, lastRefreshedISO: result.lastRefreshedISO)
    }
}

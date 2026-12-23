// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Search: ADQL — the schema, the checker, the editor — and running saved and recent searches.
extension AppState {
    // MARK: - Search form loading

    func makeLoadSavedSearchTool(
        savedStore: SavedQueryStore, recentStore: RecentSearchStore
    ) -> LoadSavedSearchTool {
        let activity = agentsService.activityStore
        return LoadSavedSearchTool(apply: { [weak self] savedID, recentID in
            guard let self else { return .backendError("App state unavailable") }
            return await MainActor.run {
                if let savedID {
                    guard let uuid = UUID(uuidString: savedID),
                          let query = savedStore.queries.first(where: { $0.id == uuid }) else {
                        return .unknownTarget("Saved query not found: \(savedID)")
                    }
                    self.pendingSearchLoad = AppState.PendingSearchLoad(kind: .adql(query.adql))
                    self.navigateTo(.search)
                    activity.append(.live(
                        kind: "load_saved_search",
                        summary: "Loaded saved query '\(query.name)' into the ADQL editor",
                        origin: .external(clientID: "load_saved_search")))
                    return nil
                }
                if let recentID {
                    guard let uuid = UUID(uuidString: recentID),
                          let recent = recentStore.searches.first(where: { $0.id == uuid }) else {
                        return .unknownTarget("Recent search not found: \(recentID)")
                    }
                    self.loadRecent(recent, via: "load_saved_search")
                    return nil
                }
                return .invalidArgument("Pass savedQueryID or recentSearchID")
            }
        })
    }

    func makeLoadRecentSearchTool(recentStore: RecentSearchStore) -> LoadRecentSearchTool {
        return LoadRecentSearchTool(apply: { [weak self] args in
            guard let self else { return .backendError("App state unavailable") }
            return await MainActor.run {
                let recent: RecentSearch
                if let id = args.recentSearchID {
                    guard let found = UUID(uuidString: id).flatMap({ uuid in
                        recentStore.searches.first(where: { $0.id == uuid })
                    }) else { return .unknownTarget("Recent search not found: \(id)") }
                    recent = found
                } else if let index = args.index {
                    guard recentStore.searches.indices.contains(index) else {
                        return .unknownTarget("Recent search index \(index) out of range (count=\(recentStore.searches.count))")
                    }
                    recent = recentStore.searches[index]
                } else {
                    return .invalidArgument("Pass index or recentSearchID")
                }
                self.loadRecent(recent, via: "load_recent_search")
                return nil
            }
        })
    }

    /// Puts a recent search back into the editor or the form it came from.
    private func loadRecent(_ recent: RecentSearch, via tool: String) {
        pendingSearchLoad = AppState.PendingSearchLoad(
            kind: recent.adql.map { .adql($0) } ?? .snapshot(recent.formSnapshot))
        navigateTo(.search)
        agentsService.activityStore.append(.live(
            kind: tool,
            summary: "Loaded recent search '\(recent.name)' into the \(recent.isFromEditor ? "ADQL editor" : "form")",
            origin: .external(clientID: tool)))
    }

    func makeRunSavedQueryTool(savedStore: SavedQueryStore) -> RunSavedQueryTool {
        let activity = agentsService.activityStore
        return RunSavedQueryTool(apply: { [weak self] args in
            guard let self else { return .backendError("App state unavailable") }
            return await MainActor.run {
                let query: SavedQuery
                if let id = args.savedQueryID {
                    guard let found = UUID(uuidString: id).flatMap({ uuid in
                        savedStore.queries.first(where: { $0.id == uuid })
                    }) else { return .unknownTarget("Saved query not found: \(id)") }
                    query = found
                } else if let name = args.name {
                    guard let found = savedStore.queries.first(where: { $0.name == name }) else {
                        return .unknownTarget("Saved query not found: \(name)")
                    }
                    query = found
                } else {
                    return .invalidArgument("Pass name or savedQueryID")
                }
                self.navigateTo(.search)
                self.searchModel.selectedTab = .adql
                self.searchModel.resultsModel.adqlQuery = query.adql
                activity.append(.live(
                    kind: "run_saved_query",
                    summary: "Ran saved query '\(query.name)'",
                    origin: .external(clientID: "run_saved_query")))
                Task { await self.searchModel.executeRawQuery(query.adql) }
                // A query the checker refuses is not sent: that is not "applied".
                let problems = ADQLValidator.problems(in: query.adql, schema: self.searchModel.tapSchema.cached)
                return problems.isEmpty ? nil
                    : .invalidArgument("Not sent: \(problems.map(\.summary).joined(separator: "; "))")
            }
        })
    }

    /// The search model's schema service, fetched on first use.
    func tapSchemaSource() -> @Sendable () async throws -> TapSchema {
        let service = searchModel.tapSchema
        return { try await service.schema() }
    }

    func makeDescribeTapSchemaTool() -> DescribeTapSchemaTool {
        DescribeTapSchemaTool(schema: tapSchemaSource())
    }

    func makeValidateADQLQueryTool() -> ValidateADQLQueryTool {
        let model = searchModel
        return ValidateADQLQueryTool(schema: tapSchemaSource(),
                                     editorText: { await MainActor.run { model.resultsModel.adqlQuery } })
    }

    func makeSetADQLEditorTool() -> SetADQLEditorTool {
        let activity = agentsService.activityStore
        return SetADQLEditorTool(apply: { [weak self] args in
            guard let self else { return .init(error: "App state unavailable") }
            let model = self.searchModel
            let prepared: String? = await MainActor.run {
                let text = args.adql ?? (args.generateFromForm == true
                    ? ADQLBuilder.buildQuery(formState: model.formState, resolverCoords: Self.resolverCoords(of: model))
                    : model.resultsModel.adqlQuery)
                // Refused before anything changes, so the editor stays as it was.
                if args.execute == true, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
                model.resultsModel.adqlQuery = text
                model.selectedTab = .adql
                if self.currentMode != .search { self.navigateTo(.search) }
                return text
            }
            guard let adql = prepared else {
                return .init(error: "The ADQL editor is empty — pass `adql` or `generateFromForm`")
            }
            let checked = await MainActor.run { model.identified(adql) }
            var outcome = SetADQLEditorTool.Outcome(adql: adql, identifier: IdentifierReport(checked))
            if args.execute == true {
                let attribution = await MainActor.run {
                    AgentAttribution.forLiveTool(label: "set_adql_editor", summary: "Ran a query from the ADQL editor")
                }
                if args.wait == false {
                    Task { @MainActor in
                        _ = await model.executeRawQuery(adql, fromEditor: true, attribution: attribution)
                    }
                    outcome.started = true
                } else {
                    (outcome.executed, outcome.resultCount, outcome.searchError, outcome.cancelled) =
                        Self.report(await model.executeRawQuery(adql, fromEditor: true, attribution: attribution))
                }
                // The editor shows the query as it runs; one refused was not run.
                if outcome.started || outcome.executed { outcome.adql = checked.adql }
            }
            await MainActor.run {
                activity.append(.live(
                    kind: "set_adql_editor",
                    summary: args.execute == true
                        ? "Set the ADQL editor and ran the query"
                        : "Set the ADQL editor",
                    origin: .external(clientID: "set_adql_editor")))
            }
            return outcome
        })
    }
}

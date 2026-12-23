// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct SavedQueriesView: View {
    var store: SavedQueryStore
    var onRun: (String) -> Void
    var onLoad: (String) -> Void
    var currentQuery: String

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                SidePanelHeader(
                    title: "Saved Queries", symbol: "bookmark", canClear: !store.queries.isEmpty,
                    confirmationName: "Clear Saved Queries",
                    question: String(localized: "Clear all saved queries (\(store.queries.count))?"),
                    onClear: { store.clear() })

                // Save current button
                if !currentQuery.isEmpty {
                    Button {
                        let name = String(localized: "Query — \(SharedFormatters.monthDayShortTime.string(from: Date()))")
                        store.save(SavedQuery(name: name, adql: currentQuery))
                    } label: {
                        Label("Save Current Query", systemImage: "bookmark")
                            .font(.caption2)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if store.queries.isEmpty {
                    HStack {
                        Spacer()
                        Text("No saved queries")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.vertical, 4)
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(store.queries) { query in
                                queryCard(query)
                            }
                        }
                    }
                    .frame(maxHeight: 200)
                }
            }
        }
        // The section, for an assistant to find with the person (plan 95 U4).
        .pointableArea("search.sidePanel.savedQueries", label: String(localized: "Saved Queries"))
    }

    @ViewBuilder
    private func queryCard(_ query: SavedQuery) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SidePanelName(name: query.name, date: query.savedAt, attribution: query.agentAttribution) {
                store.rename(query, to: $0)
            }

            Text(query.adql)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .truncationMode(.tail)

            HStack {
                Button("Run") { onRun(query.adql) }
                Button("Load") { onLoad(query.adql) }
                Spacer()
                Button("Remove", role: .destructive) { store.remove(query) }
            }
            .buttonStyle(.borderless)
            .font(.caption2)
        }
        .sidePanelCard()
        .pointableItem(query.name)
    }
}

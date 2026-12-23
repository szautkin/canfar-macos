// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct RecentSearchesView: View {
    var store: RecentSearchStore
    var onLoad: (RecentSearch) -> Void
    @State private var filterText = ""

    private var filteredSearches: [RecentSearch] {
        guard !filterText.isEmpty else { return store.searches }
        let query = filterText.lowercased()
        return store.searches.filter {
            $0.name.lowercased().contains(query) ||
            $0.formSnapshot.filterSummary().lowercased().contains(query)
        }
    }

    var body: some View {
        let matches = filteredSearches
        return GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                SidePanelHeader(
                    title: "Recent Searches", symbol: "clock.arrow.circlepath", canClear: !store.searches.isEmpty,
                    confirmationName: "Clear Recent Searches",
                    question: String(localized: "Clear all recent searches (\(store.searches.count))?"),
                    onClear: { store.clear() })

                if !store.searches.isEmpty {
                    TextField("Filter…", text: $filterText)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption2)
                }

                if matches.isEmpty {
                    HStack {
                        Spacer()
                        Text(store.searches.isEmpty ? "No recent searches" : "No matches")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.vertical, 4)
                } else {
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(matches) { search in
                                searchCard(search)
                            }
                        }
                    }
                    .frame(maxHeight: 200)
                }
            }
        }
        // The section, for an assistant to find with the person (plan 95 U4).
        .pointableArea("search.sidePanel.recentSearches", label: String(localized: "Recent Searches"))
    }

    @ViewBuilder
    private func searchCard(_ search: RecentSearch) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SidePanelName(name: search.name, date: search.savedAt, attribution: search.agentAttribution) {
                store.rename(search, to: $0)
            }

            Label {
                Text(search.detail)
            } icon: {
                if search.isFromEditor { Image(systemName: "curlybraces") }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .help(search.isFromEditor ? String(localized: "Run from the ADQL editor; loads back into it") : "")

            HStack {
                Button("Load") { onLoad(search) }
                Spacer()
                Button("Remove", role: .destructive) { store.remove(search) }
            }
            .buttonStyle(.borderless)
            .font(.caption2)
        }
        .sidePanelCard()
        .pointableItem(search.name)
    }
}

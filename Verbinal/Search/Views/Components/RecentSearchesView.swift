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
    @State private var editingId: UUID?
    @State private var editingName = ""

    private var filteredSearches: [RecentSearch] {
        guard !filterText.isEmpty else { return store.searches }
        let query = filterText.lowercased()
        return store.searches.filter {
            $0.name.lowercased().contains(query) ||
            $0.formSnapshot.filterSummary().lowercased().contains(query)
        }
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("Recent Searches", systemImage: "clock.arrow.circlepath")
                        .font(.caption.bold())
                    Spacer()
                    if !store.searches.isEmpty {
                        Button("Clear") { store.clear() }
                            .font(.caption2)
                            .buttonStyle(.borderless)
                    }
                }

                if !store.searches.isEmpty {
                    TextField("Filter…", text: $filterText)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption2)
                }

                if filteredSearches.isEmpty {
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
                            ForEach(filteredSearches) { search in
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
            HStack {
                if editingId == search.id {
                    TextField("Name", text: $editingName)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption2)
                        .onSubmit {
                            store.rename(search, to: editingName)
                            editingId = nil
                        }
                } else {
                    Text(search.name)
                        .font(.caption2.bold())
                        .lineLimit(1)
                        .help(search.name)  // a long name is cut on one line: whole on hover (QA 79, 79-S-4)
                        .onTapGesture(count: 2) {
                            editingId = search.id
                            editingName = search.name
                        }
                }
                #if os(macOS)
                if let attribution = search.agentAttribution {
                    AgentAttributionBadge(attribution: attribution)
                }
                #endif
                Spacer()
                Text(SharedFormatters.monthDayShortTime.string(from: search.savedAt))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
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
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 6).fill(.background.secondary))
        .pointableItem(search.name)
    }
}

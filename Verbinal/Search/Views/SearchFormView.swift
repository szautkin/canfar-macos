// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct SearchFormView: View {
    var searchModel: SearchFormModel

    /// A constraint column's least width: its pop-ups whole beside their
    /// labels. The four flow 4, 3, 2, then 1 a line as the form narrows —
    /// two at 720, beside a scroll bar that is always shown; kept four a
    /// line, they were 93 points each and cut (QA 84, 84-H-1).
    static let columnMin: CGFloat = 180

    var body: some View {
        VStack(spacing: 0) {
            // Scrollable form content
            ScrollView {
                VStack(spacing: 16) {
                    // The constraint columns, top aligned, as many a line as fit whole
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.columnMin), spacing: 12, alignment: .top)],
                              alignment: .leading, spacing: 12) {
                        ObservationConstraintsView(formState: searchModel.formState)
                            .pointableArea("search.observation", label: String(localized: "Observation constraints"))
                            .frame(maxWidth: .infinity)
                        SpatialConstraintsView(
                            formState: searchModel.formState,
                            resolution: searchModel.resolution,
                            onTargetChanged: { searchModel.targetChanged() }
                        )
                        .pointableArea("search.spatial", label: String(localized: "Spatial constraints"))
                        .frame(maxWidth: .infinity)
                        TemporalConstraintsView(formState: searchModel.formState)
                            .pointableArea("search.temporal", label: String(localized: "Temporal constraints"))
                            .frame(maxWidth: .infinity)
                        SpectralConstraintsView(formState: searchModel.formState)
                            .pointableArea("search.spectral", label: String(localized: "Spectral constraints"))
                            .frame(maxWidth: .infinity)
                    }

                    // Data train
                    DataTrainView(
                        dataTrainModel: searchModel.dataTrainModel,
                        formState: searchModel.formState
                    )
                    .pointableArea("search.dataTrain", label: String(localized: "Additional Constraints: collection, instrument and filter lists"))
                }
                .padding(16)
            }

            // Pinned action bar — never scrolls
            Divider()
            actionBar
        }
    }

    /// Fixed action bar at the bottom of the form — always visible.
    private var actionBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error = searchModel.searchError { SearchErrorLine(error: error) }
            actions
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button {
                Task { await searchModel.executeSearch() }
            } label: {
                HStack(spacing: 6) {
                    ZStack {
                        Image(systemName: "magnifyingglass")
                            .opacity(searchModel.isSearching ? 0 : 1)
                        if searchModel.isSearching {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    .frame(width: 16, height: 16)
                    Text("Search")
                }
                .frame(minWidth: 80)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(searchModel.isSearching)
            .keyboardShortcut(.return, modifiers: .command)
            .help("Execute search (⌘↩)")
            .pointable("search.run")

            SearchCancelButton(searchModel: searchModel)

            Button {
                searchModel.resetForm()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.counterclockwise")
                    Text("Reset")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(searchModel.isSearching)
            .help("Clear all filters")
            .pointable("search.reset")

            Spacer()
        }
    }
}

/// Why the last search failed or was not sent, on lines of its own: beside the buttons, a narrow window
/// cut off the part that says what to write (QA 100, S1). A service's long answer ends after eight
/// lines, whole in the tooltip.
struct SearchErrorLine: View {
    let error: String

    var body: some View {
        Label(error, systemImage: "exclamationmark.triangle")
            .font(.caption)
            .foregroundStyle(.red)
            .lineLimit(8)
            .fixedSize(horizontal: false, vertical: true)
            .help(error)
    }
}

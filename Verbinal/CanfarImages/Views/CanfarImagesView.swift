// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// Dashboard widget that surfaces the Skaha image catalogue with
/// per-image discovery status, segmented by session type. Sits
/// above `RecentLaunchesView` in the dashboard's right column.
///
/// Reuses the existing `GroupBox` + Label header rhythm from
/// `RecentLaunchesView` and `HeadlessJobsView` so the dashboard
/// reads as a unified set of panels rather than this one being a
/// special case.
///
/// The widget is read-only — it doesn't probe images itself.
/// Per-row "Inspect" and footer "More inspection…" both open the
/// existing `ImageDiscoverySheet` which owns the actual probe
/// flow. After the sheet dismisses, the widget refreshes its row
/// states from the coordinator's cache so freshly-discovered
/// rows render correctly.
struct CanfarImagesView: View {
    @Bindable var model: CanfarImagesModel
    /// Toggled by the parent (DashboardView via AppState) to
    /// present the existing image-discovery sheet.
    @Binding var showDiscoverySheet: Bool
    /// Optional pre-selected image for the sheet's "Use this image"
    /// button to default to. Set when the user clicks Inspect on a
    /// specific row.
    @Binding var preselectedImageID: String?
    /// Routes a row's image into the dashboard's launch form. The
    /// dashboard owns both launch models, so it provides the
    /// concrete implementation; the widget just calls back when
    /// the user clicks the "use this image" button on a row.
    /// Carries the widget's currently-selected type (`selectedTab.sessionTypeKey`,
    /// nil for Default/Popular) alongside the image, so the launch form opens the
    /// tab the user was filtering by — not whatever the multi-type image's first
    /// declared type happens to be.
    var onUseInLaunchForm: ((ParsedImage, String?) -> Void)?
    /// Searching the registry for images the catalogue does not list;
    /// nil hides the way in.
    var registrySearch: RegistrySearchModel?

    @State private var showRegistrySearch = false

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                header
                tabBar
                searchField
                content
                    // Cross-fade the row set on a TAB change only. The search
                    // field (a separate per-keystroke filter) is deliberately
                    // NOT keyed here, so typing re-filters instantly.
                    .appAnimation(AppMotion.stateSwap, value: model.selectedTab)
                footer
            }
        }
        .pointableArea("portal.images", label: String(localized: "Canfar Images"))
        .task { if model.totalCatalogueCount == 0 { await model.reload() } }
        .task { await model.followCache() }
        .onChange(of: model.addedImageIDs) { Task { await model.addedImagesChanged() } }
        .uiPresented("Find in Registry", .sheet, isPresented: $showRegistrySearch)
        .sheet(isPresented: $showRegistrySearch) {
            if let registrySearch { RegistrySearchSheet(model: registrySearch) }
        }
    }

    // MARK: - Header

    @ViewBuilder
    private var header: some View {
        HStack {
            // The title row is a button so the user can open the modal
            // by clicking anywhere on it, not just on the distant "More
            // inspection…" footer button. The discovered-count gets a
            // magnifying-glass icon as a clickability cue.
            Button {
                preselectedImageID = nil
                showDiscoverySheet = true
            } label: {
                HStack {
                    Label("Canfar Images", systemImage: "shippingbox")
                        .font(.headline)
                    Spacer()
                    if !model.phase.isWorking {
                        HStack(spacing: 4) {
                            Image(systemName: "magnifyingglass")
                                .font(.caption2)
                            Text("\(model.discoveredCount) of \(model.totalCatalogueCount) discovered")
                                .font(.caption2)
                        }
                        .foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open Image Content Discovery")

            // Reload, as the Portal's other widgets have it (the person,
            // 2026-10-13): beside the title row, not inside its button.
            if model.phase.isWorking {
                ProgressView().controlSize(.small)
            }
            Button {
                Task { await model.reload() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .disabled(model.phase.isWorking)
            .help("Reload the image catalogue")
            .accessibilityLabel("Reload images")
        }
    }

    // MARK: - Tabs

    /// The session types as chips, each with how many images it has, and
    /// — when the type has images from several projects — a row of the
    /// projects, as Verbinal for Windows has them.
    @ViewBuilder
    private var tabBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            ChipRow(options: CanfarImagesTab.allCases.map { ($0, "\($0.title) \(model.count(for: $0))") },
                    selection: $model.selectedTab)
                .accessibilityLabel(Text("Session type"))
            let projects = model.projects
            if projects.count > 1 {
                ChipRow(options: [(nil, String(localized: "All projects"))] + projects.map { (Optional($0.name), "\($0.name) \($0.count)") },
                        selection: Binding(get: { model.effectiveProject }, set: { model.selectedProject = $0 }))
                    .accessibilityLabel(Text("Project"))
            }
        }
    }

    // MARK: - Search

    @ViewBuilder
    private var searchField: some View {
        TextField("Filter…", text: $model.searchText)
            .textFieldStyle(.roundedBorder)
            .font(.caption)
    }

    // MARK: - Rows

    @ViewBuilder
    private var content: some View {
        let rows = model.filteredRows
        if rows.isEmpty {
            emptyState
        } else {
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(rows) { row in
                        CanfarImageRowCard(
                            row: row,
                            onInspect: {
                                preselectedImageID = row.image.id
                                showDiscoverySheet = true
                            },
                            onUseInLaunchForm: onUseInLaunchForm.map { handler in
                                { handler(row.image, model.selectedTab.sessionTypeKey) }
                            }
                        )
                    }
                }
                .padding(.vertical, 2)
            }
            .frame(maxHeight: 220)
        }
    }

    @ViewBuilder
    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "shippingbox")
                .font(.title3)
                .foregroundStyle(.tertiary)
            Text(emptyMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }

    private var emptyMessage: String {
        if !model.searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            return String(localized: "No images match the current filter.")
        }
        switch model.selectedTab {
        case .default:
            return String(localized: "No default images marked yet. Use the star button on the launch form to set one.")
        case .popular:
            return String(localized: "No recent launches yet.")
        case .mine:
            return String(localized: "No images added yet. Find in Registry… adds one the catalogue does not list.")
        default:
            return String(localized: "No images of this type are available for your account.")
        }
    }

    // MARK: - Footer

    @ViewBuilder
    private var footer: some View {
        // Why the catalogue did not load, on a line of its own: beside the
        // buttons it was squeezed to a column a word wide.
        if let problem = model.phase.problem {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                ProblemView(problem: Problem(problem.kind, String(localized: "Couldn't load the image catalogue: \(problem.message)"),
                                             retry: problem.retry),
                            retry: { Task { await model.reload() } }, compact: true)
            }
        }
        HStack {
            Spacer()
            if registrySearch != nil {
                Button {
                    showRegistrySearch = true
                } label: {
                    Label("Find in Registry…", systemImage: "shippingbox.and.arrow.backward")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Search the registry for an image the catalogue does not list")
                .pointable("portal.findInRegistry", opens: "Find in Registry")
            }
            Button {
                preselectedImageID = nil
                showDiscoverySheet = true
            } label: {
                Label("More Inspection…", systemImage: "magnifyingglass.circle")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
        }
    }
}

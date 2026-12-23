// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

struct DownloadedFilesView: View {
    var model: ResearchModel
    var searchModel: SearchFormModel?
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var showExportDialog = false
    /// Why sending a file to storage, or getting it back, failed.
    @State private var transferFailure: String?
    /// The record whose Delete waits for the person's yes.
    @State private var deleting: DownloadedObservation?

    /// Persisted set of collapsed collection names (newline-separated).
    /// Default = empty, meaning everything is expanded on first launch.
    @AppStorage("research.collapsedCollections") private var collapsedCSV: String = ""

    private var collapsedSet: Set<String> {
        Set(collapsedCSV.split(separator: "\n").map(String.init))
    }

    private var isFiltering: Bool {
        !model.filterText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Binding that honors filter mode (force-expanded) and otherwise persists to AppStorage.
    private func expandedBinding(for collection: String, collapsed: Set<String>) -> Binding<Bool> {
        Binding(
            get: {
                if isFiltering { return true }
                return !collapsed.contains(collection)
            },
            set: { expanded in
                if isFiltering { return } // don't persist state while filter forces open
                var set = collapsedSet
                if expanded {
                    set.remove(collection)
                } else {
                    set.insert(collection)
                }
                collapsedCSV = set.sorted().joined(separator: "\n")
            }
        )
    }

    var body: some View {
        // Filtered and split once a redraw, not once a section.
        let filtered = model.filteredObservations
        let collapsed = collapsedSet
        return VStack(spacing: 0) {
            // Header
            HStack {
                Text("Downloads")
                    .font(.headline)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer()
                Text("\(filtered.count) files")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ResearchDataMenu(store: model.observationStore)
                #if os(macOS)
                Button {
                    showExportDialog = true
                } label: {
                    if model.exportService.export.isWorking {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .disabled(model.observationStore.observations.isEmpty || model.exportService.export.isWorking)
                .help("Export observations and notes to a Claude-friendly bundle")
                .accessibilityLabel("Export observations and notes")
                .opens("Export Research")
                #endif
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider()

            #if os(macOS)
            // The filter, in the pane it filters: `.searchable` put it in a
            // native toolbar above Verbinal's own, which this macOS lays over
            // the screen (2026-10-15).
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Filter downloads", text: Bindable(model).filterText)
                    .textFieldStyle(.plain)
                if !model.filterText.isEmpty {
                    Button {
                        model.filterText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Clear the filter")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7).fill(.quaternary))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()
            #endif

            // The records' details coming from the archive, while they do (plan 19 R1).
            if let progress = appState.researchRecordRepair.progress {
                HStack(spacing: 8) {
                    ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                        .frame(width: 80)
                    Text(String(localized: "Getting archive details — \(progress.done) of \(progress.total)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .accessibilityElement(children: .combine)
                Divider()
            }

            // File list grouped by collection — cross-fade only the
            // empty↔content BOUNDARY. Narrowing the list with the filter
            // keeps the state at `.content`, so rows re-filter instantly.
            DataStateContainer(state: filtered.isEmpty ? .empty : .content) {
                EmptyView()
            } empty: {
                if model.observationStore.observations.isEmpty {
                    ContentUnavailableView(
                        "No downloads yet",
                        systemImage: "tray.fill",
                        description: Text("Search CADC to find observations")
                    )
                } else {
                    ContentUnavailableView(
                        "No matches",
                        systemImage: "line.3.horizontal.decrease.circle"
                    )
                }
            } error: {
                EmptyView()
            } content: {
                List(selection: Binding(
                    get: { model.selectedObservation?.id },
                    set: { newID in
                        model.selectedObservation = model.observationStore.observations.first { $0.id == newID }
                    }
                )) {
                    let grouped = Dictionary(grouping: filtered, by: \.collection)
                    ForEach(grouped.keys.sorted(), id: \.self) { collection in
                        DisclosureGroup(isExpanded: expandedBinding(for: collection, collapsed: collapsed)) {
                            ForEach(grouped[collection] ?? []) { obs in
                                observationRow(obs)
                                    .tag(obs.id)
                                    .contextMenu {
                                        #if os(macOS)
                                        if let file = obs.openableFiles.first {
                                            Button("Open File") { model.open(file, of: obs) }
                                            Button("Reveal in Finder") { model.revealInFinder(obs) }
                                        } else {
                                            Button("Download") { Task { await model.download(obs) } }
                                        }
                                        #endif
                                        if let file = obs.mainKeptFile ?? obs.keptFiles.first, model.transfer.storage != nil {
                                            if file.places.onMac && !file.places.inStorage {
                                                Button("Send a Copy to Storage") { transfer { try await model.transfer.send(file.name, of: obs.id) } }
                                            } else if file.places.inStorage && !file.places.onMac {
                                                Button("Get a Copy from Storage") { transfer { try await model.transfer.fetch(file.name, of: obs.id) } }
                                            }
                                        }
                                        Button("Copy Details") { PlatformClipboard.copy(obs.facts.detailsText) }
                                        Divider()
                                        Button("Delete", role: .destructive) { deleting = obs }
                                    }
                            }
                        } label: {
                            sectionHeader(
                                collection: collection,
                                count: grouped[collection]?.count ?? 0,
                                isCollapsed: !isFiltering && collapsed.contains(collection)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                let binding = expandedBinding(for: collection, collapsed: collapsed)
                                withAppAnimation(AppMotion.quick, reduceMotion: reduceMotion) {
                                    binding.wrappedValue.toggle()
                                }
                            }
                        }
                    }
                }
                .listStyle(.sidebar)
            }
        }
        .pointableArea("research.downloads", label: String(localized: "Downloads"))
        #if os(iOS)
        .searchable(text: Bindable(model).filterText, prompt: "Filter downloads")
        #endif
        .uiPresented("Delete the Observation?", .confirmation, item: $deleting)
        .confirmationDialog(
            "Delete \"\(deleting.map { $0.targetName.isEmpty ? $0.observationID : $0.targetName } ?? "")\"?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { obs in
            Button("Delete", role: .destructive) {
                // User-initiated removal — animate the row out.
                model.deleteObservation(obs) { remove in
                    withAppAnimation(AppMotion.stateSwap, reduceMotion: reduceMotion) { remove() }
                }
            }
        } message: { obs in
            if obs.places.onMac {
                Text("This will remove its files from disk. This cannot be undone.")
            } else {
                Text("This removes the observation and its place in Research. Its notes are kept.")
            }
        }
        .uiPresented("Could Not Move the File", .alert, isPresented: Binding(get: { transferFailure != nil }, set: { if !$0 { transferFailure = nil } }))
        .alert("Could not move the file", isPresented: Binding(get: { transferFailure != nil }, set: { if !$0 { transferFailure = nil } })) {
            Button("OK", role: .cancel) { transferFailure = nil }
        } message: {
            Text(transferFailure ?? "")
        }
        #if os(macOS)
        .uiPresented("Export Research", .sheet, isPresented: $showExportDialog)
        .sheet(isPresented: $showExportDialog) {
            ExportDialogView(
                availableModules: buildAvailableModules(),
                exportService: model.exportService,
                onVOSpaceUpload: { bundleURL in
                    let vospace = VOSpaceBrowserService(
                        network: appState.network, endpoints: appState.liveEndpoints)
                    return try await model.exportService.uploadBundleToVOSpace(
                        bundleURL: bundleURL,
                        vospace: vospace,
                        username: appState.username
                    )
                },
                canUploadToVOSpace: appState.isAuthenticated && !appState.username.isEmpty,
                onComplete: { url in
                    NotificationService.sendExportCompleted(
                        bundleName: url.lastPathComponent,
                        moduleSummary: researchItemCountLabel
                    )
                }
            )
        }
        #endif
    }

    #if os(macOS)
    /// Builds the module list dynamically — Research is always available, Search is
    /// optional depending on whether the caller injected a SearchFormModel.
    private func buildAvailableModules() -> [ExportDialogView.ModuleSelection] {
        var modules: [ExportDialogView.ModuleSelection] = []

        modules.append(
            ExportDialogView.ModuleSelection(
                moduleID: "research",
                displayName: "Research",
                itemCountLabel: researchItemCountLabel,
                module: ResearchExporter(
                    observationStore: model.observationStore,
                    noteStore: model.noteStore
                ),
                isEnabled: true
            )
        )

        if let searchModel {
            modules.append(
                ExportDialogView.ModuleSelection(
                    moduleID: "search",
                    displayName: "Search",
                    itemCountLabel: searchItemCountLabel(searchModel),
                    module: SearchExporter(
                        savedQueryStore: searchModel.savedQueryStore,
                        recentSearchStore: searchModel.recentSearchStore
                    ),
                    isEnabled: false
                )
            )
        }

        return modules
    }

    private func searchItemCountLabel(_ model: SearchFormModel) -> String {
        let saved = model.savedQueryStore.queries.count
        let recent = model.recentSearchStore.searches.count
        if saved == 0 && recent == 0 { return "empty" }
        return "\(saved) saved, \(recent) recent"
    }
    #endif

    #if os(macOS)
    private var researchItemCountLabel: String {
        ResearchExporter.itemCountLabel(
            observations: model.observationStore.observations.count,
            notes: model.noteStore.notes.count
        )
    }
    #endif

    /// Collection group label with uppercase title + capsule count badge.
    /// `DisclosureGroup` draws its own always-visible chevron, so this view
    /// only provides the title and badge.
    @ViewBuilder
    private func sectionHeader(collection: String, count: Int, isCollapsed: Bool) -> some View {
        HStack(spacing: 6) {
            Text(collection)
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
                .tracking(0.3)

            Spacer(minLength: 4)

            Text("\(count)")
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(isCollapsed ? Color.white : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background {
                    if isCollapsed {
                        Capsule().fill(Color.accentColor)
                    } else {
                        Capsule().fill(.quaternary)
                    }
                }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(collection), \(count) items, \(isCollapsed ? String(localized: "collapsed") : String(localized: "expanded"))")
    }

    private func observationRow(_ obs: DownloadedObservation) -> some View {
        // Built once a row: the count, size, places and busy state all read it.
        let files = obs.allFiles
        let sizes = files.compactMap(\.size)
        return HStack(spacing: 8) {
            // Thumbnail
            if let thumbStr = obs.thumbnailURL, let thumbURL = URL(string: thumbStr) {
                AsyncImage(url: thumbURL) { phase in
                    if case .success(let img) = phase {
                        img.resizable().scaledToFill()
                    } else {
                        Image(systemName: "photo")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .accessibilityLabel(obs.targetName)
            } else {
                Image(systemName: "doc")
                    .frame(width: 32, height: 32)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(obs.targetName.isEmpty ? obs.observationID : obs.targetName)
                        .font(.caption)
                        .lineLimit(1)
                    #if os(macOS)
                    if let attribution = obs.agentAttribution {
                        AgentAttributionBadge(attribution: attribution)
                    }
                    #endif
                }
                HStack(spacing: 4) {
                    Text(obs.instrument)
                    if !obs.filter.isEmpty {
                        Text("/ \(obs.filter)")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            // The name before its size: at 720 the size and badges took the
            // row and left the name one letter (QA 84, 84-H-2).
            .layoutPriority(1)

            Spacer(minLength: 4)

            if let cutout = obs.cutout {
                Image(systemName: "scissors")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help(Text("Cutout: \(cutout.summary)"))
                    .accessibilityLabel(Text("Cutout"))
            }
            // All its files, not the main one alone (plan 57): a record whose
            // only file is its `_x1d` is kept, on the Mac and in storage.
            if !files.isEmpty {
                if !sizes.isEmpty {
                    let size = sizes.reduce(0, +)
                    // How many files, where there is room; the size always.
                    ViewThatFits(in: .horizontal) {
                        if files.count > 1 {
                            Text(String(localized: "\(files.count) files · \(SharedFormatters.bytes(size))")).fixedSize()
                        }
                        Text(SharedFormatters.bytes(size)).fixedSize()
                    }
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                }
                if files.contains(where: { model.transfer.isBusy($0.name, of: obs.id) }) {
                    ProgressView().controlSize(.mini)
                } else {
                    FilePlacesBadge(places: FilePlaces(onMac: files.contains { $0.places.onMac },
                                                       inStorage: files.contains { $0.places.inStorage }))
                }
            } else {
                Image(systemName: "arrow.down.circle.dotted")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .help("Not downloaded")
                    .accessibilityLabel(Text("Not downloaded"))
            }
        }
    }

    /// Sends a record's file to storage or gets it back, from its menu.
    private func transfer(_ work: @escaping () async throws -> DownloadedObservation) {
        Task {
            do {
                _ = try await work()
            } catch {
                transferFailure = error.localizedDescription
            }
        }
    }
}

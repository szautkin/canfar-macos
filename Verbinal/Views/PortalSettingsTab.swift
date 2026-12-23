// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import SwiftUI
import VerbinalKit

// MARK: - Portal tab

struct PortalSettingsTab: View {
    @Environment(AppState.self) private var appState
    @State private var isRefreshing = false
    /// Why the last Refresh Now failed; nil when it did not.
    @State private var refreshError: String?
    /// Cached grouping — recomputed only when the cache's `fetchedAt` changes,
    /// not on every body recomputation. Previously `groupByTypeAndProject` was
    /// called on every render through `availableTypes`/`availableProjects`/`availableImages`.
    @State private var grouped: [String: [String: [ParsedImage]]] = [:]

    private var cache: PortalImageCache? { appState.portalImageCacheService.cache }
    private var settings: PortalSettings? {
        appState.portalSettingsService.settings(for: appState.username)
    }

    // The pickers show what is saved and write only what the person picks: copies of it here were
    // written back as they were filled, and stayed the last account's after another signed in.
    private var selectedType: String { settings?.defaultSessionType ?? "" }
    private var selectedProject: String { settings?.defaultProject ?? "" }
    private var selectedImageID: String { settings?.defaultContainerImageID ?? "" }
    /// Nil: no preset.
    private var resourceMode: ResourceType? { settings?.defaultResourceType }
    private var resourceCores: Int {
        Self.offered(settings?.defaultCores ?? 2, by: coreOptions, or: cache?.context?.cores.default ?? 2)
    }
    private var resourceRam: Int {
        Self.offered(settings?.defaultRam ?? 8, by: ramOptions, or: cache?.context?.memoryGB.default ?? 8)
    }
    private var resourceGpus: Int { Self.defaultGPUs(saved: settings?.defaultGpus ?? 0, offer: gpuOffer) }

    /// `saved` while the platform still offers it, or before its options are known; else `fallback`.
    static func offered(_ saved: Int, by options: [Int], or fallback: Int) -> Int {
        options.isEmpty || options.contains(saved) ? saved : fallback
    }

    /// Drops the project and the image that the type and project chosen do not have.
    static func dropUnoffered(_ settings: inout PortalSettings, in grouped: [String: [String: [ParsedImage]]]) {
        let projects = settings.defaultSessionType.flatMap { grouped[$0] } ?? [:]
        if let project = settings.defaultProject, projects[project] == nil { settings.defaultProject = nil }
        let images = settings.defaultProject.flatMap { projects[$0] } ?? []
        if let id = settings.defaultContainerImageID, !images.contains(where: { $0.id == id }) {
            settings.defaultContainerImageID = nil
        }
    }

    /// A picker's choice: saved at once, with what no longer goes with it.
    private func choice(_ field: WritableKeyPath<PortalSettings, String?>, shows value: String) -> Binding<String> {
        Binding(get: { value }, set: { picked in
            appState.portalSettingsService.update(for: appState.username) {
                $0[keyPath: field] = picked.isEmpty ? nil : picked
                Self.dropUnoffered(&$0, in: grouped)
            }
        })
    }

    private var availableTypes: [String] {
        grouped.keys
            .filter { !SessionService.excludedTypes.contains($0) }
            .sorted()
    }

    private var availableProjects: [String] { Self.projects(of: selectedType, in: grouped) }

    /// The projects holding images of `type`, in order.
    static func projects(of type: String, in grouped: [String: [String: [ParsedImage]]]) -> [String] {
        grouped[type].map { Array($0.keys).sorted() } ?? []
    }

    private var availableImages: [ParsedImage] {
        grouped[selectedType]?[selectedProject] ?? []
    }

    private func rebuildGrouped() {
        guard let cache else { grouped = [:]; return }
        grouped = ImageParser.groupByTypeAndProject(cache.images)
    }

    var body: some View {
        Form {
            Section {
                if appState.username.isEmpty {
                    Label("Log in to manage Portal defaults.", systemImage: "person.crop.circle.badge.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else if cache == nil {
                    Label("No cached images yet — open the Portal tab once to populate these options.",
                          systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    typePicker
                    projectPicker
                    imagePicker
                    clearRow
                }
            } header: {
                Text("Defaults")
            } footer: {
                Text("These selections are automatically applied whenever you open the Portal tab. They are stored per-user under Application Support.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if cache != nil, !appState.username.isEmpty {
                Section {
                    resourceModePicker
                    if resourceMode == .fixed {
                        resourceValuePickers
                    }
                } header: {
                    Text("Resource Defaults")
                } footer: {
                    Text("Optional. When set, the launch form starts with these resource settings. CPU / RAM / GPU options are populated from the CANFAR context.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                cacheInfoRow
                cacheActionsRow
            } header: {
                Text("Image Cache")
            } footer: {
                Text("Cached container image metadata makes the Portal tab feel instant. The cache refreshes automatically every 24 hours.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { rebuildGrouped() }
        .onChange(of: appState.portalImageCacheService.cache?.fetchedAt) { _, _ in rebuildGrouped() }
        .onChange(of: appState.username) { _, _ in refreshError = nil }
    }

    // Resource option lists derived from the cached context.
    private var coreOptions: [Int] { cache?.context?.cores.options ?? [] }
    private var ramOptions: [Int] { cache?.context?.memoryGB.options ?? [] }
    /// What the platform offers in GPUs; nil before its context is cached.
    private var gpuOffer: GPUOffer? { cache?.context?.gpuOffer }

    /// The GPU default as the checkbox shows it (plan 41): one or none, and
    /// none where the platform offers none. Before the context is known, as
    /// saved. A picker over options without a 0 had made it 1.
    static func defaultGPUs(saved: Int, offer: GPUOffer?) -> Int {
        guard let offer else { return saved }
        return offer.offersAny ? min(saved, 1) : 0
    }

    // MARK: - Rows

    private var typePicker: some View {
        Picker("Session Type", selection: choice(\.defaultSessionType, shows: selectedType)) {
            Text("No default").tag("")
            ForEach(availableTypes, id: \.self) { type in
                Text(type.capitalized).tag(type)
            }
        }
    }

    private var projectPicker: some View {
        Picker("Project", selection: choice(\.defaultProject, shows: selectedProject)) {
            Text("No default").tag("")
            ForEach(availableProjects, id: \.self) { project in
                Text(project).tag(project)
            }
        }
        .disabled(selectedType.isEmpty || availableProjects.isEmpty)
    }

    private var imagePicker: some View {
        Picker("Container Image", selection: choice(\.defaultContainerImageID, shows: selectedImageID)) {
            Text("No default").tag("")
            ForEach(availableImages, id: \.id) { img in
                Text(img.label).tag(img.id)
            }
        }
        .disabled(selectedProject.isEmpty || availableImages.isEmpty)
    }

    private var clearRow: some View {
        HStack {
            Spacer()
            Button("Clear All Defaults", role: .destructive) {
                clearDefaults()
            }
            .help("Drop the saved Portal defaults for this account")
            .disabled(settings?.isEmpty ?? true)
        }
    }

    private var resourceModePicker: some View {
        Picker("Preset", selection: Binding(get: { resourceMode }, set: { saveResourceDefaults(mode: .some($0)) })) {
            Text("None").tag(ResourceType?.none)
            ForEach(ResourceType.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
        }
    }

    private var resourceValuePickers: some View {
        Group {
            Picker("Cores", selection: Binding(get: { resourceCores }, set: { saveResourceDefaults(cores: $0) })) {
                ForEach(coreOptions, id: \.self) { Text("\($0)").tag($0) }
            }
            .disabled(coreOptions.isEmpty)

            Picker("RAM (GB)", selection: Binding(get: { resourceRam }, set: { saveResourceDefaults(ram: $0) })) {
                ForEach(ramOptions, id: \.self) { Text("\($0)").tag($0) }
            }
            .disabled(ramOptions.isEmpty)

            if let gpuOffer {
                Toggle("Use a GPU by default", isOn: Binding(get: { resourceGpus > 0 },
                                                             set: { saveResourceDefaults(gpus: $0 ? 1 : 0) }))
                    .disabled(!gpuOffer.offersAny)
                    .help(gpuOffer.offersAny ? Text("New sessions start with one GPU") : Text("This platform offers no GPUs"))
            }
        }
    }

    private var cacheInfoRow: some View {
        HStack {
            Image(systemName: "externaldrive.badge.checkmark")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                if let fetchedAt = cache?.fetchedAt {
                    Text("Cached \(PortalCacheRelativeFormatter.string(for: fetchedAt))")
                        .font(.callout)
                    Text("\(cache?.images.count ?? 0) images cached for \(cache?.username ?? "")")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text("No cache on disk")
                        .font(.callout)
                }
            }
            Spacer()
        }
    }

    private var cacheActionsRow: some View {
        HStack {
            if let refreshError {
                Text("Could not refresh: \(refreshError)")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Spacer()
            Button {
                Task {
                    isRefreshing = true
                    refreshError = nil
                    do {
                        try await appState.portalImageCacheService.fetchFresh(
                            username: appState.username,
                            imageService: appState.imageService
                        )
                    } catch is CancellationError {
                        // Sign-out or Clear Cache stopped it.
                    } catch {
                        refreshError = error.localizedDescription
                    }
                    isRefreshing = false
                }
            } label: {
                if isRefreshing {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini).scaleEffect(0.7)
                        Text("Refreshing…")
                    }
                } else {
                    Label("Refresh Now", systemImage: "arrow.clockwise")
                }
            }
            .disabled(appState.username.isEmpty || isRefreshing)
            .help("Re-fetch the Skaha image catalogue now")

            Button("Clear Cache", role: .destructive) {
                appState.portalImageCacheService.clear()
            }
            .disabled(cache == nil)
            .help("Delete the cached image list; next open will re-fetch")
        }
    }

    // MARK: - Helpers

    /// Saves the resource preset with the one value the person changed.
    private func saveResourceDefaults(mode: ResourceType?? = nil, cores: Int? = nil, ram: Int? = nil, gpus: Int? = nil) {
        let mode = mode ?? resourceMode
        let fixed = mode == .fixed
        appState.portalSettingsService.setDefaultResources(
            resourceType: mode,
            cores: fixed ? cores ?? resourceCores : nil,
            ram: fixed ? ram ?? resourceRam : nil,
            gpus: fixed ? gpus ?? resourceGpus : nil,
            for: appState.username
        )
    }

    private func clearDefaults() {
        let username = appState.username
        appState.portalSettingsService.update(for: username) { $0 = PortalSettings(username: username) }
    }

}

/// Confines the not-thread-safe `RelativeDateTimeFormatter` to the MainActor.
///
/// `RelativeDateTimeFormatter` is documented as not thread-safe. The shared
/// instance and its accessor are MainActor-isolated so the safe-usage contract
/// is enforced by the compiler; the sole caller (`PortalSettingsTab`'s
/// `cacheInfoRow`) already runs on the MainActor as a SwiftUI body, so this is
/// behavior-preserving.
enum PortalCacheRelativeFormatter {
    @MainActor
    private static let formatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f
    }()

    /// Returns the relative-time portion of the `Cached <relative time>` label
    /// for a given fetch date.
    @MainActor
    static func string(for fetchedAt: Date, relativeTo now: Date = Date()) -> String {
        formatter.localizedString(for: fetchedAt, relativeTo: now)
    }
}
#endif

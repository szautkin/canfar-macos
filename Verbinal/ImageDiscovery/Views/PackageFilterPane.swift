// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// LEFT pane of the discovery sheet — sectioned, scrollable list of
/// every distinct package known across all *successful* manifests,
/// with checkboxes the user toggles to refine the right pane.
///
/// Sections appear in the order most users care about:
/// OS family / OS version / Python / R / system-pkg manager
/// families (dpkg / rpm / apk).
///
/// Width is fixed at 280pt by the parent sheet — a `List` here gives
/// us the system's native sectioned look + accessibility for free.
struct PackageFilterPane: View {
    @Bindable var model: ImageDiscoveryModel

    /// Local alias so the existing `filtered(_:)` helper and OS-
    /// version filter keep the same call shape after the global
    /// search field was split into per-pane fields.
    private var searchText: String { model.packageSearchText }

    var body: some View {
        VStack(spacing: 0) {
            // Pane-scoped search — narrows ONLY the checkbox lists
            // here, not the image rows in the right pane.
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Filter packages, OS, …", text: $model.packageSearchText)
                    .textFieldStyle(.roundedBorder)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            // Session-type filter — narrows the right pane to one image
            // type (notebook / desktop / headless / …) on top of the
            // package filters. "All" clears it.
            if !model.availableTypes.isEmpty {
                HStack {
                    Text("Session type")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { model.typeFilter ?? "" },
                        set: { model.typeFilter = $0.isEmpty ? nil : $0 }
                    )) {
                        Text("All").tag("")
                        ForEach(model.availableTypes, id: \.self) { type in
                            Text(type.capitalized).tag(type)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
            }

            List {
                osFamilySection
                osVersionSection
                packageSection(title: "Python", category: .python, selection: \.python)
                packageSection(title: "R", category: .r, selection: \.r)
                packageSection(title: "System (apt / dpkg)", category: .dpkg, selection: \.dpkg)
                packageSection(title: "System (rpm)", category: .rpm, selection: \.rpm)
                packageSection(title: "System (apk)", category: .apk, selection: \.apk)

                // No duplicate clear-filters control here — the active-filters
                // chips bar owns "Clear All" (and its ⌘⌫ shortcut); two
                // identical actions in one sheet diluted both.
            }
            .listStyle(.sidebar)
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var osFamilySection: some View {
        let families = filtered(model.sortedPackages(.osFamily))
        if !families.isEmpty {
            let available = model.availableValues(for: .osFamily)
            Section("OS family") {
                ForEach(families, id: \.self) { family in
                    checkbox(label: family,
                             isOn: bindingForSet(\.osFamilies, value: family),
                             enabled: isEnabled(family,
                                                available: available,
                                                selected: model.query.osFamilies))
                }
            }
        }
    }

    /// One row per version, naming the families that have it: the query
    /// holds versions alone, so one shared by two families is one choice.
    /// Family and version stay apart, as families like `debian gnu/linux`
    /// have spaces.
    struct OSVersionEntry: Hashable {
        let families: [String]
        let version: String
        var label: String { "\(families.joined(separator: ", ")) \(version)" }
    }

    /// The versions of the selected families (all of them when none is),
    /// ordered by family, then version.
    nonisolated static func osVersionEntries(_ byFamily: [String: Set<String>], selected: Set<String>) -> [OSVersionEntry] {
        var families: [String: [String]] = [:]
        for family in (selected.isEmpty ? Set(byFamily.keys) : selected).sorted() {
            for version in byFamily[family] ?? [] {
                families[version, default: []].append(family)
            }
        }
        return families.map { OSVersionEntry(families: $0.value, version: $0.key) }
            .sorted { ($0.families.joined(separator: ", "), $0.version) < ($1.families.joined(separator: ", "), $1.version) }
    }

    @ViewBuilder
    private var osVersionSection: some View {
        let entries = Self.osVersionEntries(model.allPackages.osVersionsByFamily, selected: model.query.osFamilies)
            .filter { searchText.isEmpty || $0.label.localizedCaseInsensitiveContains(searchText) }
        if !entries.isEmpty {
            let available = model.availableValues(for: .osVersion)
            Section("OS version") {
                ForEach(entries, id: \.self) { entry in
                    checkbox(label: entry.label,
                             isOn: bindingForSet(\.osVersions, value: entry.version),
                             enabled: isEnabled(entry.version,
                                                available: available,
                                                selected: model.query.osVersions))
                }
            }
        }
    }

    @ViewBuilder
    private func packageSection(
        title: String,
        category: PackageQuery.Category,
        selection: WritableKeyPath<PackageQuery, Set<String>>
    ) -> some View {
        let names = filtered(model.sortedPackages(category))
        if !names.isEmpty {
            let available = model.availableValues(for: category)
            let selected = model.query[keyPath: selection]
            Section("\(title) (\(names.count))") {
                ForEach(names, id: \.self) { name in
                    checkbox(label: name,
                             isOn: bindingForSet(selection, value: name),
                             enabled: isEnabled(name, available: available, selected: selected))
                }
            }
        }
    }

    @ViewBuilder
    private func checkbox(label: String, isOn: Binding<Bool>, enabled: Bool = true) -> some View {
        Toggle(isOn: isOn) {
            Text(label)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(enabled ? .primary : .tertiary)
        }
        .platformCheckboxToggle()
        .disabled(!enabled)
        .help(enabled ? "" : "No image with the current filters has this value")
    }

    /// Checkbox stays enabled when:
    ///   - the value would yield ≥1 result given other filters, OR
    ///   - the user already has it ticked (so they can untick it
    ///     without scrolling to find a different way out).
    private func isEnabled(_ value: String, available: Set<String>, selected: Set<String>) -> Bool {
        available.contains(value) || selected.contains(value)
    }

    // MARK: - Search-text filtering

    private func filtered(_ sorted: [String]) -> [String] {
        guard !searchText.isEmpty else { return sorted }
        return sorted.filter { $0.range(of: searchText, options: .caseInsensitive) != nil }
    }

    // MARK: - Bindings into PackageQuery

    private func bindingForSet(
        _ keyPath: WritableKeyPath<PackageQuery, Set<String>>,
        value: String
    ) -> Binding<Bool> {
        Binding(
            get: { model.query[keyPath: keyPath].contains(value) },
            set: { isOn in
                if isOn { model.query[keyPath: keyPath].insert(value) }
                else    { model.query[keyPath: keyPath].remove(value) }
            }
        )
    }
}

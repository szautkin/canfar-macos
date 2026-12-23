// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What the sheet's panes show, read from the model's state (plan 40: the
/// model had grown past its budget).
extension ImageDiscoveryModel {
    // MARK: - Filtering

    /// The images the right pane lists: those of the chosen type, whose
    /// name the search text matches, that satisfy the query. Cheapest test
    /// first; one pass.
    var filteredImages: [ParsedImage] {
        let needle = imageSearchText.lowercased()
        return allKnownImages.filter { img in
            // Unknown-type (cache-only) images are never hidden — they
            // bucket under "All" so a Skaha-catalogue outage doesn't make
            // them vanish when a specific type is selected.
            if let typeFilter, !img.types.isEmpty, !img.types.contains(typeFilter) { return false }
            if !needle.isEmpty, !img.id.lowercased().contains(needle), !img.label.lowercased().contains(needle) {
                return false
            }
            // For empty query, include everything we know about (running /
            // failed / never-discovered too, so progress shows). Only
            // successful manifests can satisfy a non-empty query.
            if query.isEmpty { return true }
            guard case .discovered(let manifest) = rowStates[img.id] else { return false }
            return query.matches(manifest)
        }
    }

    var filteredImageIDs: [String] { filteredImages.map(\.id) }

    /// Session types present across the catalogue, in canonical UI order
    /// (then any extras alphabetically). Drives the type filter control.
    var availableTypes: [String] {
        let present = Set(allKnownImages.flatMap { $0.types })
        let canonical = RegistryImage.sessionTypeLabels
        let ordered = canonical.filter { present.contains($0) }
        let extras = present.subtracting(canonical).sorted()
        return ordered + extras
    }

    /// Every successfully-discovered manifest in row state. Used by
    /// `availableValues(for:)` and the chips/filter logic that
    /// needs to look at actual package contents, not just the
    /// catalogue's all-known values.
    var allDiscoveredManifests: [ImageManifest] {
        rowStates.values.compactMap {
            if case .discovered(let m) = $0 { return m } else { return nil }
        }
    }

    /// Set of values for `category` that, if added to the query,
    /// would still yield at least one matching manifest given the
    /// CURRENT settings of every OTHER category. The left pane
    /// uses this to disable checkboxes whose values are guaranteed
    /// to make the result empty — e.g. once `OS = centos` is
    /// ticked, `Python = numpy` should grey out unless at least
    /// one centos manifest has numpy.
    func availableValues(for category: PackageQuery.Category) -> Set<String> {
        // Read before the cache is, so that a view reading a cached answer
        // is still redrawn when either changes.
        let scoped = query.dropping(category)
        let rows = rowStates
        if let cached = availableCache[category] { return cached }
        var available: Set<String> = []
        for case .discovered(let m) in rows.values where scoped.matches(m) {
            switch category {
            case .osFamily:
                if m.osFamily != "unknown" { available.insert(m.osFamily) }
            case .osVersion:
                if m.osVersion != "unknown" { available.insert(m.osVersion) }
            case .python:       for p in m.pythonPackages { available.insert(p.name) }
            case .r:            for p in m.rPackages { available.insert(p.name) }
            case .dpkg:         for p in m.dpkgPackages { available.insert(p.name) }
            case .rpm:          for p in m.rpmPackages { available.insert(p.name) }
            case .apk:          for p in m.apkPackages { available.insert(p.name) }
            case .capabilities: available.formUnion(m.capabilities)
            }
        }
        availableCache[category] = available
        return available
    }

    /// Project-grouped view of `filteredImages` for the right pane
    /// `Section` headers.
    var filteredImagesByProject: [(project: String, images: [ParsedImage])] {
        let group = Dictionary(grouping: filteredImages, by: { $0.project })
        return group
            .map { (project: $0.key, images: $0.value.sorted { $0.label < $1.label }) }
            .sorted { $0.project < $1.project }
    }
}

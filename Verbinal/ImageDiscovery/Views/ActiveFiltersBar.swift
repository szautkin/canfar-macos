// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// Horizontal chips bar that visualises every active filter from
/// `PackageQuery`. Each chip shows a category prefix + value and an
/// `xmark` button that removes that single value — equivalent to
/// unchecking the matching checkbox in the LEFT pane.
///
/// Sits between the modal header and the two panes so the user sees
/// the current filter set without scrolling the left pane to find
/// the boxes they ticked.
///
/// Wraps to multiple lines when the chip count overflows the row,
/// so a 12-package selection doesn't cause horizontal scrolling.
struct ActiveFiltersBar: View {
    @Bindable var model: ImageDiscoveryModel

    var body: some View {
        let chips = makeChips()
        if !chips.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Active filters")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(role: .destructive) {
                        model.query = PackageQuery()
                        model.typeFilter = nil
                    } label: {
                        Label("Clear All", systemImage: "xmark.circle")
                            .font(.caption2)
                    }
                    .buttonStyle(.borderless)
                    .keyboardShortcut(.delete, modifiers: .command)
                    .help("Clear every active filter (⌘⌫)")
                }
                FlowLayout(spacing: 6) {
                    ForEach(chips) { chip in
                        chipView(chip)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.cardBackground)
        }
    }

    // MARK: - Chip rendering

    @ViewBuilder
    private func chipView(_ chip: Chip) -> some View {
        HStack(spacing: 4) {
            Text(chip.category)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            Text(chip.value)
                .font(.caption2.monospaced())
            Button {
                chip.remove()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .semibold))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Remove this filter")
            .accessibilityLabel("Remove filter \(chip.category) \(chip.value)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule().fill(Color.accentColor.opacity(0.15))
        )
        .overlay(
            Capsule().stroke(Color.accentColor.opacity(0.4), lineWidth: 0.5)
        )
    }

    // MARK: - Chip model

    /// One filter entry. `remove` closes over the corresponding
    /// `PackageQuery` mutation so the chip view doesn't need to
    /// know which set it lives in.
    private struct Chip: Identifiable {
        let id: String
        let category: String
        let value: String
        let remove: () -> Void
    }

    private func makeChips() -> [Chip] {
        var chips: [Chip] = []

        if let type = model.typeFilter {
            chips.append(Chip(id: "type:\(type)", category: "Type",
                              value: type, remove: {
                model.typeFilter = nil
            }))
        }
        let sets: [(id: String, category: String, values: WritableKeyPath<PackageQuery, Set<String>>)] = [
            ("fam", "OS", \.osFamilies), ("ver", "Version", \.osVersions), ("py", "Python", \.python),
            ("r", "R", \.r), ("dpkg", "apt", \.dpkg), ("rpm", "rpm", \.rpm), ("apk", "apk", \.apk),
        ]
        for set in sets {
            for value in model.query[keyPath: set.values].sorted() {
                chips.append(Chip(id: "\(set.id):\(value)", category: set.category, value: value) {
                    model.query[keyPath: set.values].remove(value)
                })
            }
        }
        return chips
    }
}

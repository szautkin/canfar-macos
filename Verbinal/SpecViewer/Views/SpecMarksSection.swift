// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// The source's marks, in the inspector (plan 55 tier 1.4): each named
/// where it is, its label edited in place (Return keeps it), picked out
/// by a click, removed by its bin. An assistant's say so.
struct SpecMarksSection: View {
    let marks: [Mark]
    let selected: String?
    let select: (String) -> Void
    let rename: (String, String) -> Void
    let remove: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Marks", systemImage: "bookmark").font(.callout.bold())
            if marks.isEmpty {
                Text("⌘-drag a band, then Mark Band; or right-click the plot to mark a line.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(marks) { mark in
                SpecMarkRow(mark: mark, selected: mark.id == selected, select: { select(mark.id) },
                            rename: { rename(mark.id, $0) }, remove: { remove(mark.id) })
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
        .pointableArea("spec.marks", label: String(localized: "Marks"))
    }
}

private struct SpecMarkRow: View {
    let mark: Mark
    let selected: Bool
    let select: () -> Void
    let rename: (String) -> Void
    let remove: () -> Void
    @State private var text = ""

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(SpectrumPlotLayer.ink(mark)).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                TextField("Label", text: $text)
                    .textFieldStyle(.plain)
                    .font(.callout.weight(selected ? .semibold : .regular))
                    .onSubmit { rename(text) }
                    .accessibilityLabel(Text("Mark label"))
                Text(MarkSummary.detail(mark)).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button(role: .destructive, action: remove) { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .help(Text("Delete the mark"))
                .accessibilityLabel(Text("Delete the mark"))
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onAppear { text = mark.text }
        .onChange(of: mark.text) { text = mark.text }
        .pointableItem(MarkSummary.title(mark), select: select)
    }
}

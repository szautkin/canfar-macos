// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// The source's marks, in the inspector (plan 55 tier 1.4): in order along
/// the axis, as the plot draws them (Norman: mapping); looked for by their
/// words or place ("Hα", "656"), kind and whose, with how many are found
/// (feedback); stepped through with ‹ › along the spectrum. Each row names
/// where it is in the unit shown; its label is edited in place (Return
/// keeps it), a click picks it out, its bin removes it — ⌘Z takes any of
/// it back. Words looked for also find the marks of the other sources open.
struct SpecMarksSection: View {
    @Environment(\.controlIDPrefix) private var idPrefix
    @Binding var filter: SpecMarkFilter
    let list: SpecMarkList
    let unit: SpectralUnit
    let selected: String?
    let elsewhere: [(source: SpecSource, mark: Mark)]
    let select: (String) -> Void
    let selectElsewhere: (String, SpecSource.ID) -> Void
    let step: (Bool) -> Void
    let rename: (String, String) -> Void
    let remove: (String) -> Void
    /// Shows the axis as velocities from a line mark (plan 65).
    var velocity: (Mark) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if !list.all.isEmpty || filter.isActive { searchRow }
            if list.all.isEmpty {
                Text("Choose Select Band or Mark Line over the plot, or right-click it, to mark a feature.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if list.shown.isEmpty {
                HStack {
                    Text("No marks here match.").font(.caption).foregroundStyle(.secondary)
                    Button("Clear Filter") { filter = SpecMarkFilter() }
                        .buttonStyle(.link).font(.caption)
                        .pointable("\(idPrefix).marks.clearFilter")
                }
            }
            ForEach(list.shown) { mark in
                SpecMarkRow(mark: mark, detail: SpectralMarks.detail(mark, in: unit), selected: mark.id == selected,
                            select: { select(mark.id) }, rename: { rename(mark.id, $0) }, remove: { remove(mark.id) },
                            velocity: mark.kind == .line ? { velocity(mark) } : nil)
                    .id(mark.id)
            }
            if !elsewhere.isEmpty { elsewhereList }
        }
        .padding(12)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
        .pointableArea("\(idPrefix).marks", label: String(localized: "Marks"))
    }

    private var header: some View {
        HStack(spacing: 6) {
            Label("Marks", systemImage: "bookmark").font(.callout.bold())
            Spacer()
            if !list.all.isEmpty {
                Text(filter.isActive ? String(localized: "\(list.shown.count) of \(list.all.count)") : "\(list.all.count)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    .accessibilityLabel(Text(filter.isActive ? String(localized: "\(list.shown.count) of \(list.all.count) marks")
                                                             : String(localized: "\(list.all.count) marks")))
                Button { step(false) } label: { Image(systemName: "chevron.left").hitArea() }
                    .help(Text("The mark before, along the spectrum"))
                    .accessibilityLabel(Text("Previous Mark"))
                    .disabled(list.shown.isEmpty)
                    .pointable("\(idPrefix).marks.previous")
                Button { step(true) } label: { Image(systemName: "chevron.right").hitArea() }
                    .help(Text("The next mark along the spectrum"))
                    .accessibilityLabel(Text("Next Mark"))
                    .disabled(list.shown.isEmpty)
                    .pointable("\(idPrefix).marks.next")
            }
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
    }

    private var searchRow: some View {
        HStack(spacing: 6) {
            TextField("Filter marks…", text: $filter.text)
                .textFieldStyle(.roundedBorder)
                .help(Text("Words of a label or a place: “Hα”, “Ha” and “H alpha” find Hα; “656” finds what is at 656 nm"))
                .onExitCommand { filter.text = "" }
                .pointable("\(idPrefix).marks.filter")
            if !filter.text.isEmpty {
                Button { filter.text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text("Clear the words"))
                    .pointable("\(idPrefix).marks.clearWords")
            }
            Menu {
                Picker(selection: $filter.kind) {
                    Text("Every Kind").tag(SpecMarkFilter.Kind.all)
                    Text("Lines").tag(SpecMarkFilter.Kind.lines)
                    Text("Bands").tag(SpecMarkFilter.Kind.bands)
                    Text("Labels").tag(SpecMarkFilter.Kind.labels)
                } label: { Text("Kind") }
                .pickerStyle(.inline)
                Picker(selection: $filter.author) {
                    Text("Anyone's").tag(SpecMarkFilter.Author.anyone)
                    Text("Mine").tag(SpecMarkFilter.Author.mine)
                    Text("The Assistant's").tag(SpecMarkFilter.Author.assistant)
                } label: { Text("Whose") }
                .pickerStyle(.inline)
                Divider()
                Button("Clear Filter") { filter = SpecMarkFilter() }.disabled(!filter.isActive)
            } label: {
                Image(systemName: filter.kind != .all || filter.author != .anyone
                      ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            }
            .iconMenu()
            .help(Text("Show only lines, bands or labels; only yours or the assistant's"))
            .accessibilityLabel(Text("Filter by kind or whose"))
            .pointable("\(idPrefix).marks.filterMenu")
        }
        .controlSize(.small)
    }

    private var elsewhereList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("In other sources").font(.caption.bold()).foregroundStyle(.secondary).padding(.top, 4)
            // By source and mark: each source numbers its own marks from "m1".
            let rows = elsewhere.map { (id: "\($0.source.id)/\($0.mark.id)", found: $0) }
            ForEach(rows, id: \.id) { row in
                let found = row.found
                Button { selectElsewhere(found.mark.id, found.source.id) } label: {
                    HStack(spacing: 6) {
                        Circle().fill(SpectrumPlotLayer.ink(found.mark)).frame(width: 8, height: 8).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(MarkSummary.title(found.mark)).font(.callout).lineLimit(1)
                            Text("\(found.source.title) · \(SpectralMarks.place(of: found.mark, in: unit))")
                                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(Text("Show \(found.source.title) at this mark"))
                .pointableItem("\(found.source.title) — \(MarkSummary.title(found.mark))") {
                    selectElsewhere(found.mark.id, found.source.id)
                }
            }
        }
    }
}

private struct SpecMarkRow: View {
    @Environment(\.controlIDPrefix) private var idPrefix
    let mark: Mark
    let detail: String
    let selected: Bool
    let select: () -> Void
    let rename: (String) -> Void
    let remove: () -> Void
    /// A line mark's: show the axis as velocities from it (plan 65).
    let velocity: (() -> Void)?
    @State private var text = ""
    @FocusState private var editing: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(SpectrumPlotLayer.ink(mark)).frame(width: 8, height: 8).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                // Bordered: a plain field is 15 points to hit whatever its frame,
                // and did not look like one to type in (plan 59 3.4).
                TextField("Label", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .font(.callout.weight(selected ? .semibold : .regular))
                    .focused($editing)
                    .onSubmit { rename(text) }
                    // Left without Return: the field says the label kept, not one never saved.
                    .onChange(of: editing) { if !editing { text = mark.text } }
                    .accessibilityLabel(Text("Mark label"))
                Text(detail).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if let velocity {
                Button(action: velocity) { Image(systemName: "gauge.with.dots.needle.33percent").hitArea() }
                    .buttonStyle(.borderless)
                    .help(Text("Show the axis as velocities from this line"))
                    .accessibilityLabel(Text("Velocity from this line"))
                    .pointable("\(idPrefix).marks.velocity.\(mark.id)")
            }
            Button(role: .destructive, action: remove) { Image(systemName: "trash").hitArea() }
                .buttonStyle(.borderless)
                .help(Text("Delete the mark (⌘Z takes it back)"))
                .accessibilityLabel(Text("Delete the mark"))
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 4)
        .background(selected ? Color.accentColor.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .onTapGesture(perform: select)
        .onAppear { text = mark.text }
        .onChange(of: mark.text) { text = mark.text }
        .pointableItem(MarkSummary.title(mark), select: select)
    }
}

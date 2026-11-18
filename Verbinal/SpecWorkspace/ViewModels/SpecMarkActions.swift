// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What the person and an assistant do with a spectrum's marks (plan 55
/// tier 1.4), in one place over the app's one mark store: the plot's menu
/// and tools, the toolbar, the Marks list and the MCP tools all come here.
@MainActor
struct SpecMarkActions {
    let marks: MarkStore
    let viewer: SpecViewerModel
    /// The window's, for the person's changes: ⌘Z takes one back, ⇧⌘Z
    /// does it again. An assistant's changes have none.
    var undo: UndoManager?

    var target: MarkStore.Target? { viewer.markTarget }

    /// The selected source's marks along the axis shown, and the ones looked for.
    var list: SpecMarkList {
        guard let target, let unit = viewer.shownSpectralUnit else { return .empty }
        return SpecMarkList(marks: marks.marks(on: target), filter: viewer.display.markFilter, unit: unit)
    }

    /// The mark picked out on this source.
    var selected: String? {
        guard let picked = marks.selected, let target, picked.target == target else { return nil }
        return picked.id
    }

    // MARK: - Making

    /// A line mark at `value`, in the unit shown — named `text` when it is a
    /// listed line the person accepted ("Hα").
    @discardableResult
    func markLine(at value: Double, text: String = "") -> Mark? {
        guard let target, let unit = viewer.shownSpectralUnit,
              let mark = SpectralMarks.line(at: value, unit: unit, text: text, author: .user, id: marks.newID(on: target))
        else { return nil }
        return add(mark, to: target)
    }

    /// The band selected, kept as a mark; the selection is cleared.
    @discardableResult
    func markBand() -> Mark? {
        guard let target, let unit = viewer.shownSpectralUnit, let band = viewer.display.band,
              let mark = SpectralMarks.band(band, unit: unit, text: "", author: .user, id: marks.newID(on: target))
        else { return nil }
        viewer.display.band = nil
        return add(mark, to: target)
    }

    private func add(_ mark: Mark, to target: MarkStore.Target) -> Mark? {
        do { try marks.add(mark, to: target) } catch { return nil }
        marks.selected = (target, mark.id)
        Self.register(undo, marks, mark, on: target, present: false, name: String(localized: "Add Mark"))
        return mark
    }

    // MARK: - Changing

    func rename(_ id: String, _ text: String) {
        guard let target, let old = marks.marks(on: target).first(where: { $0.id == id }) else { return }
        let new = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard new != old.text else { return }
        _ = try? marks.update(id, on: target) { $0.text = new }
        Self.registerRename(undo, marks, id, on: target, back: old.text, name: String(localized: "Rename Mark"))
    }

    func remove(_ id: String) {
        guard let target, let mark = marks.marks(on: target).first(where: { $0.id == id }) else { return }
        try? marks.remove(id, from: target)
        Self.register(undo, marks, mark, on: target, present: true, name: String(localized: "Remove Mark"))
    }

    /// ⌘Z puts `mark` back as it was — there (`present`) or not — and ⇧⌘Z
    /// takes it again; the menu names the person's change, `name`.
    private static func register(_ undo: UndoManager?, _ store: MarkStore, _ mark: Mark, on target: MarkStore.Target,
                                 present: Bool, name: String) {
        guard let undo else { return }
        undo.registerUndo(withTarget: store) { store in
            MainActor.assumeIsolated {
                if present { try? store.add(mark, to: target) } else { try? store.remove(mark.id, from: target) }
                register(undo, store, mark, on: target, present: !present, name: name)
            }
        }
        undo.setActionName(name)
    }

    private static func registerRename(_ undo: UndoManager?, _ store: MarkStore, _ id: String, on target: MarkStore.Target,
                                       back text: String, name: String) {
        guard let undo else { return }
        undo.registerUndo(withTarget: store) { store in
            MainActor.assumeIsolated {
                guard let now = store.marks(on: target).first(where: { $0.id == id })?.text else { return }
                _ = try? store.update(id, on: target) { $0.text = text }
                registerRename(undo, store, id, on: target, back: now, name: name)
            }
        }
        undo.setActionName(name)
    }

    // MARK: - Finding

    /// Picks out the mark and brings it into view.
    func select(_ id: String) {
        guard let target, let mark = marks.marks(on: target).first(where: { $0.id == id }) else { return }
        marks.selected = (target, id)
        viewer.centre(onMetres: mark.anchor.x)
    }

    /// Picks out the next mark looked for along the axis (`forward`), or the
    /// one before; round at the ends.
    @discardableResult
    func step(forward: Bool) -> Mark? {
        guard let mark = SpectralMarks.step(list.shown, from: selected, forward: forward) else { return nil }
        select(mark.id)
        return mark
    }

    /// The marks the filter's words find in the other sources open — "Hα"
    /// in every spectrum at once.
    func elsewhere() -> [(source: SpecSource, mark: Mark)] {
        let filter = viewer.display.markFilter
        guard !filter.words.isEmpty, let unit = viewer.shownSpectralUnit else { return [] }
        let others = viewer.sources.filter { $0.url != viewer.selected?.url }
        return others.flatMap { source in
            SpecMarkList(marks: marks.marks(on: .init(file: source.url, hdu: nil)), filter: filter, unit: unit).shown
                .map { (source: source, mark: $0) }
        }
    }

    /// Shows `source` and picks out its mark `id`.
    func select(_ id: String, in source: SpecSource.ID) {
        viewer.selectedID = source
        select(id)
    }
}

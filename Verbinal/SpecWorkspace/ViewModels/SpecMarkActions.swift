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
        guard let added = add(mark, to: target) else { return nil }
        viewer.display.band = nil
        return added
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
        do { try marks.update(id, on: target) { $0.text = new } } catch { return }
        Self.registerRename(undo, marks, id, on: target, back: old.text, name: String(localized: "Rename Mark"))
    }

    func remove(_ id: String) {
        guard let target, let mark = marks.marks(on: target).first(where: { $0.id == id }) else { return }
        do { try marks.remove(id, from: target) } catch { return }
        Self.register(undo, marks, mark, on: target, present: true, name: String(localized: "Remove Mark"))
    }

    /// ⌘Z puts `mark` back as it was — there (`present`) or not — and ⇧⌘Z
    /// takes it again; the menu names the person's change, `name`.
    private static func register(_ undo: UndoManager?, _ store: MarkStore, _ mark: Mark, on target: MarkStore.Target,
                                 present: Bool, name: String) {
        guard let undo else { return }
        // Weak: the manager keeps the closure.
        undo.registerUndo(withTarget: store) { [weak undo] store in
            MainActor.assumeIsolated {
                var mark = mark
                if present {
                    // Its id may have gone to a mark made since: it takes another.
                    if store.marks(on: target).contains(where: { $0.id == mark.id }) { mark.id = store.newID(on: target) }
                    do { try store.add(mark, to: target) } catch { return }
                } else {
                    do { try store.remove(mark.id, from: target) } catch { return }
                }
                register(undo, store, mark, on: target, present: !present, name: name)
            }
        }
        undo.setActionName(name)
    }

    private static func registerRename(_ undo: UndoManager?, _ store: MarkStore, _ id: String, on target: MarkStore.Target,
                                       back text: String, name: String) {
        guard let undo else { return }
        undo.registerUndo(withTarget: store) { [weak undo] store in
            MainActor.assumeIsolated {
                guard let now = store.marks(on: target).first(where: { $0.id == id })?.text else { return }
                do { try store.update(id, on: target) { $0.text = text } } catch { return }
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
        // A file's marks once, however many sources are of it (a cube's spaxels).
        var seen: Set<MarkStore.Target> = target.map { [$0] } ?? []
        return viewer.sources.flatMap { source -> [(source: SpecSource, mark: Mark)] in
            let of = MarkStore.Target(file: source.url, hdu: nil)
            guard seen.insert(of).inserted else { return [] }
            return SpecMarkList(marks: marks.marks(on: of), filter: filter, unit: unit).shown.map { (source: source, mark: $0) }
        }
    }

    /// Shows `source` and picks out its mark `id`.
    func select(_ id: String, in source: SpecSource.ID) {
        viewer.selectedID = source
        select(id)
    }
}

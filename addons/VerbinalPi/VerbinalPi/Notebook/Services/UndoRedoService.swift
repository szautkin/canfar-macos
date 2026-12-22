// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Captures notebook cell state snapshots for undo/redo.
@MainActor
final class UndoRedoService {
    /// The cell objects themselves, so a restored cell keeps its identity and
    /// with it everything the file knew about it.
    private struct CellState {
        let cell: NotebookCell
        let type: NotebookCell.CellType
        let source: String
        let outputs: [CellOutput]
        let executionCount: Int?
        let isOutputCollapsed: Bool

        init(_ cell: NotebookCell) {
            self.cell = cell
            type = cell.cellType
            source = cell.source
            outputs = cell.outputs
            executionCount = cell.executionCount
            isOutputCollapsed = cell.isOutputCollapsed
        }

        func restored() -> NotebookCell {
            cell.cellType = type
            cell.source = source
            cell.outputs = outputs
            cell.executionCount = executionCount
            cell.isOutputCollapsed = isOutputCollapsed
            return cell
        }
    }

    private struct Snapshot {
        let cells: [CellState]
        let selectedIndex: Int

        init(_ cells: [NotebookCell], _ selectedIndex: Int) {
            self.cells = cells.map(CellState.init)
            self.selectedIndex = selectedIndex
        }
    }

    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []
    private let maxDepth = 50

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Capture current state before a mutation.
    func captureState(cells: [NotebookCell], selectedIndex: Int) {
        undoStack.append(Snapshot(cells, selectedIndex))
        if undoStack.count > maxDepth {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    /// Restore the previous state. Returns the restored cells and selected index.
    func undo(currentCells: [NotebookCell], currentSelectedIndex: Int) -> (cells: [NotebookCell], selectedIndex: Int)? {
        guard let snapshot = undoStack.popLast() else { return nil }
        redoStack.append(Snapshot(currentCells, currentSelectedIndex))
        return restore(snapshot)
    }

    /// Redo the last undone action.
    func redo(currentCells: [NotebookCell], currentSelectedIndex: Int) -> (cells: [NotebookCell], selectedIndex: Int)? {
        guard let snapshot = redoStack.popLast() else { return nil }
        undoStack.append(Snapshot(currentCells, currentSelectedIndex))
        return restore(snapshot)
    }

    func clear() {
        undoStack.removeAll()
        redoStack.removeAll()
    }

    private func restore(_ snapshot: Snapshot) -> (cells: [NotebookCell], selectedIndex: Int) {
        let cells = snapshot.cells.map { $0.restored() }
        let index = max(0, min(snapshot.selectedIndex, cells.count - 1))
        return (cells: cells, selectedIndex: index)
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// The notebook as its file holds it, so that saving writes back everything it
/// read: outputs, metadata, cell ids, attachments and keys this app does not know.
struct NotebookFile {
    private struct SavedCell {
        var json: [String: Any]
        /// The type the editor gave the cell; a type it does not know is edited as code.
        var editorType: NotebookCell.CellType
        var outputs: [[String: Any]]
        /// The displayed outputs `outputs` belongs to.
        var outputIDs: [UUID]
    }

    /// The document without its cells.
    private var document: [String: Any] = [
        "nbformat": 4,
        "nbformat_minor": 5,
        "metadata": [
            "kernelspec": ["name": "python3", "display_name": "Python 3", "language": "python"],
            "language_info": ["name": "python", "version": "3"],
        ],
    ]
    private var saved: [UUID: SavedCell] = [:]

    /// A new notebook.
    init() {}

    /// Read `.ipynb` data. Throws for anything that is not a notebook, which saving would overwrite.
    static func open(_ data: Data) throws -> (file: NotebookFile, cells: [NotebookCell]) {
        guard var root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              root["nbformat"] is Int,
              let rawCells = root["cells"] as? [[String: Any]] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var file = NotebookFile()
        root["cells"] = nil
        file.document = root
        let cells = rawCells.map { json -> NotebookCell in
            let type = NotebookCell.CellType(rawValue: json["cell_type"] as? String ?? "") ?? .code
            let cell = NotebookCell(cellType: type, source: NotebookOutput.text(json["source"]))
            cell.executionCount = json["execution_count"] as? Int
            cell.isOutputCollapsed = (json["metadata"] as? [String: Any])?["collapsed"] as? Bool ?? false
            let outputs = json["outputs"] as? [[String: Any]] ?? []
            cell.outputs = outputs.compactMap(NotebookOutput.display)
            file.saved[cell.id] = SavedCell(json: json, editorType: type,
                                            outputs: outputs, outputIDs: cell.outputs.map(\.id))
            return cell
        }
        return (file, cells)
    }

    /// Keep what the kernel answered for a cell, in the form the file takes.
    mutating func ran(_ cell: NotebookCell, _ result: KernelResult) {
        let outputs = (try? JSONSerialization.jsonObject(with: result.nbOutputs)) as? [[String: Any]] ?? []
        var entry = saved[cell.id] ?? SavedCell(json: [:], editorType: cell.cellType, outputs: [], outputIDs: [])
        entry.outputs = outputs
        entry.outputIDs = result.outputs.map(\.id)
        saved[cell.id] = entry
    }

    /// The `.ipynb` data for `cells`. New cells get an id, which they then keep.
    mutating func data(for cells: [NotebookCell]) throws -> Data {
        var root = document
        let hasIDs = (root["nbformat"] as? Int ?? 4) > 4 || (root["nbformat_minor"] as? Int ?? 0) >= 5
        root["cells"] = cells.map { cell -> [String: Any] in
            var entry = saved[cell.id]
                ?? SavedCell(json: [:], editorType: cell.cellType, outputs: [], outputIDs: [])
            var json = entry.json
            if json["cell_type"] == nil || cell.cellType != entry.editorType {
                json["cell_type"] = cell.cellType.rawValue
            }
            if json["source"] == nil || NotebookOutput.text(json["source"]) != cell.source {
                json["source"] = NotebookParser.splitSourceLines(cell.source)
            }
            var metadata = json["metadata"] as? [String: Any] ?? [:]
            if cell.isOutputCollapsed {
                metadata["collapsed"] = true
            } else if metadata["collapsed"] as? Bool == true {
                metadata["collapsed"] = nil
            }
            json["metadata"] = metadata
            if hasIDs, (json["id"] as? String)?.isEmpty != false {
                json["id"] = NotebookParser.generateCellId()
                entry.json["id"] = json["id"]
                saved[cell.id] = entry
            }
            if json["cell_type"] as? String == "code" {
                json["execution_count"] = cell.executionCount ?? NSNull() as Any
                json["outputs"] = entry.outputIDs == cell.outputs.map(\.id)
                    ? entry.outputs
                    : cell.outputs.map { NotebookOutput.saved($0, executionCount: cell.executionCount) }
            } else {
                json["outputs"] = nil
                json["execution_count"] = nil
            }
            return json
        }
        let pretty = try JSONSerialization.data(withJSONObject: root,
                                                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return Self.oneSpaceIndent(pretty)
    }

    /// Jupyter indents by one space where Foundation uses two.
    private static func oneSpaceIndent(_ data: Data) -> Data {
        var out = Data()
        out.reserveCapacity(data.count)
        var indent = 0
        var leading = true
        for byte in data {
            if leading && byte == UInt8(ascii: " ") {
                indent += 1
                continue
            }
            if leading {
                out.append(contentsOf: repeatElement(UInt8(ascii: " "), count: indent / 2))
                leading = false
            }
            out.append(byte)
            if byte == UInt8(ascii: "\n") {
                leading = true
                indent = 0
            }
        }
        out.append(UInt8(ascii: "\n"))
        return out
    }
}

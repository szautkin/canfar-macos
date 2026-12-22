// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalPi

/// A notebook is the person's work: opening and saving must lose nothing.
@MainActor
final class NotebookFileTests: XCTestCase {

    private let original = """
    {"nbformat": 4, "nbformat_minor": 5,
     "metadata": {"kernelspec": {"name": "astro", "display_name": "Astro", "language": "python"},
                  "widgets": {"state": {}}},
     "cells": [
       {"cell_type": "code", "id": "aaaa", "execution_count": 7, "metadata": {"tags": ["keep"], "scrolled": true},
        "source": ["print(1)\\n", "2"],
        "outputs": [
          {"output_type": "stream", "name": "stdout", "text": ["1\\n"]},
          {"output_type": "execute_result", "execution_count": 7, "metadata": {},
           "data": {"text/plain": "2", "application/json": {"a": 1}}},
          {"output_type": "display_data", "metadata": {"needs_background": "light"},
           "data": {"image/png": "iVBORw0KGgo="}},
          {"output_type": "error", "ename": "ValueError", "evalue": "no", "traceback": ["a", "b"]}]},
       {"cell_type": "markdown", "id": "bbbb", "metadata": {}, "source": "# Title",
        "attachments": {"x.png": {"image/png": "iVBORw0KGgo="}}},
       {"cell_type": "raw", "id": "cccc", "metadata": {}, "source": ["raw"]}
     ]}
    """

    private func json(_ data: Data) throws -> NSDictionary {
        try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }

    private func cells(_ data: Data) throws -> [[String: Any]] {
        try XCTUnwrap(try json(data)["cells"] as? [[String: Any]])
    }

    private func temporaryNotebook(_ text: String, extension ext: String = "ipynb") throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(ext)")
        try Data(text.utf8).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testOpenAndSaveKeepsEverything() throws {
        let url = try temporaryNotebook(original)
        let model = NotebookModel()
        try model.openFile(url: url)
        XCTAssertEqual(model.cells.first?.outputs.count, 4)
        try model.saveFile()
        XCTAssertEqual(try json(Data(contentsOf: url)), try json(Data(original.utf8)))
    }

    func testEditingOneCellLeavesItsOutputsAndTheOthers() throws {
        var (file, opened) = try NotebookFile.open(Data(original.utf8))
        opened[0].source = "print(3)"
        let saved = try cells(file.data(for: opened))
        XCTAssertEqual(saved[0]["source"] as? [String], ["print(3)"])
        XCTAssertEqual((saved[0]["outputs"] as? [Any])?.count, 4)
        XCTAssertEqual(saved[2]["cell_type"] as? String, "raw")
    }

    func testClearedOutputsAreSavedCleared() throws {
        var (file, opened) = try NotebookFile.open(Data(original.utf8))
        opened[0].outputs = []
        let saved = try cells(file.data(for: opened))
        XCTAssertEqual((saved[0]["outputs"] as? [Any])?.count, 0)
    }

    func testRunOutputsAreSavedAsTheKernelSentThem() throws {
        var assembler = KernelOutputAssembler()
        let messages = """
        {"type": "error", "ename": "KeyError", "evalue": "'k'", "traceback": ["Traceback\\n", "KeyError: 'k'\\n"]}
        {"type": "execute_reply", "exec_count": 1, "success": false}
        \(KernelOutputAssembler.sentinel)

        """
        let result = try XCTUnwrap(assembler.append(Data(messages.utf8)).first)
        XCTAssertFalse(result.succeeded)

        var file = NotebookFile()
        let cell = NotebookCell(cellType: .code, source: "d['k']")
        cell.outputs = result.outputs
        file.ran(cell, result)
        let output = try XCTUnwrap((try cells(file.data(for: [cell]))[0]["outputs"] as? [[String: Any]])?.first)
        XCTAssertEqual(output["ename"] as? String, "KeyError")
        XCTAssertEqual(output["evalue"] as? String, "'k'")
    }

    func testANewCellKeepsTheIDOfItsFirstSave() throws {
        var file = NotebookFile()
        let cell = NotebookCell(cellType: .code, source: "x")
        XCTAssertEqual(try file.data(for: [cell]), try file.data(for: [cell]))
    }

    func testJSONThatIsNotANotebookIsRefused() throws {
        let url = try temporaryNotebook("{\"name\": \"a package\"}")
        XCTAssertThrowsError(try NotebookModel().openFile(url: url))
    }

    func testAssemblerJoinsLinesSplitAcrossChunks() {
        var assembler = KernelOutputAssembler()
        let bytes = Data("{\"type\":\"stream\",\"text\":\"é\"}\n\(KernelOutputAssembler.sentinel)\n".utf8)
        var results: [KernelResult] = []
        for byte in bytes { results += assembler.append(Data([byte])) }
        XCTAssertEqual(results.map { $0.outputs.map(\.text) }, [["é"]])
    }
}

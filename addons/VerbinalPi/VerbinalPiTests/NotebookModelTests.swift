// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalPi

/// Editing, tabs, autosave and recovery. A test run has its own Application Support.
@MainActor
final class NotebookModelTests: XCTestCase {

    private func temporaryNotebook(_ source: String = "x = 1") throws -> URL {
        var file = NotebookFile()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).ipynb")
        try file.data(for: [NotebookCell(cellType: .code, source: source)]).write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func exists(_ url: URL?) -> Bool {
        url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
    }

    func testUndoOfADeleteBringsBackTheCellWithItsOutputs() throws {
        let model = NotebookModel()
        let cell = model.cells[0]
        cell.outputs = [CellOutput(type: .stdout, text: "out", imageBase64: nil)]
        cell.executionCount = 3
        model.selectedCellId = cell.id
        model.deleteSelectedCell()
        model.undo()
        XCTAssertEqual(model.cells.map(\.id), [cell.id])
        XCTAssertEqual(model.cells[0].outputs.map(\.text), ["out"])
        XCTAssertEqual(model.cells[0].executionCount, 3)
    }

    func testDeletingNothingRecordsNoUndoStep() {
        let model = NotebookModel()
        model.selectedCellId = nil
        model.deleteSelectedCell()
        XCTAssertFalse(model.undoRedo.canUndo)
    }

    func testRunningAMarkdownCellStartsNoKernel() async {
        let model = NotebookModel()
        model.isEditMode = true
        await model.runCell(NotebookCell(cellType: .markdown, source: "prose"))
        XCTAssertFalse(model.isEditMode)
        XCTAssertEqual(model.kernelState, .stopped)
        XCTAssertEqual(model.executionCounter, 0)
    }

    func testOnlyPlainPackageNamesAreInstalled() {
        for name in ["numpy", "scikit-learn", "ruamel.yaml", "x"] {
            XCTAssertTrue(NotebookModel.isPackageName(name), name)
        }
        for name in ["--index-url=https://example.org", "-r", "git+https://x", "a;b", "$(id)", "", "a b", "a\nb"] {
            XCTAssertFalse(NotebookModel.isPackageName(name), name)
        }
    }

    func testClosingATabToTheLeftKeepsTheActiveOne() {
        let host = NotebookTabHostModel()
        host.newTab(); host.newTab(); host.newTab()
        host.activeTabIndex = 1
        let active = host.activeTab?.id
        host.closeTab(at: 0)
        XCTAssertEqual(host.activeTab?.id, active)
    }

    func testClosingAModifiedTabAsks() {
        let host = NotebookTabHostModel()
        host.newTab()
        host.tabs[0].isDirty = true
        host.confirmClose = { _ in .cancel }
        host.closeTab(at: 0)
        XCTAssertEqual(host.tabs.count, 1)
        host.confirmClose = { _ in .discard }
        host.closeTab(at: 0)
        XCTAssertTrue(host.tabs.isEmpty)
    }

    func testAutoSaveFollowsAChangeOfCellTypeAndARename() throws {
        let model = NotebookModel()
        model.isDirty = true
        model.cells[0].source = "text"
        model.autoSave.saveNow(model)
        let first = try XCTUnwrap(model.autoSave.writtenURL)
        let code = try Data(contentsOf: first)
        model.cells[0].cellType = .markdown
        model.autoSave.saveNow(model)
        XCTAssertNotEqual(try Data(contentsOf: first), code)

        model.filePath = URL(fileURLWithPath: "/nowhere/renamed.ipynb")
        model.autoSave.saveNow(model)
        XCTAssertFalse(exists(first))
        let second = model.autoSave.writtenURL
        XCTAssertTrue(exists(second))
        model.autoSave.cleanup()
        XCTAssertFalse(exists(second))
    }

    func testSavingRemovesTheAutoSave() throws {
        let model = NotebookModel()
        try model.openFile(url: temporaryNotebook())
        model.cells[0].source = "x = 2"
        model.isDirty = true
        model.autoSave.saveNow(model)
        let autosave = model.autoSave.writtenURL
        XCTAssertTrue(exists(autosave))
        try model.saveFile()
        XCTAssertFalse(exists(autosave))
    }

    func testARecoveredNotebookHasAnAutoSaveBeforeTheOldOneGoes() throws {
        let old = try temporaryNotebook("lost work")
        let host = NotebookTabHostModel()
        try host.recover(old)
        let model = try XCTUnwrap(host.activeTab)
        XCTAssertNil(model.filePath)
        XCTAssertTrue(model.isDirty)
        XCTAssertTrue(exists(model.autoSave.writtenURL))
        XCTAssertFalse(exists(old))
        model.stopAutoSave()
    }

    func testARecentNotebookResolvesThroughItsBookmark() throws {
        let url = try temporaryNotebook()
        let entry = RecentNotebookEntry(url: url)
        XCTAssertEqual(entry.resolvedURL().resolvingSymlinksInPath(), url.resolvingSymlinksInPath())
        var old = entry
        old.bookmark = nil
        XCTAssertEqual(old.resolvedURL().path, url.standardizedFileURL.path)
    }

    func testASelectionIsCutToShorterText() {
        let ranges = PythonTextEditor.clamped([NSValue(range: NSRange(location: 8, length: 4)),
                                               NSValue(range: NSRange(location: 2, length: 9))], to: 5)
        XCTAssertEqual(ranges.map(\.rangeValue), [NSRange(location: 5, length: 0), NSRange(location: 2, length: 3)])
    }

    func testTheBundledManifestLoads() {
        XCTAssertEqual(VerbinalPiApp.loadBakedManifest().addonID, "com.codebg.Verbinal.addon.notebook")
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif

/// Access to a file the person chose, held for as long as this object lives.
private final class ScopedAccess {
    private let url: URL
    private let started: Bool

    init(_ url: URL) {
        self.url = url
        started = url.startAccessingSecurityScopedResource()
    }

    deinit {
        if started { url.stopAccessingSecurityScopedResource() }
    }
}

/// Manages a single notebook: kernel lifecycle, cells, file I/O, execution.
@Observable
@MainActor
final class NotebookModel: Identifiable {
    let id = UUID()
    let kernelService = KernelService()
    let autoSave = AutoSaveService()
    let undoRedo = UndoRedoService()

    var cells: [NotebookCell] = [NotebookCell(cellType: .code)]
    var kernelState: KernelState = .stopped
    var selectedCellId: UUID?
    var executionCounter = 0
    var errorMessage: String?
    var missingPackages: [String] = []
    var showDependencyAlert = false
    var isInstallingPackages = false
    var installStatusMessage: String?
    var installFailed = false

    // File state
    var filePath: URL?
    var isDirty = false
    var isEditMode = false // false = command mode, true = edit mode

    // Cell clipboard
    var cellClipboard: (source: String, type: NotebookCell.CellType)?

    @ObservationIgnored private var file = NotebookFile()
    @ObservationIgnored private var fileAccess: ScopedAccess?
    @ObservationIgnored private(set) var dependencyScan: Task<Void, Never>?
    @ObservationIgnored private var statusClear: Task<Void, Never>?

    func startAutoSave() {
        autoSave.start(model: self)
    }

    /// Stop auto-saving and remove the autosave: the notebook is being closed.
    func stopAutoSave() {
        autoSave.stop()
        autoSave.cleanup()
    }

    var isKernelRunning: Bool { kernelState == .idle || kernelState == .busy }

    var fileName: String {
        filePath?.lastPathComponent ?? "Untitled"
    }

    var tabTitle: String {
        isDirty ? "\(fileName)*" : fileName
    }

    var selectedCell: NotebookCell? {
        cells.first { $0.id == selectedCellId }
    }

    // MARK: - File I/O

    func openFile(url: URL) throws {
        let access = ScopedAccess(url)
        let data = try Data(contentsOf: url)

        let opened: (file: NotebookFile, cells: [NotebookCell])
        switch url.pathExtension.lowercased() {
        case "py", "md":
            guard let text = String(data: data, encoding: .utf8) else {
                throw CocoaError(.fileReadInapplicableStringEncoding)
            }
            let type: NotebookCell.CellType = url.pathExtension.lowercased() == "md" ? .markdown : .code
            opened = (NotebookFile(), [NotebookCell(cellType: type, source: text)])
        default:
            opened = try NotebookFile.open(data)
        }

        file = opened.file
        cells = opened.cells.isEmpty ? [NotebookCell(cellType: .code)] : opened.cells
        selectedCellId = cells.first?.id
        filePath = url
        fileAccess = access
        isDirty = false
        isEditMode = false
        executionCounter = 0
        errorMessage = nil
        missingPackages = []
        showDependencyAlert = false
        undoRedo.clear()

        // Check for missing Python dependencies
        checkDependencies()
    }

    /// The notebook as `.ipynb` data.
    func serializedData() throws -> Data {
        try file.data(for: cells)
    }

    func saveFile() throws {
        // A .py or .md file is never overwritten with notebook JSON.
        guard let url = filePath, url.pathExtension.lowercased() == "ipynb" else {
            #if os(macOS)
            try saveFileAs()
            return
            #else
            throw CocoaError(.featureUnsupported)
            #endif
        }
        try write(to: url)
    }

    /// Write to `url`, which becomes the notebook's file only once it holds it.
    func write(to url: URL) throws {
        let access = url == filePath ? fileAccess : ScopedAccess(url)
        try serializedData().write(to: url, options: .atomic)
        filePath = url
        fileAccess = access
        isDirty = false
        autoSave.cleanup()
    }

    #if os(macOS)
    func saveFileAs() throws {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = filePath.map { "\($0.deletingPathExtension().lastPathComponent).ipynb" }
            ?? "Untitled.ipynb"
        if let notebook = UTType(filenameExtension: "ipynb", conformingTo: .json) {
            panel.allowedContentTypes = [notebook]
        }
        panel.canCreateDirectories = true
        panel.title = "Save Notebook"

        let response = panel.runModal()
        guard response == .OK, let url = panel.url else { return }
        try write(to: url)
    }
    #endif

    // MARK: - Kernel Lifecycle

    func startKernel() async {
        kernelState = .starting
        errorMessage = nil
        do {
            try await kernelService.start(workingDirectory: filePath?.deletingLastPathComponent())
            kernelState = await kernelService.getState()
        } catch {
            kernelState = .error(error.localizedDescription)
            errorMessage = error.localizedDescription
        }
    }

    func stopKernel() async {
        await kernelService.stop()
        kernelState = .stopped
    }

    func restartKernel() async {
        await stopKernel()
        await startKernel()
    }

    // MARK: - Undo/Redo

    private var selectedIndex: Int {
        cells.firstIndex(where: { $0.id == selectedCellId }) ?? 0
    }

    private func captureForUndo() {
        undoRedo.captureState(cells: cells, selectedIndex: selectedIndex)
    }

    func undo() {
        apply(undoRedo.undo(currentCells: cells, currentSelectedIndex: selectedIndex))
    }

    func redo() {
        apply(undoRedo.redo(currentCells: cells, currentSelectedIndex: selectedIndex))
    }

    private func apply(_ restored: (cells: [NotebookCell], selectedIndex: Int)?) {
        guard let restored else { return }
        cells = restored.cells
        selectedCellId = cells.indices.contains(restored.selectedIndex) ? cells[restored.selectedIndex].id : cells.first?.id
        isDirty = true
    }

    // MARK: - Cell Operations

    func addCellAbove(type: NotebookCell.CellType = .code) {
        captureForUndo()
        let newCell = NotebookCell(cellType: type)
        if let sel = selectedCell, let idx = cells.firstIndex(where: { $0.id == sel.id }) {
            cells.insert(newCell, at: idx)
        } else {
            cells.insert(newCell, at: 0)
        }
        selectedCellId = newCell.id
        isDirty = true
    }

    func addCellBelow(type: NotebookCell.CellType = .code) {
        captureForUndo()
        let newCell = NotebookCell(cellType: type)
        if let sel = selectedCell, let idx = cells.firstIndex(where: { $0.id == sel.id }) {
            cells.insert(newCell, at: min(idx + 1, cells.count))
        } else {
            cells.append(newCell)
        }
        selectedCellId = newCell.id
        isDirty = true
    }

    func deleteSelectedCell() {
        guard let sel = selectedCell else { return }
        captureForUndo()
        let idx = selectedIndex
        cells.removeAll { $0.id == sel.id }
        if cells.isEmpty { cells = [NotebookCell(cellType: .code)] }
        selectedCellId = cells[min(idx, cells.count - 1)].id
        isDirty = true
    }

    func moveCell(_ cell: NotebookCell, direction: Int) {
        guard let idx = cells.firstIndex(where: { $0.id == cell.id }) else { return }
        let newIdx = idx + direction
        guard newIdx >= 0, newIdx < cells.count else { return }
        captureForUndo()
        cells.swapAt(idx, newIdx)
        isDirty = true
    }

    func changeCellType(_ type: NotebookCell.CellType) {
        guard let cell = selectedCell, cell.cellType != type else { return }
        captureForUndo()
        cell.cellType = type
        isDirty = true
    }

    func copyCell() {
        guard let cell = selectedCell else { return }
        cellClipboard = (source: cell.source, type: cell.cellType)
    }

    func pasteCell() {
        guard let clip = cellClipboard else { return }
        captureForUndo()
        let newCell = NotebookCell(cellType: clip.type, source: clip.source)
        if let sel = selectedCell, let idx = cells.firstIndex(where: { $0.id == sel.id }) {
            cells.insert(newCell, at: idx + 1)
        } else {
            cells.append(newCell)
        }
        selectedCellId = newCell.id
        isDirty = true
    }

    func toggleOutputCollapse() {
        guard let cell = selectedCell else { return }
        cell.isOutputCollapsed.toggle()
    }

    func selectPreviousCell() {
        guard let sel = selectedCell, let idx = cells.firstIndex(where: { $0.id == sel.id }), idx > 0 else { return }
        selectedCellId = cells[idx - 1].id
        isEditMode = false
    }

    func selectNextCell() {
        guard let sel = selectedCell, let idx = cells.firstIndex(where: { $0.id == sel.id }), idx < cells.count - 1 else { return }
        selectedCellId = cells[idx + 1].id
        isEditMode = false
    }

    func clearAllOutputs() {
        captureForUndo()
        for cell in cells {
            cell.outputs = []
            cell.executionCount = nil
        }
        isDirty = true
    }

    // MARK: - Execution

    func runCell(_ cell: NotebookCell) async {
        // Markdown is shown, not run.
        guard cell.cellType == .code else {
            isEditMode = false
            return
        }
        if !isKernelRunning { await startKernel() }
        guard isKernelRunning else { return }

        cell.isExecuting = true
        cell.outputs = []
        executionCounter += 1
        let count = executionCounter
        kernelState = .busy

        do {
            let result = try await kernelService.execute(code: cell.source, execCount: count)
            cell.outputs = result.outputs
            cell.executionCount = count
            file.ran(cell, result)
        } catch {
            cell.outputs = [CellOutput(type: .error, text: error.localizedDescription, imageBase64: nil)]
        }

        cell.isExecuting = false
        kernelState = await kernelService.getState()
        isDirty = true
    }

    func runSelectedAndAdvance() async {
        guard let cell = selectedCell else { return }
        await runCell(cell)
        if let idx = cells.firstIndex(where: { $0.id == cell.id }), idx + 1 < cells.count {
            selectedCellId = cells[idx + 1].id
        } else {
            addCellBelow()
        }
    }

    func runAllCells() async {
        for cell in cells where cell.cellType == .code {
            await runCell(cell)
        }
    }

    // MARK: - Dependencies

    func checkDependencies() {
        checkDependencies(pythonPath: PythonDiscoveryService.shared.pythonPath)
    }

    func checkDependencies(pythonPath: String?) {
        dependencyScan?.cancel()
        // Until discovery has found a Python there is nothing to ask; the root
        // view checks again when it does.
        guard let pythonPath,
              PythonDiscoveryService.canInstallPackages(with: pythonPath) else { return }
        let sources = cells.filter { $0.cellType == .code }.map(\.source)
        // Isolation strategy: the package scan launches a `pip list` subprocess
        // and must not block the MainActor. We hand the inputs (plain value types:
        // `sources`, `pythonPath`) to a detached task, do the blocking work inside
        // a `nonisolated` helper that captures NO `self`, then marshal the result
        // back onto the MainActor in a single hop.
        dependencyScan = Task { [weak self] in
            let missing = await Task.detached {
                Self.scanMissingPackages(sources: sources, pythonPath: pythonPath)
            }.value
            // A newer scan, or another file, has taken its place.
            guard !Task.isCancelled, let self else { return }
            self.missingPackages = missing
            self.showDependencyAlert = !missing.isEmpty
        }
    }

    /// Off-actor dependency scan. Runs `DependencyScanner.findMissing`, which
    /// spawns a `pip list` subprocess and blocks until it exits — therefore this
    /// MUST run off the MainActor.
    nonisolated static func scanMissingPackages(sources: [String], pythonPath: String) -> [String] {
        DependencyScanner.findMissing(sources: sources, pythonPath: pythonPath)
    }

    /// A plain distribution name: nothing pip would read as a flag, a URL or a path.
    nonisolated static func isPackageName(_ name: String) -> Bool {
        name.range(of: #"\A[A-Za-z0-9]([A-Za-z0-9._-]*[A-Za-z0-9])?\z"#, options: .regularExpression) != nil
    }

    func installMissingPackages() async {
        let names = missingPackages.filter(Self.isPackageName)
        missingPackages = []
        guard !names.isEmpty, !isInstallingPackages else { return }
        let packages = names.joined(separator: " ")

        isInstallingPackages = true
        installFailed = false
        statusClear?.cancel()
        installStatusMessage = "Installing \(names.count) package(s)..."
        defer { isInstallingPackages = false }

        if !isKernelRunning { await startKernel() }
        guard isKernelRunning else {
            installFailed = true
            installStatusMessage = "Failed: kernel not running"
            return
        }

        kernelState = .busy
        // Show results in a cell at the top
        let installCell = NotebookCell(cellType: .code, source: "# pip install \(packages)")
        var result: KernelResult?
        do {
            let answer = try await kernelService.execute(code: "%pip install \(packages)", execCount: 0)
            result = answer
            installCell.outputs = answer.outputs
            installFailed = !answer.succeeded
        } catch {
            installCell.outputs = [CellOutput(type: .error, text: error.localizedDescription, imageBase64: nil)]
            installFailed = true
        }
        kernelState = await kernelService.getState()
        installStatusMessage = installFailed
            ? "Installation failed (check output for details)"
            : "Packages installed successfully"
        captureForUndo()
        cells.insert(installCell, at: 0)
        if let result { file.ran(installCell, result) }
        selectedCellId = installCell.id
        isDirty = true

        // Clear status after 5 seconds
        statusClear = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.installStatusMessage = nil
        }
    }
}

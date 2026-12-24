// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import VerbinalKit
#if os(macOS)
import AppKit
#endif

/// Manages multiple notebook tabs.
@Observable
@MainActor
final class NotebookTabHostModel: DocumentRow {
    enum CloseDecision { case save, discard, cancel }

    var documents = OpenDocuments<NotebookModel>()
    var lastError: String?
    let recentNotebooks = RecentNotebooksService()
    /// Asked before a tab with unsaved changes closes.
    @ObservationIgnored var confirmClose: @MainActor (NotebookModel) -> CloseDecision = NotebookTabHostModel.askToClose

    var activeTab: NotebookModel? { documents.front }

    private func add(_ model: NotebookModel) {
        documents.add(model)
        model.startAutoSave()
    }

    func newTab() {
        add(NotebookModel())
    }

    func openFile(url: URL) throws {
        // Check if already open
        if let open = tabs.first(where: { $0.filePath?.standardizedFileURL == url.standardizedFileURL }) {
            documents.show(open.id)
            return
        }
        let model = NotebookModel()
        try model.openFile(url: url)
        add(model)
        recentNotebooks.add(url: url)
    }

    /// Open an autosave as an unsaved notebook. The autosave is removed only once
    /// the notebook has one of its own.
    func recover(_ autosave: URL) throws {
        let model = NotebookModel()
        try model.openFile(url: autosave)
        model.filePath = nil // forces Save As
        model.isDirty = true
        add(model)
        model.autoSave.saveNow(model)
        if let written = model.autoSave.writtenURL, written.standardizedFileURL != autosave.standardizedFileURL {
            try? FileManager.default.removeItem(at: autosave)
        }
    }

    /// Before the app quits: keep unsaved work for recovery and end the kernels.
    func prepareToQuit() {
        for tab in tabs { tab.autoSave.saveNow(tab) }
        KernelProcesses.terminateAll()
    }

    func closeTab(at index: Int) {
        guard index >= 0, index < tabs.count else { return }
        let model = tabs[index]
        if model.isDirty {
            switch confirmClose(model) {
            case .cancel: return
            case .discard: break
            case .save:
                do { try model.saveFile() }
                catch { model.errorMessage = error.localizedDescription }
                // The save failed, or its panel was cancelled: keep the tab.
                if model.isDirty { return }
            }
        }
        guard documents.contains(model.id) else { return }
        model.stopAutoSave()
        Task { await model.stopKernel() }
        documents.close(model.id)
    }

    #if os(macOS)
    /// Ask for a file and open it in a tab.
    func openWithPicker() throws {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = "Open Notebook"
        panel.message = "Select a .ipynb, .py, or .md file"

        let response = panel.runModal()
        guard response == .OK, let url = panel.url else { return }
        try openFile(url: url)
    }
    #endif

    private static func askToClose(_ model: NotebookModel) -> CloseDecision {
        #if os(macOS)
        let alert = NSAlert()
        alert.messageText = "Save changes to \(model.fileName)?"
        alert.informativeText = "Your changes will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Don't Save")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .save
        case .alertThirdButtonReturn: return .discard
        default: return .cancel
        }
        #else
        return .cancel
        #endif
    }
}

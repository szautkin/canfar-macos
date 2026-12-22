// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os.log
import VerbinalKit

/// Auto-saves notebook state every 30 seconds to protect against crashes.
@MainActor
final class AutoSaveService {
    private static let logger = Logger(subsystem: "com.codebg.VerbinalPi", category: "AutoSave")
    private static let interval: TimeInterval = 30
    private var timer: Task<Void, Never>?
    /// The file this notebook's state is in, which a rename of the notebook does not move.
    private(set) var writtenURL: URL?
    private var writtenData: Data?

    static var autoSaveDirectory: URL {
        AppSupport.directory.appendingPathComponent("Verbinal/AutoSave", isDirectory: true)
    }

    func start(model: NotebookModel) {
        stop()
        timer = Task { [weak self, weak model] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Self.interval))
                guard !Task.isCancelled, let self, let model else { return }
                self.saveNow(model)
            }
        }
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    /// Write the notebook if it has unsaved changes that are not yet on disk.
    func saveNow(_ model: NotebookModel) {
        guard model.isDirty else { return }
        do {
            let data = try model.serializedData()
            let url = autoSavePath(for: model)
            guard data != writtenData || url != writtenURL else { return }
            try FileManager.default.createDirectory(at: Self.autoSaveDirectory, withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            if let old = writtenURL, old != url { try? FileManager.default.removeItem(at: old) }
            writtenURL = url
            writtenData = data
            Self.logger.debug("Auto-saved to \(url.lastPathComponent)")
        } catch {
            Self.logger.warning("Auto-save failed: \(error.localizedDescription)")
        }
    }

    /// Remove the autosave: the notebook is saved, or its changes were given up.
    func cleanup() {
        if let url = writtenURL { try? FileManager.default.removeItem(at: url) }
        writtenURL = nil
        writtenData = nil
    }

    private func autoSavePath(for model: NotebookModel) -> URL {
        let name = model.filePath?.deletingPathExtension().lastPathComponent ?? "untitled"
        let hash = String(model.id.uuidString.prefix(8))
        return Self.autoSaveDirectory.appendingPathComponent("\(name)-\(hash).autosave.ipynb")
    }

    /// Find orphaned autosave files from previous crashes.
    static func findRecoverableFiles() -> [(url: URL, name: String, date: Date)] {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: autoSaveDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return [] }

        return files
            .filter { $0.pathExtension == "ipynb" && $0.lastPathComponent.contains(".autosave.") }
            .compactMap { url -> (url: URL, name: String, date: Date)? in
                let attrs = try? url.resourceValues(forKeys: [.contentModificationDateKey])
                let name = url.lastPathComponent
                    .replacingOccurrences(of: ".autosave.ipynb", with: "")
                    .components(separatedBy: "-").dropLast().joined(separator: "-")
                return (url: url, name: name.isEmpty ? "Untitled" : name, date: attrs?.contentModificationDate ?? Date.distantPast)
            }
            .sorted { $0.date > $1.date }
    }

    static func discardAll() {
        let files = findRecoverableFiles()
        for file in files {
            try? FileManager.default.removeItem(at: file.url)
        }
    }
}

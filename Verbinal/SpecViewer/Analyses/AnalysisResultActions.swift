// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import UniformTypeIdentifiers
import VerbinalKit

/// Where a run is kept: its project's folder, in the person's storage or
/// on this Mac (plan 55 2.9.3).
enum AnalysisRunPlace: Equatable {
    /// From the person's home: `Verbinal-Analysis/HD 12345`.
    case storage(project: String)
    /// The project's folder on this Mac.
    case mac(folder: URL)

    /// The run's own folder, as Show in Storage or Finder opens it.
    func runFolder(_ id: String) -> String {
        switch self {
        case .storage(let project): "\(project)/runs/\(id)"
        case .mac(let folder): folder.appendingPathComponent("runs/\(id)").path
        }
    }
}

/// A result's actions (plan 55 2.9.3): its values copied, its folder shown,
/// its products saved where the person chooses.
extension AppState {
    /// Where `run` is kept: in the open project, when it is one of its runs.
    func place(of run: AnalysisRun) -> AnalysisRunPlace? {
        guard let open = specViewer.projects.open, open.project.runs.contains(where: { $0.id == run.id }) else { return nil }
        switch open.entry.place {
        case .storage: return .storage(project: "\(StorageProjectPlace.folder)/\(open.entry.name)")
        case .mac:
            return .mac(folder: URL(fileURLWithPath: specViewer.projects.location(of: open.entry)).deletingLastPathComponent())
        }
    }

    /// Puts `run`'s values on the clipboard, tab-separated with a header —
    /// a spreadsheet pastes them as a table.
    @discardableResult
    func copyValues(of run: AnalysisRun) -> Bool {
        guard let descriptor = analyses.runner.catalog[run.analysis] else { return false }
        return PlatformClipboard.copy(AnalysisResultTable.values(run, descriptor, format: .tsv))
    }

    /// Shows `path` of `run`'s project (its folder when nil): in Storage,
    /// or selected in the Finder for a project on this Mac.
    func show(_ path: String? = nil, of run: AnalysisRun) {
        switch place(of: run) {
        case .storage(let project)?:
            showStorageFolder(path.map { "\(project)/\(($0 as NSString).deletingLastPathComponent)" } ?? "\(project)/runs/\(run.id)")
        case .mac(let folder)?:
            let file = folder.appendingPathComponent(path ?? "runs/\(run.id)/run.json")
            NSWorkspace.shared.activateFileViewerSelecting([file])
        case nil:
            break
        }
    }

    /// Asks where on this Mac to save a copy of `run`'s product at `path`
    /// (`products/…`), then saves it there. Nil when the person cancelled.
    func saveCopy(of path: String, of run: AnalysisRun) async throws -> URL? {
        let data: Data
        switch place(of: run) {
        case .storage(let project)?:
            guard let remote = specViewer.projects.remote else {
                throw Problem(.signInRequired, String(localized: "Sign in to read your CANFAR storage"), retry: false)
            }
            data = try await remote.read("\(project)/\(path)")
        case .mac(let folder)?:
            data = try Data(contentsOf: folder.appendingPathComponent(path))
        case nil:
            throw Problem(.refused, String(localized: "Open the run's project to save its products"), retry: false)
        }
        let name = (path as NSString).lastPathComponent
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: (name as NSString).pathExtension) ?? .data]
        panel.nameFieldStringValue = name
        guard await UIPresentations.shared.runModal(panel, "Save a Copy") == .OK, let url = panel.url else { return nil }
        let what = "\(name) of the run \(run.id) to \(url.lastPathComponent)"
        do {
            try data.write(to: url, options: .atomic)
            ChangeLog.shared.done("export_analysis_run", what)
        } catch {
            ChangeLog.shared.failed("export_analysis_run", what, because: error.localizedDescription)
            throw error
        }
        return url
    }
}

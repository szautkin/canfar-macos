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
        guard let open = projectSession.projects.open, open.project.runs.contains(where: { $0.id == run.id }) else { return nil }
        switch open.entry.place {
        case .storage: return .storage(project: "\(StorageProjectPlace.folder)/\(open.entry.name)")
        case .mac:
            return .mac(folder: URL(fileURLWithPath: projectSession.projects.location(of: open.entry)).deletingLastPathComponent())
        }
    }

    /// Puts `run`'s values on the clipboard, tab-separated with a header —
    /// a spreadsheet pastes them as a table.
    @discardableResult
    func copyValues(of run: AnalysisRun) -> Bool {
        guard let descriptor = analyses.runner.catalog[run.analysis] else { return false }
        return PlatformClipboard.copy(AnalysisResultTable.values(run, descriptor, format: .tsv))
    }

    /// A product's path as a run's record has it, only inside `products/`:
    /// a record read from a shared or edited project is not taken at its word.
    private func checkProduct(_ path: String) throws {
        guard AnalysisEnvelope.isProductPath(path) else {
            throw Problem(.refused, String(localized: "“\(path)” is not a product of this run"), retry: false)
        }
    }

    /// Shows `path` of `run`'s project (its folder when nil): in Storage,
    /// or selected in the Finder for a project on this Mac.
    func show(_ path: String? = nil, of run: AnalysisRun) {
        if let path, !AnalysisEnvelope.isProductPath(path) { return }
        switch place(of: run) {
        case .storage(let project)?:
            showStorageFolder(path.map { "\(project)/\(($0 as NSString).deletingLastPathComponent)" }
                              ?? AnalysisRunPlace.storage(project: project).runFolder(run.id))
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
        try checkProduct(path)
        // What would stop the read is said before a place is asked for; the
        // product is read only once there is one.
        let read: () async throws -> Data
        switch place(of: run) {
        case .storage(let project)?:
            guard let remote = projectSession.projects.remote else {
                throw Problem(.signInRequired, String(localized: "Sign in to read your CANFAR storage"), retry: false)
            }
            read = { try await remote.read("\(project)/\(path)") }
        case .mac(let folder)?:
            read = { try Data(contentsOf: folder.appendingPathComponent(path), options: .mappedIfSafe) }
        case nil:
            throw Problem(.refused, String(localized: "Open the run's project to save its products"), retry: false)
        }
        let name = (path as NSString).lastPathComponent
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: (name as NSString).pathExtension) ?? .data]
        panel.nameFieldStringValue = name
        guard await UIPresentations.shared.runModal(panel, "Save a Copy") == .OK, let url = panel.url else { return nil }
        let data = try await read()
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

    // MARK: - A product as a source (plan 66 piece 0)

    /// The spectra `run`'s product `key` holds, as its analysis names them —
    /// the one the run was for first; none for a table of values.
    func productSpectra(_ key: String, of run: AnalysisRun) -> [AnalysisDescriptor.ProductSpectrum] {
        analyses.runner.catalog[run.analysis]?.outputs.first { $0.name == key }?.spectra ?? []
    }

    /// `run`'s product at `path` as a file here: the project's own file, for
    /// a project on this Mac; read from storage, known by where it is there.
    func productFile(_ path: String, of run: AnalysisRun) async throws -> URL {
        try checkProduct(path)
        switch place(of: run) {
        case .mac(let folder)?:
            let url = folder.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw Problem(.notFound, String(localized: "\((path as NSString).lastPathComponent) is not in the project's folder on this Mac"), retry: false)
            }
            return url
        case .storage(let project)?:
            guard projectSession.projects.remote != nil else {
                throw Problem(.signInRequired, String(localized: "Sign in to read your CANFAR storage"), retry: false)
            }
            guard let url = await storageCopy("\(project)/\(path)") else {
                throw Problem(.notFound, String(localized: "\((path as NSString).lastPathComponent) could not be read from your CANFAR storage"))
            }
            return url
        case nil:
            throw Problem(.refused, String(localized: "Open the run's project to open its products"), retry: false)
        }
    }

    /// Where `run`'s product at `path` is, by the identity its file has here
    /// once read; nil when its project is not open.
    func productIdentity(_ path: String, of run: AnalysisRun) -> String? {
        guard AnalysisEnvelope.isProductPath(path) else { return nil }
        return switch place(of: run) {
        case .storage(let project)?: FileOrigins.storageIdentity("\(project)/\(path)")
        case .mac(let folder)?: FileOrigins.shared.identity(of: folder.appendingPathComponent(path))
        case nil: nil
        }
    }

    /// Opens `run`'s product at `path` as a source of the project open (plan
    /// 69 D5): its spectra, the project referring to it where it is; one in
    /// it already is shown, known by where it is, nothing read again. The
    /// person's Open as a Source, and `add_to_project`'s `run`: what it
    /// added, or nil when it was there.
    @discardableResult
    func openProduct(_ path: String, of run: AnalysisRun, by: MadeBy = .person) async throws -> SpecItem? {
        let workspace = projectSession.workspace
        if let identity = productIdentity(path, of: run), let open = workspace.item(identified: identity) {
            workspace.selectedID = open.id
            return nil
        }
        let url = try await productFile(path, of: run)
        do throws(AddToProjectRefusal) {
            return try await addToProject(SpecSourceFile(url: url), by: by)
        } catch {
            throw Problem(.refused, error.message, retry: false)
        }
    }
}

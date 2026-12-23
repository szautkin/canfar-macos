// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What deleting a run removes (plan 55 2.9.3c): its line in the runs
/// table, its folder — request, spectrum, result, record — and its
/// products, the recipe's and those exported from it. Said in full before
/// the person confirms.
struct AnalysisRunRemoval: Codable, Equatable, Sendable {
    let run: String
    /// `storage` or `mac`: the change's kind.
    let place: String
    /// From the person's home, or a path on this Mac.
    let folder: String
    let products: [String]

    /// "its folder (its request, spectrum, result and record) and its 2 products".
    var said: String {
        switch products.count {
        case 0: String(localized: "its folder (its request, spectrum, result and record)")
        case 1: String(localized: "its folder (its request, spectrum, result and record) and its product")
        default: String(localized: "its folder (its request, spectrum, result and record) and its \(products.count) products")
        }
    }
}

extension AppState {
    /// What deleting the open project's run `id` would remove.
    func removal(ofRun id: String) async throws -> AnalysisRunRemoval {
        guard let open = projectSession.projects.open, open.project.runs.contains(where: { $0.id == id }) else {
            throw Problem(.notFound, "No run \(id) in the open project", retry: false)
        }
        // Its folder is removed with all it holds: an id from the project's file must name one folder.
        guard !id.contains("/"), AnalysisEnvelope.isProductPath("products/\(id)") else {
            throw Problem(.refused, String(localized: "“\(id)” is not a run's id, so its files are not deleted"), retry: false)
        }
        let prefix = "\(id)_"
        switch open.entry.place {
        case .storage:
            let project = "\(StorageProjectPlace.folder)/\(open.entry.name)"
            // A list that could not be read is not a run without products: they would stay for good.
            guard let remote = projectSession.projects.remote else {
                throw Problem(.signInRequired, String(localized: "Sign in to read your CANFAR storage"), retry: false)
            }
            let items = try await remote.list("\(project)/products")
            let products = (items ?? []).filter { !$0.isFolder && $0.name.hasPrefix(prefix) }.map { "\(project)/products/\($0.name)" }
            return AnalysisRunRemoval(run: id, place: "storage", folder: AnalysisRunPlace.storage(project: project).runFolder(id),
                                      products: products.sorted())
        case .mac:
            let folder = URL(fileURLWithPath: projectSession.projects.location(of: open.entry)).deletingLastPathComponent()
            let names: [String]
            do {
                names = try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("products").path)
            } catch CocoaError.fileReadNoSuchFile {
                names = []
            }
            let products = names.filter { $0.hasPrefix(prefix) }.map { folder.appendingPathComponent("products/\($0)").path }
            return AnalysisRunRemoval(run: id, place: "mac", folder: AnalysisRunPlace.mac(folder: folder).runFolder(id),
                                      products: products.sorted())
        }
    }

    /// Deletes the open project's run `id`: its files, then its line —
    /// a file that cannot go stops it, the run still listed. Answers what
    /// was removed.
    @discardableResult
    func deleteAnalysisRun(_ id: String) async throws -> AnalysisRunRemoval {
        let removal = try await removal(ofRun: id)
        if removal.place == "storage" {
            guard let remote = projectSession.projects.remote else {
                throw Problem(.signInRequired, String(localized: "Sign in to read your CANFAR storage"), retry: false)
            }
            // Removing what is not there is nothing to do: a run whose folder never reached storage is
            // deleted all the same — "Not found" kept it listed, and nothing could take it out (QA 79, 79-P-8).
            for path in removal.products + [removal.folder] {
                try await remote.delete(path)
            }
        } else {
            let what = "the run \(id) and its products, on this Mac"
            do {
                for path in removal.products + [removal.folder] where FileManager.default.fileExists(atPath: path) {
                    try FileManager.default.removeItem(atPath: path)
                }
            } catch {
                ChangeLog.shared.failed("delete_analysis_run", what, because: error.localizedDescription)
                throw error
            }
            ChangeLog.shared.done("delete_analysis_run", what)
        }
        await projectSession.projects.forget(run: id)
        if analyses.inspector.shown?.id == id { analyses.inspector.clearShown() }
        return removal
    }

    /// The runs of `analysis` in the open project, each read whole: what
    /// Export All Runs writes.
    func analysisRuns(of analysis: String) async -> [AnalysisRun] {
        guard let open = projectSession.projects.open else { return [] }
        var runs: [AnalysisRun] = []
        // A failed run has no record to read.
        for entry in open.project.runs where entry.analysis == analysis && entry.failure == nil {
            if let run = await projectSession.projects.run(id: entry.id) { runs.append(run) }
        }
        return runs
    }

    /// The open project's runs of `analysis` as one table, into the
    /// project's `products/` or to Downloads; answers where.
    func exportAnalysisTable(_ request: AnalysisTableExportRequest) async throws -> String {
        guard let descriptor = analyses.runner.catalog[request.analysis] else {
            throw Problem(.notFound, "No analysis \(request.analysis)", retry: false)
        }
        let runs = await analysisRuns(of: request.analysis)
        guard !runs.isEmpty else { throw Problem(.notFound, String(localized: "No runs of it in the open project"), retry: false) }
        let format = AnalysisResultTable.Format(rawValue: request.format) ?? .ecsv
        let data = Data(AnalysisResultTable.runs(runs, descriptor, format: format).utf8)
        let name = "\(request.analysis)_runs.\(format.fileExtension)"
        switch request.to {
        case .project:
            guard let latest = runs.last else { throw Problem(.notFound, "No runs", retry: false) }
            return try await keepInProject(data, named: name, of: latest, tool: "export_analysis_table")
        case .mac:
            let url = DownloadsFolder.timestampedURL(stem: "\(request.analysis)_runs", ext: format.fileExtension)
            let what = "\(name), \(runs.count) runs, to \(url.lastPathComponent)"
            do {
                try data.write(to: url, options: .atomic)
                ChangeLog.shared.done("export_analysis_table", what)
                ResultDestination.shared.kept(url, area: .spectra)
            } catch {
                ChangeLog.shared.failed("export_analysis_table", what, because: error.localizedDescription)
                throw error
            }
            return url.path
        }
    }
}

/// Export All Runs (plan 55 2.9.3c): one analysis's runs side by side.
struct AnalysisTableExportRequest: Codable, Sendable, Equatable {
    let analysis: String
    let format: String
    let to: AnalysisExportRequest.Destination
    /// Where it is written, `storage` or `mac`: the change's kind.
    let place: String
}

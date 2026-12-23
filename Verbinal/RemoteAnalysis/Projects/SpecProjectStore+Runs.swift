// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// The open project's runs (plan 55 2.3): kept, read back and taken out.
extension SpecProjectStore {
    /// Keeps `run` in the open project: its record, `runs/<id>/run.json`,
    /// beside `project.json`, and its line in the runs table. Nothing is
    /// written over — each run has its own folder.
    func keep(_ run: AnalysisRun) async throws {
        guard let current = open else { return }
        let entry = SpecProject.Run(run)
        let place = try place(current.entry.place)
        let data = try run.data()
        try await changes.run("save_analysis_run", "the run \(run.id) of \(run.analysis) in the project “\(current.entry.name)”") {
            try await place.writeFile(data, entry.record, of: current.entry.name)
        }
        guard open?.entry == current.entry, let latest = open?.project else { return }
        var project = latest
        project.runs.removeAll { $0.id == entry.id }
        project.runs.append(entry)
        await save(project)
    }

    /// Keeps a run that failed in the open project's runs table, marked
    /// (plan 59 2.6): no record, as nothing came back.
    func keep(failed entry: SpecProject.Run) async {
        guard var project = open?.project else { return }
        project.runs.removeAll { $0.id == entry.id }
        project.runs.append(entry)
        await save(project)
    }

    /// Takes run `id` out of the open project's runs table (plan 55
    /// 2.9.3c); its files are removed by whoever deletes it.
    func forget(run id: String) async {
        guard var project = open?.project, project.runs.contains(where: { $0.id == id }) else { return }
        project.runs.removeAll { $0.id == id }
        await save(project)
    }

    /// The open project's latest run with `key`, read from its record.
    func run(forCacheKey key: String) async -> AnalysisRun? {
        guard let current = open, let entry = current.project.runs.last(where: { $0.cacheKey == key }),
              let place = try? place(current.entry.place),
              let data = try? await place.readFile(entry.record, of: current.entry.name) else { return nil }
        return try? AnalysisRun.decoded(from: data)
    }

    /// The open project's run `id`, read from its record.
    func run(id: String) async -> AnalysisRun? {
        guard let current = open, let entry = current.project.runs.first(where: { $0.id == id }),
              let place = try? place(current.entry.place),
              let data = try? await place.readFile(entry.record, of: current.entry.name) else { return nil }
        return try? AnalysisRun.decoded(from: data)
    }

    /// Writes a file into the open project's folder: a product brought back
    /// from a run on CANFAR for a project on this Mac.
    func writeFile(_ data: Data, _ path: String) async throws {
        guard let current = open else { throw Problem(.refused, String(localized: "No project is open to keep it in"), retry: false) }
        try await place(current.entry.place).writeFile(data, path, of: current.entry.name)
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What Show Code shows, and `get_analysis_code` answers (plan 55 2.9.2):
/// the recipe as it runs, with the package's other files; and for a run,
/// its record, what started it, and the run as Python. Read-only: Verbinal's
/// recipe is changed by no one (D19) — the Python is the person's copy.
struct AnalysisCode: Equatable, Sendable {
    let analysis: String
    let title: String
    let version: String
    /// Verbinal's package, as the app has it now.
    let package: String
    /// Its folder in the person's home: `.verbinal/analysis/1.0.0`.
    let packageFolder: String
    /// The manifest's SHA-256: what each run checks the files against.
    let manifest: String
    /// The recipe first, then the package's other files by path.
    let files: [File]
    let run: Run?

    struct File: Equatable, Sendable, Identifiable {
        /// In the package: `verbinal_analysis/recipes/spec_fit_line_profile.py`.
        let path: String
        let sha256: String
        let text: String
        var id: String { path }
    }

    struct Run: Equatable, Sendable {
        let id: String
        /// Where its record is, as the person reads it.
        let recordAt: String
        /// `run.json`, as the project keeps it.
        let record: String
        /// The code sent to the session, which started it.
        let started: String
        /// The run as Python (D20).
        let python: String?
        /// Its folder in the person's storage, from their home; nil when
        /// it is not kept there.
        let folder: String?
        /// What it ran with: Python's version and each package's.
        let environment: [String: String]
    }

    var recipe: File? { files.first { $0.path == Self.recipePath(of: analysis) } }

    private static func recipePath(of analysis: String) -> String { "\(AnalysisPackage.name)/recipes/\(analysis).py" }

    /// The code of `descriptor` from `package`, and of `run` when there is
    /// one, kept in `project` (nil: in none).
    static func make(_ descriptor: AnalysisDescriptor, package: AnalysisPackage, run: AnalysisRun?,
                     project: SpecProjectStore.Entry?) -> AnalysisCode {
        let recipePath = recipePath(of: descriptor.id)
        let paths = [recipePath] + package.files.keys.filter { $0 != recipePath && !$0.hasSuffix("/") }.sorted()
        let files = paths.compactMap { path -> File? in
            guard let sha = package.files[path] else { return nil }
            let url = package.folder.appendingPathComponent(String(path.dropFirst(AnalysisPackage.name.count + 1)))
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            return File(path: path, sha256: sha, text: text)
        }
        return AnalysisCode(analysis: descriptor.id, title: descriptor.title, version: descriptor.version,
                            package: package.version, packageFolder: package.root, manifest: package.manifestHash,
                            files: files, run: run.map { Self.run($0, descriptor, package: package, project: project) })
    }

    private static func run(_ run: AnalysisRun, _ descriptor: AnalysisDescriptor, package: AnalysisPackage,
                            project: SpecProjectStore.Entry?) -> Run {
        // The package it ran with, which may be older than the app's.
        let ranWith = run.envelope.env[AnalysisPackage.name].map { "\(AnalysisPackage.home)/\($0)" } ?? package.root
        let record = (try? run.data()).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let recordAt: String
        let workdir: String
        let input: AnalysisPython.Input
        var folder: String?
        switch project?.place {
        case .storage?:
            let projectFolder = "\(StorageProjectPlace.folder)/\(project?.name ?? "")"
            workdir = projectFolder
            let kept = AnalysisRunFolder(workdir: projectFolder, runID: run.id)
            folder = kept.home(kept.run)
            recordAt = String(localized: "In your CANFAR storage, \(projectFolder)/runs/\(run.id)/run.json")
            input = .kept(project: projectFolder)
        case .mac?:
            workdir = AnalysisRunFolder.scratchWorkdir(of: run.id)
            recordAt = String(localized: "On this Mac, in the project “\(project?.name ?? "")”, runs/\(run.id)/run.json")
            input = .notKept
        case nil:
            workdir = AnalysisRunFolder.scratchWorkdir(of: run.id)
            recordAt = String(localized: "Not kept: no project was open")
            input = .notKept
        }
        let place = AnalysisRunFolder(workdir: workdir, runID: run.id)
        let started = AnalysisRunRequest.stub(package: ranWith, request: place.home(place.request))
        return Run(id: run.id, recordAt: recordAt, record: record, started: started,
                   python: AnalysisPython.script(descriptor, run: run, package: ranWith, input: input),
                   folder: folder, environment: run.envelope.env)
    }
}

extension AppState {
    /// The code of `analysis`, and of its run `runID` in the open project
    /// (or `run` given whole); nil for an analysis that is not a CANFAR
    /// recipe, or in a build without the package.
    func analysisCode(_ analysis: String, run given: AnalysisRun? = nil, runID: String? = nil) async -> AnalysisCode? {
        guard let descriptor = analyses.runner.catalog[analysis], descriptor.engine.kind == .canfar,
              let package = AnalysisPackage.bundled() else { return nil }
        let projects = projectSession.projects
        var run = given
        if run == nil, let runID { run = await projects.run(id: runID) }
        let kept = run.flatMap { found in projects.open?.project.runs.contains { $0.id == found.id } == true ? projects.open?.entry : nil }
        return AnalysisCode.make(descriptor, package: package, run: run, project: kept)
    }
}

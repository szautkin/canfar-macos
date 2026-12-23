// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// `get_analysis_code` (plan 55 2.9.2): Show Code's pages for an assistant —
/// the recipe as it runs, any file of Verbinal's package, and for a run its
/// record, what started it and the run as Python.
struct GetAnalysisCodeTool: JSONReadTool {
    struct Args: Decodable, Sendable {
        let analysis: String
        var run: String?
        var file: String?
    }

    struct Output: Encodable, Sendable {
        let analysis: String
        let title: String
        let version: String
        let package: String
        let packageFolder: String
        /// Whether `packageFolder` is in the person's storage now; nil when
        /// storage could not be asked. It is put there at the first CANFAR
        /// analysis, or by verify_compute_env.
        let inStorage: Bool?
        let manifestSHA256: String
        /// The file asked for, else the recipe.
        let file: File
        /// Every file of the package, the recipe first.
        let files: [String]
        let run: Run?
        let note: String

        struct File: Encodable, Sendable {
            let path: String
            let sha256: String
            let text: String
        }

        struct Run: Encodable, Sendable {
            let id: String
            let recordAt: String
            let folder: String?
            let started: String
            let python: String?
            let environment: [String: String]
        }
    }

    let definition = AIToolDefinition.withStaticSchema(
        name: "get_analysis_code",
        description: "The code of a CANFAR analysis, as Show Code shows it in Remote Analysis. Without `run`: its recipe, the file of Verbinal's package that runs (`~/.verbinal/analysis/<version>/verbinal_analysis/recipes/<id>.py`), with its SHA-256 and the list of the package's other files (`file` reads one); `inStorage` says whether the package is in the person's storage yet. With `run` (an id from list_analysis_runs, in the open project): where its record is, the code sent to the session that started it, the versions it ran with, and `python` — a script calling the recipe's function on the run's own spectrum with its values and seed, which gives the run's numbers. The recipe is read-only: an edited copy in the person's home is deployed again at the next run; the Python is a copy to change, which set_compute_snippet can put in Remote Compute's editor. open_ui \"Analysis Code\" shows the sheet to the person. Read-only.",
        schema: #"""
        {
          "type": "object",
          "required": ["analysis"],
          "properties": {
            "analysis": { "type": "string", "minLength": 1, "description": "A CANFAR analysis's id (list_analyses)." },
            "run": { "type": "string", "minLength": 1, "description": "A run of it in the open project (list_analysis_runs)." },
            "file": { "type": "string", "minLength": 1, "description": "A file of the package, as `files` lists it; the recipe when not given." }
          },
          "additionalProperties": false
        }
        """#)
    let read: @Sendable (Args) async throws -> Output
    func handle(_ args: Args, context: AIToolContext) async throws -> Output { try await read(args) }
}

extension AppState {
    func analysisCodeAnswer(_ args: GetAnalysisCodeTool.Args) async throws -> GetAnalysisCodeTool.Output {
        guard let descriptor = analyses.runner.catalog[args.analysis] else {
            throw ToolFailureReason.invalidArgument("No analysis \(args.analysis): list_analyses lists them.")
        }
        guard descriptor.engine.kind == .canfar else {
            throw ToolFailureReason.invalidArgument("\(args.analysis) runs on this Mac: its code is Verbinal's own, in Swift.")
        }
        if let runID = args.run {
            guard projectSession.projects.open != nil else {
                throw ToolFailureReason.notOpen("No project is open: a run is read from the open one (list_projects).")
            }
            guard let entry = projectSession.projects.open?.project.runs.first(where: { $0.id == runID && $0.analysis == args.analysis }) else {
                throw ToolFailureReason.invalidArgument("No run \(runID) of \(args.analysis) in the open project: list_analysis_runs lists them.")
            }
            guard entry.failure == nil else {
                throw ToolFailureReason.invalidArgument("The run \(runID) failed and has no record: ask without `run` for the recipe.")
            }
        }
        guard let code = await analysisCode(args.analysis, runID: args.run) else {
            throw ToolFailureReason.backendError("This build has no analysis package.")
        }
        let path = args.file ?? code.recipe?.path ?? ""
        guard let file = code.files.first(where: { $0.path == path }) else {
            throw ToolFailureReason.invalidArgument("No file \(path) in the package: `files` lists them.")
        }
        let run = code.run.map {
            GetAnalysisCodeTool.Output.Run(id: $0.id, recordAt: $0.recordAt, folder: $0.folder, started: $0.started,
                                           python: $0.python, environment: $0.environment)
        }
        let inStorage = await storageFolderExists(code.packageFolder)
        return .init(analysis: code.analysis, title: code.title, version: code.version, package: code.package,
                     packageFolder: code.packageFolder, inStorage: inStorage, manifestSHA256: code.manifest,
                     file: .init(path: file.path, sha256: file.sha256, text: file.text),
                     files: code.files.map(\.path), run: run,
                     note: (run == nil
                         ? "The recipe as it runs. With `run`, the run's request and its code as Python."
                         : "`python` gives the run's numbers; it reads the run's own input when the project is in storage.")
                         + (inStorage == false
                             ? " The package is not in the person's storage yet: it is put there at the first CANFAR analysis, or by verify_compute_env; until then show_storage_folder has nothing to show."
                             : ""))
    }
}

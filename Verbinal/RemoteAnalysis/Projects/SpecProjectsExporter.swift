// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Remote Analysis's projects as Export All writes them (plan 85 D6): each
/// on this Mac, its whole folder — `project.json`, its runs and their
/// products — in `mac/`; each in the person's CANFAR storage, its
/// `project.json` as this Mac last read it, in `storage/`: its runs and
/// products stay in their storage. Nothing is read over the network.
@MainActor
struct SpecProjectsExporter: ExportableModule {
    let store: SpecProjectStore
    let moduleID = "projects"
    var displayName: String { String(localized: "Remote Analysis projects") }

    func export(options: ExportOptions) async throws -> ExportModuleOutput {
        var output = ExportModuleOutput()
        var lines: [String] = []
        let here = await macProjects()
        for name in here {
            output.folders["mac/\(name)"] = URL(fileURLWithPath: store.macPlace.location(name)).deletingLastPathComponent()
            lines.append(Self.line(name, try? await store.macPlace.read(name), at: "on this Mac — `mac/\(name)/`, with its runs"))
        }
        let stored = storageProjects()
        for (name, data) in stored {
            output.jsonFiles["storage/\(name)/\(SpecProjectFile.fileName)"] = data
            lines.append(Self.line(name, data, at: "in your CANFAR storage — `storage/\(name)/project.json`; its runs stay there"))
        }
        output.itemCounts["projects"] = here.count + stored.count
        output.markdownFiles["projects.md"] = "# Remote Analysis projects\n\n"
            + (lines.isEmpty ? "_None yet._\n" : lines.joined())
        if !stored.isEmpty {
            output.note = "Projects in your CANFAR storage: their project.json as this Mac last read it; their runs and products stay in your storage"
        }
        return output
    }

    func countLabel() async -> String {
        ExportCounts.projects(await macProjects().count + storageProjects().count)
    }

    private func macProjects() async -> [String] { (try? await store.macPlace.projects()) ?? [] }

    /// The projects in storage this Mac keeps a copy of, by name, oldest name first.
    private func storageProjects() -> [(String, Data)] {
        let prefix = SpecProjectPlace.storage.rawValue + "/"
        return store.device.cached.filter { $0.key.hasPrefix(prefix) }
            .map { (String($0.key.dropFirst(prefix.count)), $0.value.data) }
            .sorted { $0.0 < $1.0 }
    }

    /// A project's line: its title, how many sources and runs, and where it is.
    static func line(_ name: String, _ data: Data?, at place: String) -> String {
        guard let data, let project = try? SpecProjectFile(data: data).project else { return "- **\(name)**, \(place)\n" }
        return "- **\(project.title)** — \(project.sources.count) sources, \(project.runs.count) runs; \(place)\n"
    }
}

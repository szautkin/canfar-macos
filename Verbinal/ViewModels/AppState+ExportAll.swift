// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import Foundation
import VerbinalKit

/// Everything that is the person's, as File ▸ Export All… offers it (the
/// person, QA 83; plan 85 D6): the storage sync's collections of their work
/// (`StorageKindCatalog.work`), in its order, with Remote Analysis's projects
/// after Research. It knew Research and Search only. Research and Search keep
/// their own exporters; every other collection writes its items as the sync
/// writes them.
enum ExportAll {
    /// The modules, by id, in the order the person reads them.
    static let ids = ["research", "projects", "marks", "bookmarks", "workflows", "search", "guides",
                      "computeHistory", "jobHistory", "userImages", "recentLaunches", "portalDefaults"]

    /// The module that holds the sync's collection `id`; nil for the one left out: the results are files,
    /// in Downloads and in the person's storage already.
    static func module(of collection: String) -> String? {
        switch collection {
        case "savedQueries", "recentSearches": "search"
        case "results": nil
        default: ids.contains(collection) ? collection : nil
        }
    }

    /// A module, its name in the sheet, and its count: known at once, or read as the sheet opens.
    struct Entry {
        let module: ExportableModule
        let name: String
        let label: String?
        let count: (@MainActor () async -> String)?
    }
}

extension AppState {
    /// Export All's rows: every module, each chosen.
    func exportAllSelections() -> [ExportDialogView.ModuleSelection] {
        exportModules(ExportAll.ids).map {
            ExportDialogView.ModuleSelection(moduleID: $0.module.moduleID, displayName: $0.name,
                                             itemCountLabel: $0.label ?? "…", module: $0.module, isEnabled: true,
                                             count: $0.count)
        }
    }

    /// The modules `ids` name, in Export All's order.
    func exportModules(_ ids: [String]) -> [ExportAll.Entry] {
        let work = Dictionary(workCollections(username: username).map { ($0.kind.id, $0.kind) },
                              uniquingKeysWith: { first, _ in first })
        return ExportAll.ids.filter(ids.contains).compactMap { id -> ExportAll.Entry? in
            switch id {
            case "research":
                let research = researchModel
                return ExportAll.Entry(
                    module: ResearchExporter(observationStore: research.observationStore, noteStore: research.noteStore),
                    name: StorageSettingsTab.title(id),
                    label: ResearchExporter.itemCountLabel(observations: research.observationStore.observations.count,
                                                           notes: research.noteStore.notes.count),
                    count: nil)
            case "search":
                let saved = searchModel.savedQueryStore, recent = searchModel.recentSearchStore
                return ExportAll.Entry(
                    module: SearchExporter(savedQueryStore: saved, recentSearchStore: recent),
                    name: String(localized: "Saved and recent searches"),
                    label: String(localized: "\(saved.queries.count) saved, \(recent.searches.count) recent"),
                    count: nil)
            case "projects":
                let exporter = SpecProjectsExporter(store: projectSession.projects)
                return ExportAll.Entry(module: exporter, name: exporter.displayName, label: nil,
                                       count: { await exporter.countLabel() })
            default:
                guard let kind = work[id] else { return nil }
                // The defaults are the signed-in account's.
                let exporter = WorkCollectionExporter(kind: kind, note: id == "portalDefaults" && username.isEmpty
                    ? "Signed out when exported: the launch defaults are your account's, kept for when you sign in" : nil)
                return ExportAll.Entry(module: exporter, name: exporter.displayName, label: nil,
                                       count: { await exporter.countLabel() })
            }
        }
    }

    /// Export All as an assistant asks it (`export_research_bundle`): the modules `ids` → a bundle in
    /// Downloads, and its zip in the person's storage when asked.
    func runExport(_ ids: [String], includeFileCopies: Bool, uploadToVOSpace: Bool) async throws {
        let service = ExportService()
        let modules = exportModules(ids).map(\.module)
        guard let bundleURL = await service.exportAll(to: DownloadsFolder.url, modules: modules,
                                                      options: ExportOptions(includeFileCopies: includeFileCopies)) else {
            throw ProposalApplyError.backendError(service.export.problem?.message ?? "export failed")
        }
        if uploadToVOSpace {
            guard !username.isEmpty else { throw ProposalApplyError.backendError("Sign in to CADC before uploading to VOSpace") }
            _ = try await service.uploadBundleToVOSpace(
                bundleURL: bundleURL, vospace: VOSpaceBrowserService(network: network, endpoints: liveEndpoints),
                username: username)
        }
    }
}
#endif

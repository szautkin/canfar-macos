// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// One collection of the person's work as Export All writes it (plan 85
/// D6): each item as the sync writes it, in `items/`, and a list of them by
/// what each is. The kind gives its items; this knows no area.
@MainActor
struct WorkCollectionExporter: ExportableModule {
    let kind: any StorageKind
    /// What the bundle's README says of it beside its count.
    var note: String?

    var moduleID: String { kind.id }
    var displayName: String { StorageSettingsTab.title(kind.id) }

    func export(options: ExportOptions) async throws -> ExportModuleOutput {
        var output = ExportModuleOutput()
        let exported = await kind.exported() ?? ExportedItems()
        for (name, data) in exported.files { output.jsonFiles["items/\(name)"] = data }
        output.markdownFiles["\(moduleID).md"] = Self.list(displayName, exported.titles)
        output.itemCounts["items"] = exported.files.count
        output.note = note
        return output
    }

    /// How many items it has now, as the sheet shows it.
    func countLabel() async -> String {
        ExportCounts.items(await kind.exported()?.files.count ?? 0)
    }

    /// The items by what each is, in the order a person reads names.
    static func list(_ name: String, _ titles: [String]) -> String {
        var md = "# \(name)\n\n"
        md += titles.isEmpty ? "_None yet._\n"
            : titles.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { "- \($0)\n" }.joined()
        md += "\nEach file in `items/` is one item, as Verbinal writes it to `.verbinal/` in your CANFAR storage "
        md += "when you keep this collection there (Settings ▸ Storage).\n"
        return md
    }
}

/// The counts Export Data shows beside each collection.
enum ExportCounts {
    static func items(_ count: Int) -> String { String(localized: "\(count) items") }
    static func projects(_ count: Int) -> String { String(localized: "\(count) projects") }
}

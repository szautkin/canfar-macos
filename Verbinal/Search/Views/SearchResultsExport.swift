// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit
#if os(macOS)
import AppKit
#endif

/// The results table's Export menu: writes the file, then saves it where the
/// person says or sends it to their storage. The temporary file does not
/// outlast either.
@MainActor
struct SearchResultsExport {
    let resultsModel: SearchResultsModel

    /// The whole query, as CADC writes it.
    func fullQuery(_ format: String, ext: String) async throws -> URL {
        guard let url = resultsModel.exportURL(format: format) else {
            throw ResultExportService.ExportError.noURL
        }
        let session = ResultExportService.makeExportSession()
        defer { session.invalidateAndCancel() }
        return try await ResultExportService.exportServerSide(url: url, ext: ext, session: session)
    }

    /// The rows as the table filters and sorts them.
    func filtered(_ format: ClientExporter.Format) throws -> URL {
        try ResultExportService.exportClientSide(rows: resultsModel.fullFilteredSortedResults,
                                                 columns: resultsModel.columns, format: format)
    }

    #if os(macOS)
    /// The export, in the person's storage — Verbinal-Exports, as the
    /// assistant's goes (plan 36 2.11); where it went shows on the activity bar.
    func toStorage(username: String, network: NetworkClient, endpoints: LiveEndpoints,
                   _ write: () async throws -> URL) async throws {
        let task = TaskRegistry.shared.begin(.storage, String(localized: "Export search results to storage"))
        do {
            let written = try await write()
            // Gone already when it was renamed for the upload.
            defer { try? FileManager.default.removeItem(at: written) }
            let file = try ResultUpload.stamped(written, stem: "verbinal-results")
            defer { try? FileManager.default.removeItem(at: file) }
            let vospace = VOSpaceBrowserService(network: network, endpoints: endpoints)
            task.succeed(try await ResultUpload(vospace: vospace, username: username).upload(file))
        } catch {
            task.fail(error.localizedDescription)
            throw error
        }
    }

    /// The person's export lands where the save panel says; an assistant's is
    /// recorded where it is applied (plan 23 C).
    func save(_ file: URL, as filename: String) async throws {
        // Gone already when it was moved to where the person said.
        defer { try? FileManager.default.removeItem(at: file) }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = filename
        panel.canCreateDirectories = true
        panel.title = String(localized: "Save Results")
        panel.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first

        let response = await UIPresentations.shared.runModal(panel, "Save Results")
        guard response == .OK, let saveURL = panel.url else { return }
        do {
            try FileHelper.moveReplacing(from: file, to: saveURL)
            ChangeLog.shared.done("export_search_results", "search results to \(saveURL.lastPathComponent)")
        } catch {
            ChangeLog.shared.failed("export_search_results", "search results to \(saveURL.lastPathComponent)",
                                    because: error.localizedDescription)
            throw error
        }
    }
    #endif
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// A Research record's file for a tool, by name, else its main file — the
/// one rule `open_spectrum` and the FITS tools share (plan 61 T4).
extension AppState {
    /// Runs `body` on a Research record's file — the one named `name`, any
    /// of its files on this Mac, else its main file — read as Verbinal may
    /// read it. The one rule for `open_spectrum` and the FITS tools: a
    /// record whose only files were fetched by name opened in Spec Viewer
    /// and was `observationNotFound` to get_fits_header (QA, 2026-11-12).
    nonisolated static func withRecordFile<T>(_ obs: DownloadedObservation, named name: String?,
                                              _ body: (URL) throws -> T) throws -> T {
        if let name {
            guard let file = obs.keptFile(named: name) else { throw ToolFailureReason.unknownTarget(noSuchFile(name, in: obs)) }
            let read = file.isMain ? try obs.withReadableFile(body) : try file.local.withReadable(body)
            guard let read else { throw ToolFailureReason.observationNotFound(id: obs.id.uuidString, localPath: file.localPath) }
            return read
        }
        try requireMainFile(obs)
        guard let read = try obs.withReadableFile(body) else {
            throw ToolFailureReason.observationNotFound(id: obs.id.uuidString, localPath: obs.localPath)
        }
        return read
    }

    /// Asked for a record's main file: refused, naming the files it has,
    /// when it keeps none on this Mac but files fetched by name.
    nonisolated static func requireMainFile(_ obs: DownloadedObservation) throws {
        guard !obs.hasMainFile else { return }
        let names = obs.openableFiles.map(\.name)
        guard !names.isEmpty else { throw ToolFailureReason.observationNotFound(id: obs.id.uuidString, localPath: obs.localPath) }
        throw ToolFailureReason.invalidArgument("The record keeps no main file on this Mac; its files here are \(names.joined(separator: ", ")) — name one with `file`.")
    }

    /// No file of that name on this Mac, said with the files the record has.
    nonisolated static func noSuchFile(_ name: String, in obs: DownloadedObservation) -> String {
        let names = obs.openableFiles.map(\.name)
        return "The record keeps no file “\(name)” on this Mac. It has: \(names.isEmpty ? "none" : names.joined(separator: ", ")). download_observation `file` fetches one."
    }

    nonisolated static let fileNeedsRecord = "`file` names one of a Research record's files: give downloaded_observation_id with it"

    /// A Research record's file for a viewer to keep reading: `name`, else its
    /// main file — the rule above, for `open_spectrum`, `open_fits_file` and
    /// `open_cube` alike. open_cube answered observationNotFound for a JCMT
    /// record list_downloaded_observations had just given: it keeps no main
    /// file, only files fetched by name (handout 75).
    nonisolated static func recordFileURL(_ record: DownloadedObservation, file name: String?) throws -> URL {
        guard let name else {
            try requireMainFile(record)
            return try mainFileURL(of: record)
        }
        guard let file = record.keptFile(named: name) else { throw ToolFailureReason.unknownTarget(noSuchFile(name, in: record)) }
        guard let url = record.readableURL(of: file) else {
            throw ToolFailureReason.observationNotFound(id: record.id.uuidString, localPath: file.localPath)
        }
        return url
    }

    /// Where the record's main file is: through its bookmark first, else at its
    /// path. No access is left open — whoever reads it opens its own. A missing
    /// sandbox path alone is not "file gone" (2026-08-28 re-test).
    nonisolated private static func mainFileURL(of obs: DownloadedObservation) throws -> URL {
        let bookmarked = obs.withReadableFile { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        if let url = bookmarked.flatMap({ $0 }) ?? obs.resolvedReadableURL { return url }
        throw ToolFailureReason.observationNotFound(id: obs.id.uuidString, localPath: obs.localPath)
    }

    /// The FITS file at `url`, parsed, as the record's.
    nonisolated static func parsed(_ url: URL, of obs: DownloadedObservation) throws -> ResolvedFITS {
        do {
            return ResolvedFITS(observationID: obs.observationID, file: try FITSParser.parse(url: url))
        } catch {
            throw ToolFailureReason.backendError("FITS parse: \(error.localizedDescription)")
        }
    }
}

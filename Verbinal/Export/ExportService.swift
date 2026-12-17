// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os.log
import VerbinalKit
#if os(macOS)
import AppKit
#endif

/// Orchestrates exporting one or more modules into a timestamped bundle folder.
/// Writes Claude-friendly structure: `manifest.json` + `README.md` at the root,
/// one subdirectory per module.
///
/// Module concrete types (`ResearchExporter`, `SearchExporter`) live in their
/// respective feature modules — `ExportService` only sees the `ExportableModule`
/// protocol, so this file never needs editing when new exporters are added.
@Observable
@MainActor
final class ExportService {
    /// Where a bundle written is told, for assistants (plan 96 tier 4).
    private let happenings: Observers<AppHappening>

    init(happenings: Observers<AppHappening> = AppHappenings.shared) {
        self.happenings = happenings
    }
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "ExportService")

    /// An export: under way, written (its bundle), or why not (plan 38).
    private(set) var export: Phase<URL> = .idle

    /// Export all supplied modules into a new timestamped folder inside `destination`.
    /// Returns the URL of the created bundle folder, or `nil` on failure.
    func exportAll(
        to destination: URL,
        modules: [ExportableModule],
        options: ExportOptions = ExportOptions()
    ) async -> URL? {
        let attempt = export.begin()

        // A bundle of that second there already is kept: this one is a new folder (plan 95 G2, P7).
        let bundleURL = DownloadsFolder.unused(destination.appendingPathComponent(Self.bundleName(), isDirectory: true))
        // Recorded as a change, whoever exports (plan 23 C).
        let started = Date()
        let what = "\(modules.map(\.displayName).joined(separator: ", ")) to \(bundleURL.lastPathComponent)"

        do {
            try FileManager.default.createDirectory(at: bundleURL, withIntermediateDirectories: true)

            var manifestModules: [ExportManifest.Module] = []
            var copyFailures: [String] = []

            for module in modules {
                let output = try await module.export(options: options)
                let moduleDir = bundleURL.appendingPathComponent(module.moduleID, isDirectory: true)
                try FileManager.default.createDirectory(at: moduleDir, withIntermediateDirectories: true)

                var files: [String] = []

                // Sort by filename for deterministic, reproducible output. A name with
                // folders in it is written into them (`items/…`, plan 85 D6).
                for (filename, data) in output.jsonFiles.sorted(by: { $0.key < $1.key }) {
                    let fileURL = moduleDir.appendingPathComponent(filename)
                    try Self.makeFolder(of: fileURL)
                    try data.write(to: fileURL, options: .atomic)
                    files.append(Self.listed(filename, in: module.moduleID))
                }

                for (filename, text) in output.markdownFiles.sorted(by: { $0.key < $1.key }) {
                    let fileURL = moduleDir.appendingPathComponent(filename)
                    try Self.makeFolder(of: fileURL)
                    try text.write(to: fileURL, atomically: true, encoding: .utf8)
                    files.append(Self.listed(filename, in: module.moduleID))
                }

                for (path, folder) in output.folders.sorted(by: { $0.key < $1.key }) {
                    let destination = moduleDir.appendingPathComponent(path, isDirectory: true)
                    try Self.makeFolder(of: destination)
                    try FileManager.default.copyItem(at: folder, to: destination)
                    files.append(Self.listed(path + "/", in: module.moduleID))
                }

                if options.includeFileCopies && !output.attachedFiles.isEmpty {
                    let filesDir = moduleDir.appendingPathComponent("files", isDirectory: true)
                    try FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)
                    var copied = 0
                    for src in output.attachedFiles {
                        let dest = filesDir.appendingPathComponent(src.lastPathComponent)
                        do {
                            try FileManager.default.copyItem(at: src, to: dest)
                            copied += 1
                        } catch {
                            copyFailures.append(src.lastPathComponent)
                            Self.logger.error("export: failed to copy \(src.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
                        }
                    }
                    // Only claim a files/ directory in the manifest if something
                    // actually landed there.
                    if copied > 0 {
                        files.append("\(module.moduleID)/files/")
                    }
                }

                manifestModules.append(
                    ExportManifest.Module(
                        id: module.moduleID,
                        displayName: module.displayName,
                        files: Array(Set(files)).sorted(),
                        itemCounts: output.itemCounts,
                        note: output.note
                    )
                )
            }

            // A file-copy export that lists files/ but silently dropped files
            // is a false success — fail loudly and discard the partial bundle
            // so what ships is always trustworthy.
            if !copyFailures.isEmpty {
                let names = copyFailures.prefix(5).joined(separator: ", ")
                let suffix = copyFailures.count > 5 ? ", …" : ""
                let message = "Export incomplete: \(copyFailures.count) attached file\(copyFailures.count == 1 ? "" : "s") could not be copied (\(names)\(suffix)). Re-export, or disable file copies."
                export.finish(attempt, with: .failure(Problem(.other, message)))
                try? FileManager.default.removeItem(at: bundleURL)
                ChangeLog.shared.failed("export_research_bundle", what, because: message, since: started)
                return nil
            }

            // Write manifest.json — Claude hints derived from the actual files written.
            let allFiles = manifestModules.flatMap(\.files)
            let manifest = ExportManifest(
                exportVersion: "1.0",
                appName: "Verbinal",
                appVersion: Self.appVersion(),
                exportedAt: Date(),
                hostName: ProcessInfo.processInfo.hostName,
                modules: manifestModules,
                claudeHints: ExportManifest.ClaudeHints(
                    primaryContext: allFiles.first(where: { $0.hasSuffix(".md") }),
                    metadataSchema: allFiles.first(where: { $0.hasSuffix(".json") }),
                    readMeFirst: "README.md"
                )
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let manifestData = try encoder.encode(manifest)
            try manifestData.write(
                to: bundleURL.appendingPathComponent("manifest.json"),
                options: .atomic
            )

            // Write README.md
            let readme = Self.renderReadme(manifest: manifest)
            try readme.write(
                to: bundleURL.appendingPathComponent("README.md"),
                atomically: true,
                encoding: .utf8
            )

            export.finish(attempt, with: .success(bundleURL))
            Self.logger.log("Export completed: \(bundleURL.path, privacy: .public)")
            ChangeLog.shared.done("export_research_bundle", what, since: started)
            happenings.notify(.exportFinished(bundle: bundleURL.lastPathComponent, modules: modules.count))
            return bundleURL

        } catch {
            export.finish(attempt, with: .failure(error))
            Self.logger.error("Export failed: \(error.localizedDescription, privacy: .public)")
            ChangeLog.shared.failed("export_research_bundle", what, because: error.localizedDescription, since: started)
            try? FileManager.default.removeItem(at: bundleURL)
            return nil
        }
    }

    // MARK: - VOSpace upload

    #if os(macOS)
    /// Zip the bundle folder and upload it to VOSpace at `Verbinal-Exports/<name>.zip`,
    /// as every result goes there (`ResultUpload`). Returns the remote path on success.
    func uploadBundleToVOSpace(
        bundleURL: URL,
        vospace: VOSpaceBrowserService,
        username: String
    ) async throws -> String {
        let zipURL = try Self.zipFolder(at: bundleURL)
        defer { try? FileManager.default.removeItem(at: zipURL) }
        let remotePath = try await ResultUpload(vospace: vospace, username: username).upload(zipURL)
        Self.logger.log("Uploaded bundle to VOSpace: \(remotePath, privacy: .public)")
        return remotePath
    }

    /// Zip a folder into a temporary file using NSFileCoordinator's built-in upload format.
    /// This avoids shelling out to /usr/bin/zip and works under the app sandbox.
    static func zipFolder(at url: URL) throws -> URL {
        let coordinator = NSFileCoordinator()
        var coordinatorError: NSError?
        var resultURL: URL?
        var copyError: Error?

        coordinator.coordinate(
            readingItemAt: url,
            options: [.forUploading],
            error: &coordinatorError
        ) { tempZipURL in
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(url.lastPathComponent).zip")
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.copyItem(at: tempZipURL, to: dest)
                resultURL = dest
            } catch {
                copyError = error
            }
        }

        if let coordinatorError { throw coordinatorError }
        if let copyError { throw copyError }
        guard let resultURL else {
            throw NSError(
                domain: "ExportService",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Failed to create zip archive"]
            )
        }
        return resultURL
    }
    #endif

    // MARK: - Helpers

    private static func makeFolder(of url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    /// `path` as the manifest lists it: a file, or the first folder it is in
    /// — a collection's items are its `items/`, not each of hundreds.
    static func listed(_ path: String, in module: String) -> String {
        guard let slash = path.firstIndex(of: "/") else { return "\(module)/\(path)" }
        return "\(module)/\(path[...slash])"
    }

    static func bundleName(at date: Date = Date()) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return "Verbinal-Export-\(f.string(from: date))"
    }

    private static func appVersion() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        return "\(version) (\(build))"
    }

    private static func renderReadme(manifest: ExportManifest) -> String {
        let dateF = DateFormatter()
        dateF.dateStyle = .long
        dateF.timeStyle = .medium
        let dateStr = dateF.string(from: manifest.exportedAt)

        var md = "# Verbinal Export — \(dateStr)\n\n"
        md += "This bundle was exported from Verbinal v\(manifest.appVersion) on `\(manifest.hostName)`.\n"
        md += "It is structured for consumption by Claude, other LLMs, and human collaborators.\n\n"

        md += "## Contents\n\n"
        for module in manifest.modules {
            let counts = module.itemCounts
                .sorted { $0.key < $1.key }
                .map { "\($0.value) \($0.key)" }
                .joined(separator: ", ")
            md += "- **\(module.displayName)** (`\(module.id)/`) — \(counts.isEmpty ? "no items" : counts)"
            md += module.note.map { ". \($0)\n" } ?? "\n"
        }
        md += "\n"

        md += "## For Claude / LLM ingestion\n\n"
        if let primary = manifest.claudeHints.primaryContext {
            md += "1. Start with `manifest.json` to understand the bundle shape.\n"
            md += "2. Read `\(primary)` for human-readable per-item content.\n"
            if let schema = manifest.claudeHints.metadataSchema {
                md += "3. Cross-reference with `\(schema)` for full metadata.\n\n"
            } else {
                md += "\n"
            }
        }

        md += "### Suggested prompts\n\n"
        md += "- *\"Summarize the data in this export, grouped by module.\"*\n"
        md += "- *\"Which items stand out as needing further investigation?\"*\n"
        md += "- *\"List everything tagged `calibration` across all modules.\"*\n\n"

        md += "## Privacy note\n\n"
        md += "This bundle excludes all authentication tokens, Keychain entries, session state, "
        md += "and cached credentials. Only user-authored data and public CADC metadata are exported.\n"

        return md
    }
}

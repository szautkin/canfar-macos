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
    private let changes: ChangeLog

    init(happenings: Observers<AppHappening> = AppHappenings.shared, changes: ChangeLog = .shared) {
        self.happenings = happenings
        self.changes = changes
    }
    private nonisolated static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "ExportService")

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

        // True once this call has made the bundle: only then is it this call's to remove.
        var made = false
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: bundleURL, withIntermediateDirectories: false)
            made = true

            var manifestModules: [ExportManifest.Module] = []
            var copyFailures: [String] = []

            for module in modules {
                let output = try await module.export(options: options)
                // Off the main actor: copies of downloaded files and project folders take as long as they are large.
                let written = try await Self.write(output, moduleID: module.moduleID,
                                                   includeFileCopies: options.includeFileCopies, into: bundleURL)
                copyFailures += written.copyFailures

                manifestModules.append(
                    ExportManifest.Module(
                        id: module.moduleID,
                        displayName: module.displayName,
                        files: written.files,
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
                await Self.discard(bundleURL)
                changes.failed("export_research_bundle", what, because: message, since: started)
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
            let manifestData = try ExportEncoding.jsonEncoder().encode(manifest)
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
            changes.done("export_research_bundle", what, since: started)
            happenings.notify(.exportFinished(bundle: bundleURL.lastPathComponent, modules: modules.count))
            return bundleURL

        } catch {
            export.finish(attempt, with: .failure(error))
            Self.logger.error("Export failed: \(error.localizedDescription, privacy: .public)")
            changes.failed("export_research_bundle", what, because: error.localizedDescription, since: started)
            if made { await Self.discard(bundleURL) }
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
        let zipURL = try await Self.zipped(bundleURL)
        defer { try? FileManager.default.removeItem(at: zipURL.deletingLastPathComponent()) }
        let remotePath = try await ResultUpload(vospace: vospace, username: username).upload(zipURL)
        Self.logger.log("Uploaded bundle to VOSpace: \(remotePath, privacy: .public)")
        return remotePath
    }

    private nonisolated static func zipped(_ url: URL) async throws -> URL {
        try zipFolder(at: url)
    }

    /// Zip a folder into a temporary file, in a folder of its own, using NSFileCoordinator's built-in upload format.
    /// This avoids shelling out to /usr/bin/zip and works under the app sandbox.
    nonisolated static func zipFolder(at url: URL) throws -> URL {
        // Two uploads of bundles of one name must not share a file.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var zipped = false
        defer { if !zipped { try? FileManager.default.removeItem(at: folder) } }

        let coordinator = NSFileCoordinator()
        var coordinatorError: NSError?
        var resultURL: URL?
        var copyError: Error?

        coordinator.coordinate(
            readingItemAt: url,
            options: [.forUploading],
            error: &coordinatorError
        ) { tempZipURL in
            let dest = folder.appendingPathComponent("\(url.lastPathComponent).zip")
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
        zipped = true
        return resultURL
    }
    #endif

    // MARK: - Helpers

    /// One module's files, written into its folder of the bundle: what the manifest
    /// lists, and the names of the attached files that could not be copied.
    private nonisolated static func write(
        _ output: ExportModuleOutput, moduleID: String, includeFileCopies: Bool, into bundleURL: URL
    ) async throws -> (files: [String], copyFailures: [String]) {
        let moduleDir = try inside(moduleID, of: bundleURL)
        try FileManager.default.createDirectory(at: moduleDir, withIntermediateDirectories: true)

        var files: [String] = []
        var copyFailures: [String] = []

        // Sort by filename for deterministic, reproducible output. A name with
        // folders in it is written into them (`items/…`, plan 85 D6).
        for (filename, data) in output.jsonFiles.sorted(by: { $0.key < $1.key }) {
            let fileURL = try inside(filename, of: moduleDir)
            try makeFolder(of: fileURL)
            try data.write(to: fileURL, options: .atomic)
            files.append(listed(filename, in: moduleID))
        }

        for (filename, text) in output.markdownFiles.sorted(by: { $0.key < $1.key }) {
            let fileURL = try inside(filename, of: moduleDir)
            try makeFolder(of: fileURL)
            try text.write(to: fileURL, atomically: true, encoding: .utf8)
            files.append(listed(filename, in: moduleID))
        }

        for (path, folder) in output.folders.sorted(by: { $0.key < $1.key }) {
            let destination = try inside(path, of: moduleDir)
            try makeFolder(of: destination)
            try FileManager.default.copyItem(at: folder, to: destination)
            files.append(listed(path + "/", in: moduleID))
        }

        if includeFileCopies && !output.attachedFiles.isEmpty {
            let filesDir = moduleDir.appendingPathComponent("files", isDirectory: true)
            try FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)
            var copied = Set<String>()
            for src in output.attachedFiles where !copied.contains(src.standardizedFileURL.path) {
                // Two observations' files can share a name: the second is numbered.
                let dest = DownloadsFolder.unused(filesDir.appendingPathComponent(src.lastPathComponent))
                // A file outside Verbinal's folders opens only through its bookmark's scope.
                let scoped = src.startAccessingSecurityScopedResource()
                defer { if scoped { src.stopAccessingSecurityScopedResource() } }
                do {
                    try FileManager.default.copyItem(at: src, to: dest)
                    copied.insert(src.standardizedFileURL.path)
                } catch {
                    copyFailures.append(src.lastPathComponent)
                    logger.error("export: failed to copy \(src.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
                }
            }
            // Only claim a files/ directory in the manifest if something
            // actually landed there.
            if !copied.isEmpty {
                files.append("\(moduleID)/files/")
            }
        }

        return (Array(Set(files)).sorted(), copyFailures)
    }

    private nonisolated static func discard(_ bundleURL: URL) async {
        try? FileManager.default.removeItem(at: bundleURL)
    }

    /// `path` under `folder`. Names come from stored and synced items: one that
    /// would leave the folder is refused.
    private nonisolated static func inside(_ path: String, of folder: URL) throws -> URL {
        guard !path.isEmpty, !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else {
            throw CocoaError(.fileWriteInvalidFileName, userInfo: [NSFilePathErrorKey: path])
        }
        return folder.appendingPathComponent(path)
    }

    private nonisolated static func makeFolder(of url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    /// `path` as the manifest lists it: a file, or the first folder it is in
    /// — a collection's items are its `items/`, not each of hundreds.
    nonisolated static func listed(_ path: String, in module: String) -> String {
        guard let slash = path.firstIndex(of: "/") else { return "\(module)/\(path)" }
        return "\(module)/\(path[...slash])"
    }

    private static let bundleStamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    private static let readmeDate: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .long
        f.timeStyle = .medium
        return f
    }()

    static func bundleName(at date: Date = Date()) -> String {
        "Verbinal-Export-\(bundleStamp.string(from: date))"
    }

    private static func appVersion() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        return "\(version) (\(build))"
    }

    private static func renderReadme(manifest: ExportManifest) -> String {
        let dateStr = readmeDate.string(from: manifest.exportedAt)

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
        var steps = ["Start with `manifest.json` to understand the bundle shape."]
        if let primary = manifest.claudeHints.primaryContext {
            steps.append("Read `\(primary)` for human-readable per-item content.")
        }
        if let schema = manifest.claudeHints.metadataSchema {
            steps.append("Cross-reference with `\(schema)` for full metadata.")
        }
        md += steps.enumerated().map { "\($0.offset + 1). \($0.element)\n" }.joined() + "\n"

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

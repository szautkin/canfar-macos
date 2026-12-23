// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CryptoKit
import Foundation
import VerbinalKit

/// Verbinal's analysis package (`verbinal_analysis`, plan 55 2.2) as the
/// app ships it, and the manifest it is checked against once deployed:
/// every file's SHA-256, by its path in the version's folder. Made from the
/// bundle each time, so it can never drift from the files.
struct AnalysisPackage: Sendable, Equatable {
    static let name = "verbinal_analysis"
    static let manifestName = "manifest.json"
    /// Where every version is deployed in the person's home.
    static let home = ".verbinal/analysis"

    /// The bundled package folder.
    let folder: URL
    let version: String
    /// "verbinal_analysis/runner.py" → its SHA-256, for every file shipped.
    let files: [String: String]
    /// `manifest.json` as uploaded, byte for byte: the package hashes it too.
    let manifest: Data

    /// The version's folder in the person's home: `.verbinal/analysis/1.0.0`.
    var root: String { "\(Self.home)/\(version)" }
    /// The manifest's SHA-256, the package's identity in a run's provenance.
    var manifestHash: String { Self.hash(manifest) }

    /// The package the app bundles; nil in a build without it.
    static func bundled(in bundle: Bundle = .main) -> AnalysisPackage? {
        bundle.url(forResource: name, withExtension: nil).flatMap { try? AnalysisPackage(folder: $0) }
    }

    init(folder: URL) throws {
        self.folder = folder
        var files: [String: String] = [:]
        for relative in try Self.paths(in: folder) {
            files["\(Self.name)/\(relative)"] = Self.hash(try Data(contentsOf: folder.appendingPathComponent(relative)))
        }
        let initFile = try String(contentsOf: folder.appendingPathComponent("__init__.py"), encoding: .utf8)
        guard let version = Self.version(in: initFile) else { throw CocoaError(.fileReadCorruptFile) }
        self.version = version
        self.files = files
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        manifest = try encoder.encode(Manifest(format: 1, version: version, files: files))
    }

    struct Manifest: Codable, Equatable {
        let format: Int
        let version: String
        let files: [String: String]
    }

    /// "1.0.0": a version's folder name, nothing else.
    static func isVersion(_ name: String) -> Bool {
        name.range(of: #"^[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil
    }

    /// `__version__ = "1.0.0"` in the package's `__init__.py`.
    static func version(in initFile: String) -> String? {
        let pattern = #"(?m)^__version__\s*=\s*["']([0-9]+\.[0-9]+\.[0-9]+)["']"#
        guard let match = initFile.range(of: pattern, options: .regularExpression) else { return nil }
        return initFile[match].split(whereSeparator: { $0 == "\"" || $0 == "'" }).dropFirst().first.map(String.init)
    }

    /// Every file under `folder`, relative, but what Python writes beside
    /// them — the same rule the package's own check follows.
    static func paths(in folder: URL) throws -> [String] {
        // Links resolved: the walk names files by where they are, and each is cut by the folder's own length.
        let folder = folder.resolvingSymlinksInPath()
        let base = folder.standardizedFileURL.path
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return [] }
        var paths: [String] = []
        for case let url as URL in walk {
            if url.lastPathComponent == "__pycache__" {
                walk.skipDescendants()
                continue
            }
            guard (try url.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true,
                  url.pathExtension != "pyc" else { continue }
            paths.append(String(url.standardizedFileURL.path.dropFirst(base.count + 1)))
        }
        return paths.sorted()
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// Puts the package in the person's home once per version, and again when
/// it reports itself changed. The manifest goes last, so a deploy cut short
/// leaves an old or no manifest, which the package refuses — never a half
/// package passing for a whole one.
@MainActor
final class AnalysisDeployer {
    private let files: any ComputeFiles
    private let package: AnalysisPackage
    private let changes: ChangeLog
    /// The folders of the person's home, for the versions kept there.
    private let listing: (any ComputeFolderListing)?
    /// Whose home holds this manifest, as read or written this app run.
    private var deployed: Set<String> = []
    /// The upload under way for each, which a second run waits for rather than writing over it.
    private var deploying: [String: Task<Void, any Error>] = [:]

    init(files: any ComputeFiles, package: AnalysisPackage, listing: (any ComputeFolderListing)? = nil,
         changes: ChangeLog = .shared) {
        self.files = files
        self.package = package
        self.listing = listing
        self.changes = changes
    }

    /// Its folder in the person's home: `.verbinal/analysis/1.0.0`.
    var folder: String { package.root }

    /// What the person's home holds of Verbinal's package (plan 55 2.9.4).
    struct Survey: Equatable, Sendable {
        enum Here: String, Equatable, Sendable {
            /// This Verbinal's own, by its manifest.
            case deployed
            /// Another copy at its version: the next run deploys this one again.
            case different
            /// None yet: the first run deploys it.
            case none
        }

        let here: Here
        /// Other versions kept there, oldest first: left by earlier Verbinals.
        let others: [String]
    }

    /// Reads the manifest in the person's home, and lists the versions there.
    func survey(_ user: String) async throws -> Survey {
        let remote = try await files.readFile(username: user, path: "\(package.root)/\(AnalysisPackage.manifestName)",
                                              maxBytes: 1 << 20)
        let here: Survey.Here = remote == nil ? .none : (remote == package.manifest ? .deployed : .different)
        if here == .deployed { deployed.insert(user) } else { deployed.remove(user) }
        let names = try await listing?.folderNames(username: user, path: AnalysisPackage.home) ?? []
        let others = names.filter { $0 != package.version && AnalysisPackage.isVersion($0) }
            .sorted { $0.compare($1, options: .numeric) == .orderedAscending }
        return Survey(here: here, others: others)
    }

    /// Removes `version` of the package from the person's home. This
    /// Verbinal's own is deployed again at the next run.
    func remove(_ user: String, version: String) async throws {
        guard AnalysisPackage.isVersion(version) else { throw CocoaError(.fileNoSuchFile) }
        try await files.removeFolder(username: user, path: "\(AnalysisPackage.home)/\(version)")
        if version == package.version { deployed.remove(user) }
    }

    var version: String { package.version }
    var manifestHash: String { package.manifestHash }

    /// Deploys unless the person's home has this very manifest.
    func ensureDeployed(_ user: String) async throws {
        guard !deployed.contains(user) else { return }
        let remote = try await files.readFile(username: user, path: "\(package.root)/\(AnalysisPackage.manifestName)",
                                              maxBytes: 1 << 20)
        if remote == package.manifest {
            deployed.insert(user)
            return
        }
        try await once(user) { try await self.deploy(user) }
    }

    /// Deploys again: the package found a file changed, missing or extra. The
    /// folder goes first: writing over it leaves an extra file, refused again.
    func redeploy(_ user: String) async throws {
        deployed.remove(user)
        try await once(user) {
            try await self.files.removeFolder(username: user, path: self.package.root)
            try await self.deploy(user)
        }
    }

    private func once(_ user: String, _ upload: @escaping @MainActor () async throws -> Void) async throws {
        if let under = deploying[user] { return try await under.value }
        let task = Task { try await upload() }
        deploying[user] = task
        defer { deploying[user] = nil }
        try await task.value
    }

    private func deploy(_ user: String) async throws {
        try await changes.run("upload_analysis_package", "Verbinal's analysis package \(package.version) to \(package.root)") {
            let folders = Set(package.files.keys.map { ($0 as NSString).deletingLastPathComponent })
            for folder in folders.sorted() {
                try await files.ensureFolder(username: user, path: "\(package.root)/\(folder)")
            }
            for path in package.files.keys.sorted() {
                let local = package.folder.appendingPathComponent(String(path.dropFirst(AnalysisPackage.name.count + 1)))
                try await files.uploadFile(username: user, remotePath: "\(package.root)/\(path)", fileURL: local)
            }
            let manifest = FileManager.default.temporaryDirectory
                .appendingPathComponent("verbinal-analysis-manifest-\(UUID().uuidString).json")
            try package.manifest.write(to: manifest)
            defer { try? FileManager.default.removeItem(at: manifest) }
            try await files.uploadFile(username: user, remotePath: "\(package.root)/\(AnalysisPackage.manifestName)",
                                       fileURL: manifest)
        }
        deployed.insert(user)
    }
}

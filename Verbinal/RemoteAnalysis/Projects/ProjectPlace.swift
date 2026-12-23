// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os
import VerbinalKit

/// Where a project's folder is (plan 55 tier 1.3: the place is a strategy):
/// the person's CANFAR storage, or this Mac. The store neither knows nor
/// cares which.
protocol ProjectPlace: Sendable {
    var kind: SpecProjectPlace { get }
    /// The projects' folder names.
    func projects() async throws -> [String]
    /// `project.json` of `project`; nil when there is none.
    func read(_ project: String) async throws -> Data?
    func write(_ data: Data, _ project: String) async throws
    /// Where `project.json` of `project` is, as the person reads it.
    func location(_ project: String) -> String
    /// A file of `project`'s folder by its path in it (`runs/<id>/run.json`);
    /// nil when it is not there.
    func readFile(_ path: String, of project: String) async throws -> Data?
    /// Writes a file into `project`'s folder, making its folders first.
    func writeFile(_ data: Data, _ path: String, of project: String) async throws
    /// Removes `project`'s folder: its file and its runs (plan 67: Delete Project…).
    func remove(_ project: String) async throws
}

/// Names from a tool's arguments or a project's own records stay inside the
/// project's folder: an empty or `..` project name removed every project.
private enum ProjectPath {
    static func folder(_ project: String) throws -> String {
        guard isName(project), !project.contains("/") else { throw CocoaError(.fileWriteInvalidFileName) }
        return project
    }

    /// `path` in a project's folder, by its parts.
    static func file(_ path: String) throws -> String {
        guard path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ isName(String($0)) }) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        return path
    }

    private static func isName(_ part: String) -> Bool { !["", ".", ".."].contains(part) && !part.contains("\0") }
}

/// Where a project is kept, as the person reads it.
enum SpecProjectPlace: String, Codable, Sendable, Equatable {
    case storage
    case mac

    var said: String {
        switch self {
        case .storage: String(localized: "CANFAR storage")
        case .mac: String(localized: "This Mac")
        }
    }
}

/// Projects on this Mac: Application Support's `Verbinal/Spec Projects/`.
struct MacProjectPlace: ProjectPlace {
    let root: URL
    var kind: SpecProjectPlace { .mac }

    static let folder = "Spec Projects"
    static var standard: MacProjectPlace {
        MacProjectPlace(root: AppSupport.directory.appendingPathComponent("Verbinal").appendingPathComponent(folder))
    }

    private func folder(_ project: String) throws -> URL {
        root.appendingPathComponent(try ProjectPath.folder(project), isDirectory: true)
    }

    private func file(_ project: String) -> URL {
        root.appendingPathComponent(project, isDirectory: true).appendingPathComponent(SpecProjectFile.fileName)
    }

    /// The file at `url`; nil when there is none. Read at once, never asked first: it can go between.
    private func contents(of url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
    }

    func projects() async throws -> [String] {
        let folders: [URL]
        do {
            folders = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        } catch {
            Logger(subsystem: "com.codebg.Verbinal", category: "SpecProjects")
                .error("This Mac's projects cannot be listed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
        return folders.filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent(SpecProjectFile.fileName).path) }
            .map(\.lastPathComponent).sorted()
    }

    func read(_ project: String) async throws -> Data? {
        try contents(of: folder(project).appendingPathComponent(SpecProjectFile.fileName))
    }

    func location(_ project: String) -> String { file(project).path }

    func write(_ data: Data, _ project: String) async throws {
        let url = try folder(project).appendingPathComponent(SpecProjectFile.fileName)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    func remove(_ project: String) async throws {
        try FileManager.default.removeItem(at: folder(project))
    }

    func readFile(_ path: String, of project: String) async throws -> Data? {
        try contents(of: folder(project).appendingPathComponent(try ProjectPath.file(path)))
    }

    func writeFile(_ data: Data, _ path: String, of project: String) async throws {
        let url = try folder(project).appendingPathComponent(try ProjectPath.file(path))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

/// Projects in the person's CANFAR storage: `Verbinal-Analysis/<name>/`
/// at the top of their home (D3), through the storage sync's remote — one
/// owner of the wire.
struct StorageProjectPlace: ProjectPlace {
    let remote: any StorageRemote
    var kind: SpecProjectPlace { .storage }

    static let folder = "Verbinal-Analysis"

    static func path(_ project: String) -> String { "\(folder)/\(project)/\(SpecProjectFile.fileName)" }

    func projects() async throws -> [String] {
        guard let items = try await remote.list(Self.folder) else { return [] }
        return items.filter(\.isFolder).map(\.name).sorted()
    }

    private func path(_ path: String, in project: String) throws -> String {
        "\(Self.folder)/\(try ProjectPath.folder(project))/\(try ProjectPath.file(path))"
    }

    func read(_ project: String) async throws -> Data? {
        try await remote.readIfThere(try path(SpecProjectFile.fileName, in: project))
    }

    func write(_ data: Data, _ project: String) async throws {
        try await remote.write(data, to: try path(SpecProjectFile.fileName, in: project))
    }

    func location(_ project: String) -> String { Self.path(project) }

    func readFile(_ path: String, of project: String) async throws -> Data? {
        try await remote.readIfThere(try self.path(path, in: project))
    }

    func writeFile(_ data: Data, _ path: String, of project: String) async throws {
        try await remote.write(data, to: try self.path(path, in: project))
    }

    func remove(_ project: String) async throws {
        try await remote.delete("\(Self.folder)/\(try ProjectPath.folder(project))")
    }
}

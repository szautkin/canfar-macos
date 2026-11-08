// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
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
}

/// A place a project can be removed from: this Mac, once the project is
/// in the person's storage too (plan 55: the old copy of a move).
protocol LocalProjectPlace: ProjectPlace {
    func remove(_ project: String) async throws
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
struct MacProjectPlace: LocalProjectPlace {
    let root: URL
    var kind: SpecProjectPlace { .mac }

    static let folder = "Spec Projects"
    static var standard: MacProjectPlace {
        MacProjectPlace(root: AppSupport.directory.appendingPathComponent("Verbinal").appendingPathComponent(folder))
    }

    private func file(_ project: String) -> URL {
        root.appendingPathComponent(project, isDirectory: true).appendingPathComponent(SpecProjectFile.fileName)
    }

    func projects() async throws -> [String] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        return folders.filter { FileManager.default.fileExists(atPath: $0.appendingPathComponent(SpecProjectFile.fileName).path) }
            .map(\.lastPathComponent).sorted()
    }

    func read(_ project: String) async throws -> Data? {
        let url = file(project)
        return FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : nil
    }

    func location(_ project: String) -> String { file(project).path }

    func write(_ data: Data, _ project: String) async throws {
        let url = file(project)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    func remove(_ project: String) async throws {
        try FileManager.default.removeItem(at: root.appendingPathComponent(project, isDirectory: true))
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

    func read(_ project: String) async throws -> Data? {
        guard let items = try await remote.list("\(Self.folder)/\(project)"),
              items.contains(where: { $0.name == SpecProjectFile.fileName }) else { return nil }
        return try await remote.read(Self.path(project))
    }

    func write(_ data: Data, _ project: String) async throws {
        try await remote.write(data, to: Self.path(project))
    }

    func location(_ project: String) -> String { Self.path(project) }
}

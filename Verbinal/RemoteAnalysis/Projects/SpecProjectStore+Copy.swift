// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// A project's files besides its `project.json` — its runs' folders and its
/// products — copied with it, and looked for before its Mac copy goes. A copy
/// to storage wrote only `project.json`; removing the Mac copy then removed
/// two products that were nowhere else (QA 79, 79-P-7).
extension SpecProjectStore {
    /// The files of the project `name` on this Mac besides its `project.json`,
    /// by their paths in its folder (`runs/<id>/run.json`, `products/<file>`).
    func macFiles(of name: String) -> [String] {
        let file = URL(fileURLWithPath: macPlace.location(name))
        let folder = file.deletingLastPathComponent().standardizedFileURL
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                                                          options: [.skipsHiddenFiles]) else { return [] }
        var paths: [String] = []
        for case let url as URL in walker where (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            let path = String(url.standardizedFileURL.path.dropFirst(folder.path.count + 1))
            if path != file.lastPathComponent { paths.append(path) }
        }
        return paths.sorted()
    }

    /// Copies `files` of the project `name` on this Mac into `to` in storage.
    func copyFiles(_ files: [String], of name: String, to stored: String, in storage: any ProjectPlace) async throws {
        for path in files {
            guard let data = try await macPlace.readFile(path, of: name) else { continue }
            try await storage.writeFile(data, path, of: stored)
        }
    }

    /// The files of the Mac copy `name` that storage's `stored` does not hold;
    /// nil when storage cannot be asked.
    func notInStorage(_ name: String, as stored: String) async -> [String]? {
        guard let remote else { return nil }
        var listed: [String: Set<String>] = [:]
        var missing: [String] = []
        for path in macFiles(of: name) {
            let parent = (path as NSString).deletingLastPathComponent
            if listed[parent] == nil {
                let folder = "\(StorageProjectPlace.folder)/\(stored)" + (parent.isEmpty ? "" : "/\(parent)")
                do {
                    listed[parent] = Set((try await remote.list(folder) ?? []).filter { !$0.isFolder }.map(\.name))
                } catch {
                    return nil
                }
            }
            if listed[parent]?.contains((path as NSString).lastPathComponent) != true { missing.append(path) }
        }
        return missing
    }

    /// Why the Mac copy `name` cannot go yet: files only it has, or storage
    /// that could not be asked. Nil when every file is in storage too.
    func keptOnlyHere(_ name: String, as stored: String) async -> String? {
        guard let missing = await notInStorage(name, as: stored) else {
            return String(localized: "Your storage could not be read to check that it holds every file of “\(name)”. Nothing was removed.")
        }
        guard let first = missing.first else { return nil }
        return String(localized: "Files of “\(name)” on this Mac are not in your storage (\(missing.count), such as \(first)): removing this copy would remove them. Nothing was removed.")
    }
}

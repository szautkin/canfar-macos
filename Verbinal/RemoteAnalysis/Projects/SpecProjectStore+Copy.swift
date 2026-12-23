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
        // The folder by its real path, and each file's relative to it, as the walk says them: a
        // symlinked place (/var, a moved folder) gave two spellings, and a cut at the wrong place.
        let folder = file.deletingLastPathComponent().resolvingSymlinksInPath()
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey],
                                                          options: [.skipsHiddenFiles, .producesRelativePathURLs]) else { return [] }
        var paths: [String] = []
        for case let url as URL in walker where (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            if url.relativePath != file.lastPathComponent { paths.append(url.relativePath) }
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

    // MARK: - From this Mac to storage

    /// The open project can be copied to the person's storage: it is on
    /// this Mac, they have storage, and it has no project of that name.
    var canCopyToStorage: Bool {
        guard let open, open.entry.place == .mac, storage == .available else { return false }
        return storageHasName == nil
    }

    /// The project in storage under the open one's name, as kept: why it cannot be copied there.
    var storageHasName: String? {
        guard let open, open.entry.place == .mac else { return nil }
        return entries.first { $0.place == .storage && $0.name == Self.keptName(open.entry.name) }?.name
    }

    func findMacCopy() async {
        guard let open, open.entry.place == .storage else { macCopyOfOpen = nil; return }
        for entry in entries where entry.place == .mac && Self.keptName(entry.name) == Self.keptName(open.entry.name) {
            if await isCopy(entry.name, of: open.project) { macCopyOfOpen = entry; return }
        }
        macCopyOfOpen = nil
    }

    /// Whether the project `name` on this Mac is `stored`: made at the
    /// same moment (a file keeps it to the second).
    func isCopy(_ name: String, of stored: SpecProject) async -> Bool {
        guard let data = try? await macPlace.read(name), let file = try? SpecProjectFile(data: data) else { return false }
        return abs(file.project.created.timeIntervalSince(stored.created)) < 1
    }

    /// Copies the project `name` on this Mac to the person's storage — as
    /// `shown`, when it is open — and opens it from there if it was open.
    /// One named before names were kept as storage takes them goes under
    /// its kept name: "NGC 6720 North" as "NGC_6720_North".
    /// The Mac's copy stays until the person removes it (plan 55: moving is
    /// the person's confirmed, reversible action).
    func copyToStorage(_ name: String, as shown: SpecProject? = nil) async throws {
        let from = Entry(name: name, place: .mac), to = Entry(name: Self.keptName(name), place: .storage)
        let storagePlace = try place(.storage)
        await refresh()
        guard entries.contains(from) else { throw Problem(.notFound, String(localized: "No project “\(name)” on this Mac"), retry: false) }
        if let why = Self.problem(with: name) { throw Problem(.refused, why, retry: false) }
        guard !entries.contains(to) else {
            throw Problem(.refused, String(localized: "Your storage has a project “\(to.name)” already"), retry: false)
        }
        var project: SpecProject
        if let shown {
            project = shown
        } else {
            guard let data = try await macPlace.read(name) else { throw Problem(.notFound, String(localized: "No project “\(name)” on this Mac"), retry: false) }
            project = try SpecProjectFile(data: data).project
        }
        let file = SpecProjectFile(project: project, rev: 1, device: device.device)
        let files = macFiles(of: name)
        try await changes.run("copy_project_to_storage",
                              "the project “\(name)” and its \(files.count) run and product files to your CANFAR storage at \(storagePlace.location(to.name))") {
            // Its runs' folders and products first, project.json last: a copy cut short is no project there (79-P-7).
            try await self.copyFiles(files, of: name, to: to.name, in: storagePlace)
            try await storagePlace.write(try file.data(), to.name)
        }
        cache(file, to, unsent: false)
        if open?.entry == from {
            open = Open(entry: to, project: project, rev: 1, base: project)
            status = .saved(Date())
        }
        await refresh()
    }

    /// Removes the project `name` from this Mac — only when storage has it
    /// too, the same project (made at the same moment), and it is not the
    /// one open from this Mac.
    func removeFromMac(_ name: String) async throws {
        let entry = Entry(name: name, place: .mac)
        await refresh()
        guard entries.contains(entry) else { throw Problem(.notFound, String(localized: "No project “\(name)” on this Mac"), retry: false) }
        guard let stored = entries.first(where: { $0.place == .storage && Self.keptName($0.name) == Self.keptName(name) }) else {
            throw Problem(.refused, String(localized: "“\(name)” is only on this Mac: copy it to your storage first"), retry: false)
        }
        let theirs: SpecProject
        if let open, open.entry == stored {
            theirs = open.project
        } else {
            guard let data = try await place(.storage).read(stored.name) else {
                throw Problem(.refused, String(localized: "“\(name)” is only on this Mac: copy it to your storage first"), retry: false)
            }
            theirs = try SpecProjectFile(data: data).project
        }
        guard await isCopy(name, of: theirs) else {
            throw Problem(.refused, String(localized: "“\(name)” on this Mac is not a copy of “\(stored.name)” in your storage: they were made apart. Nothing was removed."), retry: false)
        }
        guard open?.entry != entry else { throw Problem(.refused, String(localized: "“\(name)” is open from this Mac: close it first"), retry: false) }
        if let why = await keptOnlyHere(name, as: stored.name) { throw Problem(.refused, why, retry: false) }
        try await changes.run("remove_project_from_mac", "the project “\(name)” on this Mac") {
            try await macPlace.remove(name)
        }
        await refresh()
    }
}

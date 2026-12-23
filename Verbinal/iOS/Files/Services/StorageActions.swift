// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import os

/// What Your Storage does to the person's files (plan 48 F2): download one,
/// keep one on this device, delete, make a folder, upload (F3). Each change
/// goes through the storage client, which logs it as the Mac's do.
@Observable
@MainActor
final class StorageActions {
    /// Downloads and uploads under way, by storage path: how far, 0 to 1.
    private(set) var downloads: [String: Double] = [:]
    private(set) var uploads: [String: Double] = [:]
    var problem: String?

    let storage: VOSpaceBrowserService
    let username: String
    let library: DeviceLibrary

    init(storage: VOSpaceBrowserService, username: String, library: DeviceLibrary) {
        self.storage = storage
        self.username = username
        self.library = library
    }

    /// Downloads a storage file into this device's cache, with progress —
    /// for a file's page and for Your Storage alike.
    nonisolated static func download(_ file: FileRef, storage: VOSpaceBrowserService, username: String,
                                     into files: DeviceFiles,
                                     onProgress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard case .storage(let path) = file.place else { throw CocoaError(.fileNoSuchFile) }
        let (temporary, _) = try await storage.downloadFile(
            username: username, path: path, expectedTotal: file.size ?? 0,
            onProgress: { done, total in
                guard total > 0 else { return }
                onProgress(min(Double(done) / Double(total), 1))
            })
        // The download's own folder, empty once the file is moved; the file too if it is not.
        defer { VOSpaceBrowserService.discard(temporary) }
        return try files.cache.store(temporary, as: file)
    }

    /// How many items a folder holds, for the question before deleting it.
    func count(in folder: String) async -> Int? {
        try? await storage.listNodes(username: username, path: folder).count
    }

    /// Downloads `file` to this device, and with `keep` keeps it there.
    func download(_ file: FileRef, keep: Bool) async {
        guard case .storage(let path) = file.place, downloads[path] == nil else { return }
        let files = library.store
        downloads[path] = 0
        defer { downloads[path] = nil }
        do {
            let url: URL
            // Off the main thread: finding a copy reads every kept file.
            if let local = await Task.detached(priority: .userInitiated, operation: { files.localCopy(of: file) }).value {
                url = local
            } else {
                url = try await Self.download(file, storage: storage, username: username, into: files) { fraction in
                    // Forward only: these arrive in no set order.
                    Task { @MainActor in if let was = self.downloads[path] { self.downloads[path] = max(was, fraction) } }
                }
            }
            if keep {
                try await Task.detached(priority: .userInitiated) {
                    if let local = files.file(at: url), local.kind != .kept { try files.keep(local) }
                }.value
            }
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
        await library.reload()
    }

    /// Deletes a file, or a folder and all it holds, from storage.
    func delete(_ node: VOSpaceNode) async -> Bool {
        let gone = OSAllocatedUnfairLock(initialState: [String]())
        do {
            _ = try await storage.deleteNode(username: username, path: node.path, recursive: node.isContainer,
                                             onProgress: { _, path in gone.withLock { $0.append(path) } })
            problem = nil
            await library.forgetStorage(under: [node.path])
            return true
        } catch {
            problem = error.localizedDescription
            // A folder's deletion can stop part way: what went is no longer in storage.
            await library.forgetStorage(under: gone.withLock { $0 })
            return false
        }
    }

    func createFolder(_ name: String, in parent: String) async -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard FilesRules.isValidName(name) else { return false }
        do {
            try await storage.createFolder(username: username, parentPath: parent, folderName: name)
            problem = nil
            return true
        } catch {
            problem = error.localizedDescription
            return false
        }
    }

    /// Uploads a file the person picked on this device into `folder`.
    func upload(_ url: URL, to folder: String) async -> Bool {
        let remote = folder.isEmpty ? url.lastPathComponent : folder + "/" + url.lastPathComponent
        guard uploads[remote] == nil else { return false }
        uploads[remote] = 0
        defer { uploads[remote] = nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            try await storage.uploadFile(username: username, remotePath: remote, fileURL: url, onProgress: { done, total in
                guard total > 0 else { return }
                let fraction = min(Double(done) / Double(total), 1)
                Task { @MainActor in if let was = self.uploads[remote] { self.uploads[remote] = max(was, fraction) } }
            })
            problem = nil
            return true
        } catch {
            problem = error.localizedDescription
            return false
        }
    }
}

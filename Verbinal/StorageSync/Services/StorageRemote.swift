// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

// Held in part by plan 97's oracle O7 (SyncAttributionOracleTests): read docs/oracles.md before changing it.

import Foundation
import os
import VerbinalKit

/// An item of a folder in VOSpace, as a listing gives it.
struct StorageItem: Codable, Equatable, Sendable {
    let name: String
    let size: Int64?
    let modified: Date?
    let isFolder: Bool

    /// What a sync compares to know an item changed without reading it.
    var stamp: Stamp { Stamp(size: size, modified: modified) }

    struct Stamp: Codable, Equatable, Sendable {
        let size: Int64?
        let modified: Date?
        /// Whether `modified` is to the millisecond, as VOSpace dates a file.
        /// A stamp a build before kept has whole seconds: its state file
        /// kept no more (plan 95 D9).
        let exact: Bool

        init(size: Int64?, modified: Date?, exact: Bool = true) {
            self.size = size
            self.modified = modified
            self.exact = exact
        }

        /// Kept by a build before, to the second: it cannot tell a write of
        /// the same size in that second (plan 95 D17).
        var toTheSecond: Bool { !exact && modified != nil }

        /// The same item: the same size, and the same date — to the
        /// millisecond when both stamps know it, so two writes of one size
        /// in one second are two (plan 95 D9). A stamp kept by a build
        /// before is within the same second: compared exactly, every item
        /// looked changed after a relaunch, and 288 package lists and 474
        /// runs were fetched again (2026-10-16).
        static func == (a: Stamp, b: Stamp) -> Bool {
            guard a.size == b.size else { return false }
            switch (a.modified, b.modified) {
            case (nil, nil): return true
            case let (x?, y?): return abs(x.timeIntervalSince(y)) < (a.exact && b.exact ? 0.0005 : 1)
            default: return false
            }
        }

        // The date as builds before read it, whole seconds in the state
        // file, and its milliseconds beside it, which they pass over.
        private enum CodingKeys: String, CodingKey { case size, modified, modifiedMilliseconds }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            size = try container.decodeIfPresent(Int64.self, forKey: .size)
            if let milliseconds = try container.decodeIfPresent(Int64.self, forKey: .modifiedMilliseconds) {
                modified = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
                exact = true
            } else {
                modified = try container.decodeIfPresent(Date.self, forKey: .modified)
                exact = false
            }
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encodeIfPresent(size, forKey: .size)
            try container.encodeIfPresent(modified, forKey: .modified)
            if exact, let modified {
                try container.encode(Int64((modified.timeIntervalSince1970 * 1000).rounded()), forKey: .modifiedMilliseconds)
            }
        }
    }
}

/// What the sync needs of the person's VOSpace (plan 34 V): paths from the
/// home. `VOSpaceBrowserService` stays the one owner of the wire; tests
/// give the sync a VOSpace of their own (dependency inversion).
protocol StorageRemote: Sendable {
    /// A folder's items; nil when the folder is not there.
    func list(_ folder: String) async throws -> [StorageItem]?
    func read(_ path: String) async throws -> Data
    /// Writes `data` at `path`, making its folders first.
    func write(_ data: Data, to path: String) async throws
    /// Whether anyone may read the folder.
    func isPublic(_ folder: String) async throws -> Bool
    /// Whether the account has a storage home: only CANFAR's accounts do,
    /// not every CADC one.
    func hasHome() async throws -> Bool
    /// Removes the folder `path` with all it holds; nothing when it is not
    /// there (plan 67: Delete Project…).
    func delete(_ path: String) async throws
}

extension StorageRemote {
    /// The file's bytes; nil only when there is none there. Any other failure
    /// is thrown: a file not read is not a file that is not there.
    func readIfThere(_ path: String) async throws -> Data? {
        do {
            return try await read(path)
        } catch {
            switch (error as? VOSpaceRequestFailure)?.underlying ?? error {
            case NetworkError.httpError(404, _): return nil
            case let url as URLError where url.code == .fileDoesNotExist: return nil
            default: throw error
            }
        }
    }
}

/// The sizes a sync wrote, by path (plan 44 A2).
actor WrittenSizes {
    private(set) var sizes: [String: Int64] = [:]
    func wrote(_ size: Int, at path: String) { sizes[path] = Int64(size) }
}

/// The stamps of the writes a kind read back as its own, by name; nil for
/// one it did not (plan 95 D9).
actor OwnStamps {
    private(set) var stamps: [String: StorageItem.Stamp?] = [:]
    func wrote(_ name: String, _ stamp: StorageItem.Stamp?) { stamps[name] = stamp }
}

/// A remote that notes what is written through it, so a sync knows its
/// own writes from another device's.
struct WriteRecordingRemote: StorageRemote {
    let base: any StorageRemote
    let written: WrittenSizes

    func list(_ folder: String) async throws -> [StorageItem]? { try await base.list(folder) }
    func read(_ path: String) async throws -> Data { try await base.read(path) }
    func write(_ data: Data, to path: String) async throws {
        try await base.write(data, to: path)
        await written.wrote(data.count, at: path)
    }
    func isPublic(_ folder: String) async throws -> Bool { try await base.isPublic(folder) }
    func hasHome() async throws -> Bool { try await base.hasHome() }
    func delete(_ path: String) async throws { try await base.delete(path) }
}

/// The sync's line on the activity bar, while it has one (plan 97 F2). The model shows it as the line
/// begins and ends; the line begins in the middle of a run, so each call reads it as it goes.
final class SyncLine: Sendable {
    private let shown = OSAllocatedUnfairLock<Int?>(initialState: nil)
    var task: Int? { shown.withLock { $0 } }
    func show(_ task: Int?) { shown.withLock { $0 = task } }
}

/// What the sync asks of storage names its line on the bar, as `TaskHandle.within` does for work begun
/// in a task: the request ledger records it, and so `list_activity`'s line and a request are one.
struct OnTheLine: StorageRemote {
    let base: any StorageRemote
    let line: SyncLine

    func list(_ folder: String) async throws -> [StorageItem]? { try await within { try await base.list(folder) } }
    func read(_ path: String) async throws -> Data { try await within { try await base.read(path) } }
    func write(_ data: Data, to path: String) async throws { try await within { try await base.write(data, to: path) } }
    func isPublic(_ folder: String) async throws -> Bool { try await within { try await base.isPublic(folder) } }
    func hasHome() async throws -> Bool { try await within { try await base.hasHome() } }
    func delete(_ path: String) async throws { try await within { try await base.delete(path) } }

    private func within<T>(_ call: () async throws -> T) async throws -> T {
        guard let task = line.task else { return try await call() }
        var cause = Cause.current
        cause.task = task
        return try await Cause.$current.withValue(cause) { try await call() }
    }
}

/// VOSpace asked again when it is slow or out of service for a moment
/// (plan 44 E3): a timeout, a dropped connection or a server error is tried
/// again after 2 s, then 5 s; a refusal (4xx) or no network at all is not.
/// Listing, reading and writing a whole file are safe to repeat.
struct RetryingStorageRemote: StorageRemote {
    let base: any StorageRemote
    var waits: [Duration] = [.seconds(2), .seconds(5)]
    var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    func list(_ folder: String) async throws -> [StorageItem]? { try await again { try await base.list(folder) } }
    func read(_ path: String) async throws -> Data { try await again { try await base.read(path) } }
    func write(_ data: Data, to path: String) async throws { try await again { try await base.write(data, to: path) } }
    func isPublic(_ folder: String) async throws -> Bool { try await again { try await base.isPublic(folder) } }
    func hasHome() async throws -> Bool { try await again { try await base.hasHome() } }
    /// A folder half removed is removed the rest of the way when asked again.
    func delete(_ path: String) async throws { try await again { try await base.delete(path) } }

    private func again<T>(_ call: () async throws -> T) async throws -> T {
        for wait in waits {
            do {
                return try await call()
            } catch where Self.isPassing(error) {
                try await sleep(wait)
            }
        }
        return try await call()
    }

    /// Worth asking again: slow, or out of service for a moment.
    static func isPassing(_ error: Error) -> Bool {
        let error = (error as? VOSpaceRequestFailure)?.underlying ?? error
        if let url = error as? URLError {
            return [.timedOut, .networkConnectionLost, .cannotConnectToHost, .dnsLookupFailed, .cannotFindHost].contains(url.code)
        }
        if case .httpError(let code, _)? = error as? NetworkError { return (500...599).contains(code) }
        return false
    }
}

/// The person's VOSpace, through the Storage client.
struct VOSpaceStorageRemote: StorageRemote {
    let vospace: VOSpaceBrowserService
    let username: String

    func list(_ folder: String) async throws -> [StorageItem]? {
        do {
            return try await vospace.listNodes(username: username, path: folder, limit: 10_000).map {
                StorageItem(name: $0.name, size: $0.sizeBytes, modified: $0.lastModified, isFolder: $0.isContainer)
            }
        } catch let error as NetworkError {
            if case .httpError(404, _) = error { return nil }
            throw error
        }
    }

    func read(_ path: String) async throws -> Data {
        let (url, _) = try await vospace.downloadFile(username: username, path: path)
        defer { VOSpaceBrowserService.discard(url) }
        return try Data(contentsOf: url)
    }

    func write(_ data: Data, to path: String) async throws {
        let parts = path.split(separator: "/").map(String.init)
        try await vospace.ensureFolder(username: username, path: parts.dropLast().joined(separator: "/"))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("verbinal-sync-\(UUID().uuidString)-\(parts.last ?? "item")")
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        try await vospace.uploadFile(username: username, remotePath: path, fileURL: file)
    }

    func hasHome() async throws -> Bool {
        do {
            return try await vospace.node(username: username, path: "") != nil
        } catch let error as NetworkError {
            if case .httpError(403, _) = error { return false }
            throw error
        }
    }

    func isPublic(_ folder: String) async throws -> Bool {
        try await vospace.node(username: username, path: folder)?.isPublic ?? false
    }

    func delete(_ path: String) async throws {
        // VOSpace answers a folder that is not there with an error: asked first, it is nothing to do.
        guard try await vospace.node(username: username, path: path) != nil else { return }
        try await vospace.deleteNode(username: username, path: path, recursive: true)
    }
}

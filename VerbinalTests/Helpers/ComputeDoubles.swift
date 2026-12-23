// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
@testable import Verbinal

/// The platform's sessions, in memory: launches add one, deletes remove it.
final class FakeComputeSessions: ComputeSessions, @unchecked Sendable {
    @Guarded private var list: [Session] = []
    @Guarded private(set) var launched: [SessionLaunchParams] = []
    @Guarded private(set) var deleted: [String] = []
    private let lock = NSLock()

    init(_ sessions: [Session] = []) { list = sessions }

    func getSessions() async throws -> [Session] { list }

    /// The platform's events, by session id.
    @Guarded var events: [String: String] = [:]
    func getSessionEvents(id: String) async throws -> String { events[id] ?? "" }

    func launchSession(_ params: SessionLaunchParams) async throws -> String? {
        // One step: two launches at once get two ids.
        lock.withLock {
            let count = $launched.withValue { $0.append(params); return $0.count }
            $list.withValue { $0.append(.compute(id: "launched-\(count)", status: "Pending")) }
            return "launched-\(count)"
        }
    }

    func deleteSession(id: String) async throws {
        $deleted.withValue { $0.append(id) }
        $list.withValue { $0.removeAll { $0.id == id } }
    }
}

/// The person's home on /arc, in memory: uploads and folders are recorded,
/// and `files` answers reads.
final class FakeComputeFiles: ComputeFiles, @unchecked Sendable {
    @Guarded private var stored: [String: Data] = [:]
    @Guarded private(set) var uploads: [String: Data] = [:]
    @Guarded private(set) var folders: [String] = []
    @Guarded var failUploads = false

    func put(_ path: String, _ text: String) { $stored.withValue { $0[path] = Data(text.utf8) } }

    func uploadFile(username: String, remotePath: String, fileURL: URL) async throws {
        if failUploads { throw URLError(.notConnectedToInternet) }
        let data = try Data(contentsOf: fileURL)
        $uploads.withValue { $0[remotePath] = data }
    }

    /// Each folder of `path` not made before, parents first.
    func ensureFolder(username: String, path: String) async throws {
        $ensured.withValue { $0 += 1 }
        var here = ""
        for folder in path.split(separator: "/") {
            here = here.isEmpty ? String(folder) : "\(here)/\(folder)"
            $folders.withValue { if !$0.contains(here) { $0.append(here) } }
        }
    }
    @Guarded private(set) var ensured = 0

    @Guarded var failReads = false
    /// Something that happens while a file is being read.
    @Guarded var onRead: (@Sendable () async -> Void)?
    func readFile(username: String, path: String, maxBytes: Int) async throws -> Data? {
        await onRead?()
        if failReads { throw URLError(.userAuthenticationRequired) }
        return stored[path].map { Data($0.prefix(maxBytes)) }
    }

    @Guarded private(set) var removedFolders: [String] = []
    func removeFolder(username: String, path: String) async throws {
        $removedFolders.withValue { $0.append(path) }
    }
}

extension Session {
    /// A session as the platform lists the compute one (or another, by name and type).
    static func compute(id: String, status: String, name: String = RunCodeContract.sessionName,
                        type: String = RunCodeContract.sessionType, startedTime: String = "",
                        image: String = "images.canfar.net/p/compute:1", ram: String = "8G", cores: String = "2") -> Session {
        Session(from: SkahaSessionResponse(
            id: id, userid: nil, runAsUID: nil, runAsGID: nil, supplementalGroups: nil,
            image: image, type: type, status: status, name: name,
            startTime: startedTime, expiryTime: "", connectURL: "", requestedRAM: ram, requestedCPUCores: cores,
            requestedGPUCores: nil, ramInUse: nil, cpuCoresInUse: nil, isFixedResources: true))
    }
}

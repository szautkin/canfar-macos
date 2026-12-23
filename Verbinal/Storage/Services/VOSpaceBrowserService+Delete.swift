// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

extension VOSpaceBrowserService {
    // MARK: - Delete

    /// Hard cap on nodes touched in one recursive delete (UI + MCP).
    /// Bounds catastrophic misclicks while covering typical cleanups
    /// (`__pycache__`, small project trees). Retry the same path to continue.
    static let recursiveDeleteCap: Int = 100

    /// Progress for recursive deletes: `deletedCount` so far, `path` just removed.
    typealias DeleteProgressHandler = @Sendable (_ deletedCount: Int, _ path: String) -> Void

    /// Delete a single node. For non-empty folders use `recursive: true`
    /// (VOSpace refuses DELETE on containers that still have children).
    @discardableResult
    func deleteNode(
        username: String,
        path: String,
        recursive: Bool = false,
        onProgress: DeleteProgressHandler? = nil
    ) async throws -> Int {
        try await changes.run("delete_vospace_node",
                              recursive ? "folder \(path) and what it holds, in storage" : "\(path) in storage") {
            try await delete(username: username, path: path, recursive: recursive, onProgress: onProgress)
        }
    }

    private func delete(
        username: String,
        path: String,
        recursive: Bool,
        onProgress: DeleteProgressHandler?
    ) async throws -> Int {
        // The home folder is never deleted, nor emptied.
        guard try !relativePath(path, username: username).isEmpty else { throw VOSpaceError.invalidPath }
        if recursive {
            return try await deleteRecursive(
                username: username,
                path: path,
                runningCount: 0,
                onProgress: onProgress
            )
        }
        try await deleteNodeOnce(username: username, path: path)
        onProgress?(1, path)
        return 1
    }

    /// One-shot HTTP DELETE — used by the recursive walker and by file deletes.
    private func deleteNodeOnce(username: String, path: String) async throws {
        let relative = try relativePath(path, username: username)
        let urlString = "\(nodesBase)/\(Self.encodeSegment(username))/\(Self.encodePath(relative))"
        do {
            let response = try await network.delete(urlString)
            guard (200...299).contains(response.statusCode) else {
                throw Self.mapDeleteHTTPError(status: response.statusCode, path: path)
            }
        } catch let error as VOSpaceError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as NetworkError {
            if case .httpError(let code, _) = error {
                let mapped = Self.mapDeleteHTTPError(status: code, path: path)
                // Out of service for a moment: kept, so it may be asked again.
                guard code >= 500 else { throw mapped }
                throw VOSpaceRequestFailure(message: mapped.localizedDescription, underlying: error)
            }
            throw VOSpaceRequestFailure("Delete failed", error)
        } catch {
            throw VOSpaceRequestFailure("Delete failed", error)
        }
    }

    /// Post-order walk: empty each container, then delete it. Only a container
    /// is listed; the first path's type is not known, so it is listed too.
    private func deleteRecursive(
        username: String,
        path: String,
        isContainer: Bool = true,
        runningCount: Int,
        onProgress: DeleteProgressHandler?
    ) async throws -> Int {
        try Task.checkCancellation()
        var count = runningCount
        var children: [VOSpaceNode] = []
        if isContainer {
            do {
                children = try await listNodes(username: username, path: path, limit: 500)
            } catch NetworkError.httpError(let code, _) where code < 500 && code != 403 {
                // Nothing to list here: the DELETE below says what is wrong.
            }
        }
        for child in children {
            count = try await deleteRecursive(
                username: username,
                path: child.path,
                isContainer: child.isContainer,
                runningCount: count,
                onProgress: onProgress
            )
        }
        if count >= Self.recursiveDeleteCap {
            throw VOSpaceError.recursiveDeleteCapExceeded(
                deleted: count,
                path: path
            )
        }
        try await deleteNodeOnce(username: username, path: path)
        count += 1
        onProgress?(count, path)
        return count
    }

    private static func mapDeleteHTTPError(status: Int, path: String) -> VOSpaceError {
        switch status {
        case 403:
            return .operationFailed(
                String(format: String(localized: "Permission denied deleting %@"), path)
            )
        case 404:
            return .operationFailed(
                String(format: String(localized: "Not found: %@"), path)
            )
        case 409, 412:
            // ARC commonly refuses DELETE on non-empty containers.
            return .operationFailed(
                String(
                    format: String(localized: "Folder is not empty: %@. Try deleting again to remove contents first."),
                    path
                )
            )
        default:
            return .operationFailed("Delete failed (HTTP \(status))")
        }
    }
}

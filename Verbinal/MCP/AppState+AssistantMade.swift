// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

extension AppState {
    /// What an assistant made, and the kinds that depend on what a change
    /// acts on (plan 30 A6): a removal of only what an assistant made, an
    /// upload over a file. `made` is a test's own, to keep what one history
    /// made from the next (plan 95 O2).
    func wireAssistantMade(_ given: AssistantMadeStore? = nil) {
        let made = given ?? AssistantMadeStore()
        made.watchStorage()
        let files = VOSpaceBrowserService(network: network, endpoints: liveEndpoints)
        agentsService.kindResolver = { [weak self] proposal in
            let username = self?.username ?? ""
            return await ChangeKindResolver(
                username: username,
                isMade: { key in await MainActor.run { made.contains(key) } },
                subtree: { path in await Self.subtree(of: path, files: files, username: username) },
                exists: { path in await Self.node(at: path, files: files, username: username).map { $0 != nil } }
            ).kind(of: proposal)
        }
        agentsService.onApplied = { [weak self] proposal, result in
            made.applied(proposal, result: result, username: self?.username ?? "")
        }
        // An image the person adds is theirs, whatever an assistant made before.
        userImages.onAdded = { id in
            guard Initiator.current != .assistant else { return }
            made.forget("registryImage:\(id)")
        }
    }

    /// The node at a VOSpace path, from its folder's listing: `.some(nil)`
    /// when nothing is there — its folder too may not be — nil when VOSpace
    /// cannot say. A folder not there had been "cannot say", so an upload into
    /// it was taken for one that may write over a file (QA 80, 80-F-1).
    nonisolated static func node(at path: String, files: VOSpaceBrowserService, username: String) async -> VOSpaceNode?? {
        let parent = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        do {
            let nodes = try await files.listNodes(username: username, path: parent)
            return .some(nodes.first { $0.name == name })
        } catch NetworkError.httpError(404, _) {
            return .some(nil)
        } catch {
            return nil
        }
    }

    /// The folder an upload to `path` writes into, as storage lists it now.
    func uploadFolder(of path: String, files: VOSpaceBrowserService) async -> UploadFolder {
        await Self.uploadFolder(of: path, files: files, username: username)
    }

    nonisolated static func uploadFolder(of path: String, files: VOSpaceBrowserService, username: String) async -> UploadFolder {
        guard !username.isEmpty, let relative = try? VOSpaceRelativePath.normalize(path, username: username) else {
            return .unknown
        }
        let parent = (relative as NSString).deletingLastPathComponent
        guard !parent.isEmpty else { return .there }
        do {
            guard let node = try await files.node(username: username, path: parent) else { return .missing(parent) }
            return node.type == .dataNode ? .file(parent) : .there
        } catch {
            return .unknown
        }
    }

    /// Every path under a VOSpace folder — none under a file — at most 500;
    /// nil when VOSpace cannot say, or there are more.
    nonisolated static func subtree(of path: String, files: VOSpaceBrowserService, username: String) async -> [String]? {
        guard let found = await node(at: path, files: files, username: username) else { return nil }
        guard let node = found, node.type == .container else { return [] }
        var paths: [String] = []
        var folders = [path]
        while let folder = folders.popLast() {
            guard let nodes = try? await files.listNodes(username: username, path: folder) else { return nil }
            for child in nodes {
                paths.append(child.path)
                if child.type == .container { folders.append(child.path) }
                if paths.count > 500 { return nil }
            }
        }
        return paths
    }
}

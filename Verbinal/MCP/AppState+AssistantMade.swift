// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 95's oracle O2 (GateOracleTests, NewFilesOracleTests): read docs/oracles.md before changing it.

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
            await Self.kindResolver(username: self?.username ?? "", made: made, files: files).kind(of: proposal)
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

    /// What a change's kind is read with: what assistants made, and storage as
    /// it lists now. The gate's, and a test's on storage of its own (plan 95 O2).
    static func kindResolver(username: String, made: AssistantMadeStore, files: VOSpaceBrowserService) -> ChangeKindResolver {
        ChangeKindResolver(
            username: username,
            isMade: { key in await MainActor.run { made.contains(key) } },
            subtree: { path in await subtree(of: path, files: files, username: username) },
            exists: { path in await node(at: path, files: files, username: username).map { $0 != nil } }
        )
    }

    /// The node at a VOSpace path, from its folder's listing: `.some(nil)`
    /// when nothing is there — its folder too may not be — nil when VOSpace
    /// cannot say. A folder not there had been "cannot say", so an upload into
    /// it was taken for one that may write over a file (QA 80, 80-F-1). A
    /// listing that fills its page may not show it: cannot say (plan 95 P12).
    nonisolated static func node(at path: String, files: VOSpaceBrowserService, username: String) async -> VOSpaceNode?? {
        let parent = (path as NSString).deletingLastPathComponent
        let name = (path as NSString).lastPathComponent
        // Signed out, or no name (the home folder itself): nothing to look for.
        guard !username.isEmpty, !name.isEmpty, name != "/" else { return nil }
        do {
            let nodes = try await files.listNodes(username: username, path: parent, limit: listingPage)
            if let node = nodes.first(where: { $0.name == name }) { return .some(node) }
            return nodes.count < listingPage ? .some(nil) : nil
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
        guard !relative.isEmpty else { return .home }
        let parent = (relative as NSString).deletingLastPathComponent
        guard !parent.isEmpty else { return .there }
        do {
            guard let node = try await files.node(username: username, path: parent) else { return .missing(parent) }
            return node.type == .dataNode ? .file(parent) : .there
        } catch {
            return .unknown
        }
    }

    /// The most nodes a folder's listing is asked for. VOSpace gives at most
    /// that many: a listing of that many may hold more than it shows, and
    /// what it did not show may be the person's (plan 95 P12).
    nonisolated static let listingPage = 500

    /// Every path under a VOSpace folder — none under a file — at most 500;
    /// nil when VOSpace cannot say, or there are more.
    nonisolated static func subtree(of path: String, files: VOSpaceBrowserService, username: String) async -> [String]? {
        guard let found = await node(at: path, files: files, username: username) else { return nil }
        guard let node = found, node.type == .container else { return [] }
        var paths: [String] = []
        var folders = [path]
        while let folder = folders.popLast() {
            guard let nodes = try? await files.listNodes(username: username, path: folder, limit: listingPage),
                  nodes.count < listingPage else { return nil }
            for child in nodes {
                paths.append(child.path)
                if child.type == .container { folders.append(child.path) }
                if paths.count > 500 { return nil }
            }
        }
        return paths
    }
}

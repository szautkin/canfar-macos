// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What Spec Viewer's projects need of the app (plan 55 tier 1.3): the
/// person's storage when they are signed in, and where a project's file is
/// on this Mac — fetched from storage, found in Research, or the person's
/// own file, by its bookmark.
extension AppState {
    /// Projects can go to the person's storage: signed in, with the
    /// storage sync's answer whether the account has any.
    func specProjectsSignedIn(_ remote: any StorageRemote) {
        projectSession.projects.signedIn(remote: remote, hasStorage: { [weak self] in self?.storageSync.hasStorage })
    }

    /// Where `source` is on this Mac now; nil when it cannot be had here.
    /// Research, with the record `key` selected: its file is deleted there,
    /// by Research's rules (plan 67 D2).
    func showResearchRecord(_ key: String) {
        guard let record = researchModel.observationStore.observations.first(where: { $0.recordKey == key }) else { return }
        researchModel.selectedObservation = record
        navigateTo(.research)
    }

    func locate(_ source: SpecProject.Source) async -> URL? {
        let identity = source.identity
        if identity.hasPrefix("vos:") { return await storageCopy(String(identity.dropFirst(4))) }
        if identity.hasPrefix("caom:"), let slash = identity.lastIndex(of: "/") {
            let key = String(identity[identity.index(identity.startIndex, offsetBy: 5)..<slash])
            let name = String(identity[identity.index(after: slash)...])
            guard let record = researchModel.observationStore.observations.first(where: { $0.recordKey == key }),
                  let file = record.openableFiles.first(where: { $0.name == name && $0.local.exists }) else { return nil }
            return record.readableURL(of: file)
        }
        if let url = projectSession.projects.bookmarked(identity), FileManager.default.fileExists(atPath: url.path) { return url }
        let url = URL(fileURLWithPath: identity)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// A file of the person's storage, at `path` from their home, read into
    /// a copy here that is known by where it is there (`vos:`); nil when it
    /// cannot be read.
    func storageCopy(_ path: String) async -> URL? {
        guard let remote = projectSession.projects.remote, let data = try? await remote.read(path) else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("verbinal-project-\(UUID().uuidString)")
        let url = folder.appendingPathComponent((path as NSString).lastPathComponent)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url)
        } catch { return nil }
        FileOrigins.shared.noteFromStorage(url, path: path)
        return url
    }
}

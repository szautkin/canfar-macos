// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os
import VerbinalKit

/// What Remote Analysis's projects need of the app (plan 55 tier 1.3): the
/// person's storage when they are signed in, and where a project's file is
/// on this Mac — fetched from storage, found in Research, or the person's
/// own file, by its bookmark.
extension AppState {
    /// Projects can go to the person's storage: signed in, with the
    /// storage sync's answer whether the account has any. This Mac's copies
    /// are kept apart by account.
    func specProjectsSignedIn(_ remote: any StorageRemote) {
        projectSession.projects.signedIn(remote: remote, account: username, hasStorage: { [weak self] in self?.storageSync.hasStorage })
    }

    /// Research, with the record `key` selected: its file is deleted there,
    /// by Research's rules (plan 67 D2).
    func showResearchRecord(_ key: String) {
        guard let record = researchModel.observationStore.observations.first(where: { $0.recordKey == key }) else { return }
        researchModel.selectedObservation = record
        navigateTo(.research)
    }

    /// Where `source` is on this Mac now; nil when it cannot be had here.
    func locate(_ source: SpecProject.Source) async -> URL? {
        let identity = source.identity
        if let path = FileOrigins.storagePath(identity) { return await storageCopy(path) }
        if let (key, name) = FileOrigins.researchRecord(identity) {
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
        let name = (path as NSString).lastPathComponent
        guard let remote = projectSession.projects.remote, !["", ".", "..", "/"].contains(name) else { return nil }
        _ = StorageCopies.swept
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("\(StorageCopies.prefix)\(UUID().uuidString)")
        let url = folder.appendingPathComponent(name)
        do {
            let data = try await remote.read(path)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            Logger(subsystem: "com.codebg.Verbinal", category: "SpecProjects")
                .error("No copy of a storage file: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        FileOrigins.shared.noteFromStorage(url, path: path)
        return url
    }
}

/// The temporary copies of storage's files. Each opening makes one, so those
/// of days past are removed, once a launch: nothing open now reads them.
enum StorageCopies {
    static let prefix = "verbinal-project-"
    static let swept: Void = sweep(FileManager.default.temporaryDirectory, before: Date(timeIntervalSinceNow: -7 * 86400))

    static func sweep(_ directory: URL, before limit: Date) {
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for folder in folders where folder.lastPathComponent.hasPrefix(prefix) {
            guard let made = try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  made < limit else { continue }
            try? FileManager.default.removeItem(at: folder)
        }
    }
}

/// Why a file was not added to the project open, in a sentence.
struct AddToProjectRefusal: Error, Equatable {
    let message: String
}

extension AppState {
    /// `file` into the project open, with what was said of it and the
    /// spectrum chosen (plan 69): it opens in Remote Analysis's workspace,
    /// which the project saves — what Add Source, Spec Viewer's Add to Project
    /// and `add_to_project` do. The project refers to the file where it is:
    /// nothing is moved or copied.
    @discardableResult
    func addToProject(_ file: SpecSourceFile, by: MadeBy) async throws(AddToProjectRefusal) -> SpecItem {
        let session = projectSession
        let url = file.url
        guard let project = session.projects.open?.project.title else {
            throw AddToProjectRefusal(message: String(localized: "No project is open in Remote Analysis."))
        }
        if session.workspace.isOpen(url) {
            throw AddToProjectRefusal(message: String(localized: "\(url.lastPathComponent) is in the project “\(project)” already."))
        }
        return try await openInWorkspace(file, by: by)
    }

    /// A new project holding `file`: what Remote Analysis has open is closed —
    /// a project's own is saved — the file opened there, and New Project
    /// asks, as it does, whether to take what is open. A file that cannot be
    /// read opens no sheet.
    func startProject(with file: SpecSourceFile) async throws(AddToProjectRefusal) {
        let session = projectSession
        if session.projects.open != nil { await session.leaveProject() }
        let item = try await openInWorkspace(file, by: .person)
        // Once it is read: a file that cannot be leaves what was open as it was.
        for open in session.workspace.openFiles where open.id != item.id { session.workspace.close(open.id) }
        navigateTo(.remoteAnalysis)
        remoteAnalysis.newProjectPresented = true
    }

    /// `file` opened in Remote Analysis's workspace, with its spectrum chosen.
    @discardableResult
    private func openInWorkspace(_ file: SpecSourceFile, by: MadeBy) async throws(AddToProjectRefusal) -> SpecItem {
        let session = projectSession
        let url = file.url
        guard let item = await session.workspace.openItem(url, said: file.said, by: by) else {
            throw AddToProjectRefusal(message: session.workspace.document.state.problem?.message
                ?? String(localized: "\(url.lastPathComponent) holds no spectrum, image or photometry Spec Viewer can read"))
        }
        if let choice = file.choice, case .spectrum(let source) = item, source.chosen != choice,
           source.choices.contains(where: { $0.id == choice }) {
            session.workspace.choose(choice, of: source.id)
        }
        return item
    }
}


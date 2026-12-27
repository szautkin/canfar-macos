// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import os
import VerbinalKit

/// What a file on this Mac is, by an identity every device shares (plan 36
/// 4.2), so the marks and bookmarks kept with it follow it there:
/// - `vos:<path from home>` — one opened from the person's storage;
/// - `caom:<record key>/<file name>` — one of a Research record;
/// - otherwise its path here, as `FileIdentity` spells it: the Mac's alone.
@MainActor
final class FileOrigins {
    /// A test host keeps its own, in memory.
    static let shared = FileOrigins(persistence: AppSupport.isTestHost ? nil : productionPersistence)

    /// Research's own answer for a file of one of its records; set by Research.
    var research: (URL) -> String? = { _ in nil }
    /// The archive's observation a Research record keeps, by its record key —
    /// what a figure says it came from (plan 56); set by Research.
    var archive: (String) -> ObservationSource.Archive? = { _ in nil }

    /// Storage's files opened here, by their path on this Mac.
    private var fromStorage: [String: String]
    private let persistence: DiskPersistence<[String: String]>?

    /// What was kept, but for copies no longer on this Mac: every read from
    /// storage is a copy of its own (a temporary file the system clears in
    /// time), and the identity goes with the copy, not the path — marks and
    /// bookmarks keep the identity. So the list does not grow with each read.
    init(persistence: DiskPersistence<[String: String]>? = FileOrigins.productionPersistence) {
        self.persistence = persistence
        if case .value(let stored)? = persistence?.readResult() {
            fromStorage = stored.filter { FileManager.default.fileExists(atPath: $0.key) }
            if fromStorage.count != stored.count { _ = persistence?.write(fromStorage) }
        } else {
            fromStorage = [:]
        }
    }

    nonisolated static let productionPersistence = DiskPersistence<[String: String]>(
        subdirectory: "Verbinal", fileName: "file_origins.json",
        logger: Logger(subsystem: "com.codebg.Verbinal", category: "FileOrigins"))

    /// `url` was downloaded from the person's storage, at `path` from their home.
    func noteFromStorage(_ url: URL, path: String) {
        fromStorage[FileIdentity.key(url)] = Self.storageIdentity(path)
        _ = persistence?.write(fromStorage)
    }

    /// The identity of the person's storage file at `path` from their home,
    /// every copy of it read here alike.
    nonisolated static func storageIdentity(_ path: String) -> String { "vos:" + path }

    /// Where in the person's storage the file `identity` is; nil for one that
    /// is not storage's.
    nonisolated static func storagePath(_ identity: String) -> String? {
        identity.hasPrefix("vos:") ? String(identity.dropFirst(4)) : nil
    }

    /// The Research record and file name a `caom:` identity names.
    nonisolated static func researchRecord(_ identity: String) -> (recordKey: String, fileName: String)? {
        guard identity.hasPrefix("caom:"), let slash = identity.lastIndex(of: "/") else { return nil }
        let key = identity[..<slash].dropFirst("caom:".count)
        return key.isEmpty ? nil : (String(key), String(identity[identity.index(after: slash)...]))
    }

    /// The identity of the file at `url`.
    func identity(of url: URL) -> String {
        research(url) ?? fromStorage[FileIdentity.key(url)] ?? FileIdentity.key(url)
    }

    /// Where the person's file is, as a tab says it: its path here, or
    /// `Storage/night1/image.fits` for one opened from their storage. That one
    /// is read as a copy in a temporary folder, whose name says nothing (QA 100, T13).
    func place(of url: URL) -> String {
        guard let path = fromStorage[FileIdentity.key(url)].flatMap(Self.storagePath) else {
            return url.standardizedFileURL.path
        }
        return ([String(localized: "Storage")] + path.split(separator: "/").map(String.init)).joined(separator: "/")
    }

    /// The identity of the file at `url` when every device knows it — from
    /// storage, or a Research record's — nil for one only this Mac has.
    func sharedIdentity(of url: URL) -> String? {
        let identity = identity(of: url)
        return Self.isPortable(identity) ? identity : nil
    }

    /// Whether `identity` names the file on every device, not only here.
    nonisolated static func isPortable(_ identity: String) -> Bool {
        identity.hasPrefix("vos:") || identity.hasPrefix("caom:")
    }
}

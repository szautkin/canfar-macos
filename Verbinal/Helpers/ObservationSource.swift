// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Where a figure's or a table's data came from (plan 56 part B, the
/// person: "we miss the observation source"): CADC's observation for a file
/// of a Research record, the person's CANFAR storage, or this Mac — and the
/// program, when the headers name one. One resolver for the FITS, Cube and
/// Spec exports.
struct ObservationSource: Equatable, Sendable {
    /// An observation of the archive, as Research keeps it.
    struct Archive: Equatable, Sendable {
        let collection: String
        let observationID: String
        let publisherID: String
        /// Part of one of the observation's files, not the whole of it.
        let cutout: Bool
    }

    enum Origin: Equatable, Sendable {
        case archive(Archive)
        /// From the person's home in their storage.
        case storage(path: String)
        case mac(fileName: String)
    }

    let origin: Origin
    let program: String?

    /// Where the file at `url` came from, by the identity every device shares
    /// (`FileOrigins`); nil for no file.
    /// `origins`: the app's own when nil — read here, on the main actor, not
    /// in a default argument, which is evaluated outside it.
    @MainActor
    static func of(_ url: URL?, program: String?, origins: FileOrigins? = nil) -> ObservationSource? {
        guard let url else { return nil }
        let origins = origins ?? .shared
        let identity = origins.identity(of: url)
        // caom:<record key>/<file name> — the record key, a publisher ID, has slashes of its own.
        if identity.hasPrefix("caom:"), let slash = identity.lastIndex(of: "/"),
           let archive = origins.archive(String(identity[identity.index(identity.startIndex, offsetBy: 5)..<slash])) {
            return ObservationSource(origin: .archive(archive), program: program)
        }
        if let path = FileOrigins.storagePath(identity) {
            return ObservationSource(origin: .storage(path: path), program: program)
        }
        return ObservationSource(origin: .mac(fileName: url.lastPathComponent), program: program)
    }

    /// The program, when the headers name one: a blank header names none.
    private var namedProgram: String? {
        program.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
    }

    /// One line, as a figure's plate says it: "CADC · HST · ofhjnq010 ·
    /// ivo://cadc.nrc.ca/HST?ofhjnq010/ofhjnq010_x1d · program 17204".
    var line: String {
        var parts: [String]
        switch origin {
        case .archive(let a):
            parts = ["CADC", a.collection, a.observationID].filter { !$0.isEmpty }
            if a.cutout { parts.append(String(localized: "cutout")) }
            parts.append(a.publisherID)
        case .storage(let path):
            parts = [String(localized: "CANFAR storage"), path]
        case .mac(let name):
            #if os(macOS)
            parts = [String(localized: "This Mac"), name]
            #else
            parts = [String(localized: "This device"), name]
            #endif
        }
        if let program = namedProgram { parts.append(String(localized: "program \(program)")) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// As a table's header says it (Spec Viewer's ECSV).
    var meta: [(String, String)] {
        var meta: [(String, String)]
        switch origin {
        case .archive(let a):
            meta = [("archive", "CADC"), ("collection", a.collection), ("observation_id", a.observationID),
                    ("publisher_id", a.publisherID)]
            if a.cutout { meta.append(("cutout", "true")) }
        case .storage(let path):
            meta = [("storage_path", path)]
        case .mac:
            meta = []
        }
        if let program = namedProgram { meta.append(("program", program)) }
        return meta.filter { !$0.1.isEmpty }
    }
}

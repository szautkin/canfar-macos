// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

enum VOSpaceNodeType: String {
    case container
    case dataNode
    case linkNode
}

struct VOSpaceNode: Identifiable, Equatable, Hashable {
    /// Stable identity from the VOSpace path so List selection survives
    /// a refresh (a random UUID regenerated on every parse made the
    /// selected row lose its highlight the moment the listing reloaded).
    var id: String { path.isEmpty ? name : path }
    var name: String
    var path: String
    var type: VOSpaceNodeType
    var sizeBytes: Int64?
    var contentType: String?
    var lastModified: Date?
    var isPublic: Bool = false

    var isContainer: Bool { type == .container }

    var fileExtension: String {
        (name as NSString).pathExtension.lowercased()
    }

    /// A text table Spec Viewer reads a spectrum from: CSV, ECSV, columns.
    var isSpectrumTable: Bool {
        SpectrumFile.textExtensions.contains(FileHelper.innerExtension(of: name))
    }

    var isFITS: Bool {
        FileHelper.isFITS(name: name)
    }

    /// Readable by anyone, and of a kind that usually holds secrets
    /// (``VOSpaceSensitivity``).
    var isExposedSecret: Bool {
        isPublic && VOSpaceSensitivity.isLikelySecret(path.isEmpty ? name : path)
    }

    /// A file's media type, by the rule a read uses too
    /// (``VOSpaceContentType``); a folder has none.
    var mediaType: String? {
        isContainer ? nil : VOSpaceContentType.of(path: name, stated: contentType)
    }

    var formattedSize: String {
        guard let size = sizeBytes else { return "" }
        return SharedFormatters.bytes(size)
    }

    var formattedDate: String {
        guard let date = lastModified else { return "" }
        return Self.dateFormatter.string(from: date)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    var icon: String {
        if isContainer { return "folder.fill" }
        // By what a gzip holds: `x.fits.gz` is FITS, `x.tar.gz` an archive (QA 76 V2).
        let inner = FileHelper.innerExtension(of: name)
        switch inner.isEmpty ? fileExtension : inner {
        case "fits", "fit", "fts", "fz": return "star.circle"
        case "csv", "tsv", "vot": return "tablecells"
        case "py", "sh", "bash": return "chevron.left.forwardslash.chevron.right"
        case "ipynb": return "doc.text"
        case "png", "jpg", "jpeg", "gif": return "photo"
        case "pdf": return "doc.richtext"
        case "tar", "gz", "zip": return "archivebox"
        default: return "doc"
        }
    }
}

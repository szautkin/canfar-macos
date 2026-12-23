// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// A downloadable file from DataLink (#this semantic).
struct DataLinkFile {
    let url: URL
    let contentType: String
    let filename: String

    /// True if this is an uncompressed FITS file (not .fz or .gz).
    var isUncompressedFITS: Bool {
        let name = filename.lowercased()
        return contentType.lowercased().contains("fits") && !name.hasSuffix(".fz") && !name.hasSuffix(".gz")
    }

    /// JWST calibrated 2D product (`*_i2d.fits`). Preferred over
    /// association JSON and sibling catalogs when several #this rows exist.
    var isI2d: Bool {
        filename.lowercased().contains("i2d")
    }

    /// Association tables and other non-image products that DataLink
    /// sometimes lists as #this alongside the science FITS.
    var isAssociationOrAuxiliary: Bool {
        let n = filename.lowercased()
        let t = contentType.lowercased()
        return n.hasSuffix(".json") || n.hasSuffix(".xml") || n.hasSuffix(".html")
            || t.contains("json") || t.contains("xml") || t.contains("html")
    }

    /// Science-product pick: i2d FITS, then any uncompressed FITS, then
    /// any FITS, skipping association JSON when a real file exists.
    static func preferred(in files: [DataLinkFile]) -> DataLinkFile? {
        let science = files.filter { !$0.isAssociationOrAuxiliary }
        let pool = science.isEmpty ? files : science
        return pool.first(where: { $0.isUncompressedFITS && $0.isI2d })
            ?? pool.first(where: \.isUncompressedFITS)
            ?? pool.first(where: {
                $0.contentType.lowercased().contains("fits")
                    || $0.filename.lowercased().contains(".fit")
            })
            ?? pool.first
    }
}

/// Result from the CADC DataLink service — thumbnails, previews, and direct file URLs.
struct DataLinkResult {
    let thumbnails: [URL]
    let previews: [URL]
    /// Direct download URLs for science data files (#this semantic).
    let directFiles: [DataLinkFile]
    /// `error_message` / unauthorized rows that were skipped. Empty when
    /// every advertised #this row was usable.
    let faults: [String]

    init(
        thumbnails: [URL],
        previews: [URL],
        directFiles: [DataLinkFile],
        faults: [String] = []
    ) {
        self.thumbnails = thumbnails
        self.previews = previews
        self.directFiles = directFiles
        self.faults = faults
    }

    var firstThumbnail: URL? { thumbnails.first }
    var firstPreview: URL? { previews.first }
    /// Best direct file URL — prefer JWST i2d, then uncompressed FITS,
    /// then any science file. Association JSON loses to a FITS sibling.
    var bestDirectFileURL: URL? { DataLinkFile.preferred(in: directFiles)?.url }
    var isEmpty: Bool { thumbnails.isEmpty && previews.isEmpty && directFiles.isEmpty }
}

// MARK: - VOTable Parsing

extension DataLinkResult {

    /// Parse a DataLink VOTable XML response to extract thumbnail, preview, and direct file URLs.
    static func fromVOTable(_ xml: String) -> DataLinkResult {
        var thumbnails: [URL] = []
        var previews: [URL] = []
        var directFiles: [DataLinkFile] = []
        var faults: [String] = []

        // The links are one table of the document; any other has its own columns.
        let table = SimpleXML.tables(in: xml).first { $0.fieldNames.contains("access_url") }
        let fieldNames = table?.fieldNames ?? []

        let accessUrlIdx = fieldNames.firstIndex(of: "access_url")
        let semanticsIdx = fieldNames.firstIndex(of: "semantics")
        let errorIdx = fieldNames.firstIndex(of: "error_message")
        let readableIdx = fieldNames.firstIndex(of: "link_authorized")
        let contentTypeIdx = fieldNames.firstIndex(of: "content_type")

        guard let accessUrlIdx, let semanticsIdx else {
            return DataLinkResult(thumbnails: [], previews: [], directFiles: [])
        }

        for row in table?.rows ?? [] {
            let cells = row.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

            let accessUrl = accessUrlIdx < cells.count ? cells[accessUrlIdx] : ""
            let semantics = semanticsIdx < cells.count ? cells[semanticsIdx] : ""

            if let errorIdx, errorIdx < cells.count, !cells[errorIdx].isEmpty {
                faults.append(cells[errorIdx])
                continue
            }
            if let readableIdx, readableIdx < cells.count,
               !["", "true", "t", "1"].contains(cells[readableIdx].lowercased()) {
                let label = accessUrl.isEmpty ? semantics : accessUrl
                faults.append("not authorized (\(label))")
                continue
            }

            guard accessUrlIdx < cells.count, semanticsIdx < cells.count else { continue }
            guard !accessUrl.isEmpty,
                  let url = URL(string: accessUrl),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "https" else {
                // Reject http://, file://, ftp:// — protects against SSRF /
                // plaintext downgrade if a DataLink response is malformed
                // or intercepted. The CADC services we care about are all
                // HTTPS; anything else is suspicious.
                continue
            }

            let contentType: String
            if let ctIdx = contentTypeIdx, ctIdx < cells.count {
                contentType = cells[ctIdx]
            } else {
                contentType = ""
            }

            if semantics == "#thumbnail" {
                thumbnails.append(url)
            } else if semantics == "#preview" && contentType.lowercased().contains("image") {
                previews.append(url)
            } else if semantics == "#this" {
                let filename = url.lastPathComponent
                directFiles.append(DataLinkFile(url: url, contentType: contentType, filename: filename))
            }
        }

        return DataLinkResult(
            thumbnails: thumbnails, previews: previews,
            directFiles: directFiles, faults: faults
        )
    }
}

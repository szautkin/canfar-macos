// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// Shared file system utilities used across modules.
enum FileHelper {

    /// FITS file extensions recognized across the app.
    static let fitsExtensions: Set<String> = ["fits", "fit", "fts", "fz"]

    /// Check if a file extension is a FITS format.
    static func isFITS(_ ext: String) -> Bool { fitsExtensions.contains(ext.lowercased()) }

    /// Whether the file `name` is FITS by its name: gzip-compressed too,
    /// `x.fits.gz`, which every viewer opens (QA 76 V2).
    static func isFITS(name: String) -> Bool { isFITS(innerExtension(of: name)) }

    /// The extension of what a file holds: `fits` for `x.fits.gz`, `csv` for
    /// `x.csv.gz`; `tar` for `x.tar.gz`, which is no FITS.
    static func innerExtension(of name: String) -> String {
        (Gzip.inner(name) as NSString).pathExtension.lowercased()
    }

    /// Move a file from source to destination, replacing if exists.
    static func moveReplacing(from source: URL, to destination: URL) throws {
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: source, to: destination)
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import Foundation
import VerbinalKit

extension SpecExport {
    /// A table written for a tool: to Downloads, under a name with the date
    /// and time, as `FigureExport` writes a figure.
    @MainActor
    static func toDownloads(_ text: String, stem: String, format: SpectrumTable.Format) throws -> URL {
        let dest = DownloadsFolder.timestampedURL(stem: stem, ext: format.rawValue)
        try write(text, to: dest)
        return dest
    }

    /// Writes a table — recorded as a change, whoever exports it, and sent
    /// to the person's storage with their other results when they keep them there.
    @MainActor
    static func write(_ text: String, to url: URL, changes: ChangeLog = .shared) throws {
        let what = "a spectrum to \(url.lastPathComponent)"
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
            changes.done("export_spectrum", what)
            ResultDestination.shared.kept(url, area: .spectra)
        } catch {
            changes.failed("export_spectrum", what, because: error.localizedDescription)
            throw error
        }
    }
}
#endif

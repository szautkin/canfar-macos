// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// The files Spec opens on iPhone and iPad (plan 90): what Spec Viewer reads
/// — FITS, and CSV, ECSV and text tables — and the gzip of one. A table opens
/// only in Spec; a FITS file goes where what it holds belongs, and its page
/// says when that is a spectrum.
enum iOSSpecFiles {
    /// Spec reads a file of this name.
    static func opens(name: String) -> Bool {
        SpectrumFile.fileExtensions.contains(innerExtension(name))
    }

    /// A table: Spec is the one place it opens in.
    static func isTable(name: String) -> Bool {
        SpectrumFile.textExtensions.contains(innerExtension(name))
    }

    /// The extension under a gzip's: "x1d.fits.gz" is "fits".
    static func innerExtension(_ name: String) -> String {
        (Gzip.inner(name) as NSString).pathExtension.lowercased()
    }
}

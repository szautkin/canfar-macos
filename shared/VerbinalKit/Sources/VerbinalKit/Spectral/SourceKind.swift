// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What a source is (plan 55 2.10): a spectrum, an image or a table of
/// photometry — what Spec Viewer opens, and what an analysis takes
/// (`AnalysisDescriptor.DataKind` is this). A viewer's word, not an
/// analysis's (plan 69).
public enum SourceKind: String, Sendable, Codable, CaseIterable {
    /// A spectrum, as the viewer reads it.
    case spectrum
    /// An image: a FITS file with its header and WCS.
    case image
    /// A table of flux points, an SED's: band, wavelength or frequency,
    /// flux density, σ.
    case photometry

    /// What one is called, and several, in a sentence.
    public var said: (one: String, several: String) {
        switch self {
        case .spectrum: ("spectrum", "spectra")
        case .image: ("image", "images")
        case .photometry: ("photometry table", "photometry tables")
        }
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Whether CADC itself keeps an archive file (plan 55, 2026-11-11: CADC's
/// collections used properly). CAOM records the files of every collection CADC
/// catalogues, but some collections' files stay with their own archive — SDSS's
/// at sdss.org, TESS's at MAST, NOAO's at NOIRLab — and CADC's data service has
/// no copy: a `/data/pub` link built for one answers 404. Such a file's address
/// is the one DataLink gives, on that archive's host.
public enum ArtifactStore {
    /// The URI beginnings whose files CADC's data service serves. Measured on
    /// 2026-11-11, one science file of each of Search's 44 collections asked for
    /// at `/data/pub` with a CADC certificate: these answered 200. `sdss:`,
    /// `mast:TESS/`, `noao:`, `lsst:` answered 404, `chandra:` 400, and `vos:`
    /// files are VOSpace's. A beginning not here is not assumed to be CADC's:
    /// DataLink says where its file is.
    public static let servedByCADC: [String] = [
        "cadc:", "gemini:", "mast:HST/", "mast:JWST/", "esa:", "casda:", "nrao:",
    ]

    /// Whether CADC's data service holds `uri`'s file.
    public static func keptAtCADC(_ uri: String) -> Bool {
        servedByCADC.contains { uri.hasPrefix($0) }
    }

    /// Where a file can be fetched from: CADC's own link when CADC keeps it,
    /// else the one DataLink gives for the same file name, else none.
    public struct Address: Equatable, Sendable {
        public let url: URL?
        /// The address is on CADC or CANFAR.
        public let atCADC: Bool

        public init(url: URL?, atCADC: Bool) {
            self.url = url
            self.atCADC = atCADC
        }
    }

    /// `uri`'s address: `/data/pub` when CADC keeps it, else DataLink's row for
    /// its file name (`dataLink`, name → URL).
    public static func address(of uri: String, dataLink: [String: URL], endpoints: APIEndpoints) -> Address {
        if let url = endpoints.dataPubURL(forArtifactURI: uri) {
            return Address(url: url, atCADC: true)
        }
        let name = (uri as NSString).lastPathComponent
        guard let url = dataLink[name] else { return Address(url: nil, atCADC: false) }
        return Address(url: url, atCADC: endpoints.isCADC(url))
    }
}

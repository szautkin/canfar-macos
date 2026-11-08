// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// What a FITS file holds, from its headers alone (plan 56): which viewer
/// it is for, decided without reading a pixel of a 2 GB image.
public enum FITSContent: String, Sendable, Equatable, CaseIterable {
    /// Three axes, each more than one long: Cube Viewer.
    case cube
    /// A shape a spectrum reader knows: Spec Viewer.
    case spectrum
    /// A picture of two axes: the FITS Viewer.
    case image
    /// A table that is no spectrum: the FITS Viewer's table.
    case table
    case nothing

    /// A cube first; then a spectrum written as an image (ESPaDOnS rows, a
    /// 1D image with a WCS); then a picture; then a spectrum in a table — a
    /// drizzled image keeps its HDRTAB and is still a picture; then any table.
    public static func of(_ hdus: [FITSHDUnit]) -> FITSContent {
        if !FITSCube.findCubeHDUs(hdus).isEmpty { return .cube }
        let images = hdus.filter { !$0.isTable }
        let tables = hdus.filter(\.isTable)
        if images.contains(where: recognisedAsSpectrum) { return .spectrum }
        if images.contains(where: { $0.header.naxis >= 2 && $0.header.naxis1 > 1 && $0.header.naxis2 > 1 }) { return .image }
        if tables.contains(where: recognisedAsSpectrum) { return .spectrum }
        return tables.isEmpty ? .nothing : .table
    }

    /// What the file `source` reads holds, from its headers alone — on this
    /// Mac, or where it is by ranges (plan 55 1.5): the one reading for the
    /// router and for a plane's files. Nothing when its headers cannot be read.
    public static func of(source: any CubeDataSource) async -> FITSContent {
        guard let hdus = try? await FITSCube.parseStructure(source: source) else { return .nothing }
        return of(hdus)
    }

    private static func recognisedAsSpectrum(_ hdu: FITSHDUnit) -> Bool {
        SpectrumFile.readers.contains { $0.recognises(hdu) }
    }
}

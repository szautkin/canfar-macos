// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Small public files to try the viewers with, signed in or not (plan 49
/// D4): cut down from the person's showcase-cubes-2026-10, each with its
/// credit in its header (COMMENT) and what was done to it (HISTORY). The
/// spectrum (plan 90) is GN-z11's, from the cube's own sample.
struct iOSSample: Identifiable, Sendable {
    /// The place a sample is for: its Open sheet lists it.
    enum Place: Sendable { case fits, cube, spec }

    /// The file's name in the app's bundle (Verbinal/iOS/Samples).
    let resource: String
    let title: LocalizedStringResource
    /// Who made the observation, as its header credits it.
    let credit: String
    let systemImage: String
    let place: Place

    var id: String { resource }

    var url: URL? { Bundle.main.url(forResource: resource, withExtension: nil) }

    static let all = [
        iOSSample(resource: "M31-Hubble-WFPC-1991.fits", title: "M31, the Andromeda Galaxy",
                  credit: "NASA/ESA Hubble Space Telescope · WF/PC, 1991", systemImage: "photo", place: .fits),
        iOSSample(resource: "GN-z11-JWST-NIRSpec.fits", title: "GN-z11, a Galaxy at Redshift 10.6",
                  credit: "NASA/ESA/CSA JWST · NIRSpec IFU, program 4528 (PI K. Isaak)", systemImage: "cube", place: .cube),
        iOSSample(resource: "GN-z11-JWST-NIRSpec-spectrum.fits", title: "GN-z11's H-gamma Line, at Redshift 10.6",
                  credit: "NASA/ESA/CSA JWST · NIRSpec IFU, program 4528 (PI K. Isaak)", systemImage: "chart.xyaxis.line",
                  place: .spec),
    ]

    /// The samples a place's Open sheet lists: the image and the cube for FITS and Cube, the spectrum for Spec.
    static func listed(forSpec: Bool) -> [iOSSample] {
        all.filter { ($0.place == .spec) == forSpec }
    }
}

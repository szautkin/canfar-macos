// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

extension PhotometryTable.Problem {
    /// Why a table is not read as photometry, in the person's language; its
    /// `english` is what tools give.
    var said: String {
        switch self {
        case .noColumns:
            String(localized: "It names no column for the bands' wavelength or frequency and one for their flux or magnitude.")
        case .noSpectralUnit:
            String(localized: "It names no unit for the bands' wavelength or frequency.")
        case .vegaMagnitudes:
            String(localized: "Its magnitudes are not AB: each band's zero point would have to be guessed. Give flux densities or AB magnitudes.")
        case .magnitudeSystemUnknown:
            String(localized: "Its magnitudes do not say their system. If they are AB, say so; Vega magnitudes are not taken, as each band's zero point would have to be guessed.")
        case .tooFewPoints(let count):
            String(localized: "It holds \(count) points; photometry needs at least 2.")
        }
    }
}

extension SpectrumRefusal {
    /// Why a file holds no spectrum Spec Viewer reads, in the person's language.
    var said: String {
        switch self {
        case .axisAlgorithm(let ctype, let code):
            String(localized: "Its axis is \(ctype): Verbinal does not read the \(code) algorithm, only linear and LOG axes.")
        case .separateImages(let flux, let wavelength, let orders):
            String(localized: "It holds a spectrum as separate images, its flux in \(flux) and its wavelengths in \(wavelength), \(orders) orders each, but Spec Viewer could not read it: its wavelengths or values may be missing or unusable.")
        case .onePointingCube(let ctype, let axis, let channels):
            String(localized: "It holds a spectrum as a cube of one pointing, \(channels) channels along \(ctype) on axis \(axis), but Spec Viewer could not read it: its spectral axis could not be made.")
        }
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

extension Spectrum1D {
    /// The spectrum through one spaxel (or a region's sum or mean) of a
    /// cube, on the cube's spectral axis (plan 55 tier 1.5, Q6): in the
    /// axis's own unit for a frequency, wavelength or wavenumber axis; as
    /// frequencies for a velocity axis with a rest frequency — said as an
    /// assumption. Nil when the axis is none of these. A one-pointing cube
    /// read from a file gives its reader, its HDU and its σ (plan 61 T4).
    /// A frequency's, wavenumber's or velocity's wavelength is the vacuum
    /// one: c over the frequency.
    public static func fromCube(_ values: [Float], axis: SpectralWCS, bunit: String, what: String,
                                observation: Observation = Observation(), reader: String = "Cube", hdu: Int? = nil,
                                uncertainty: [Double]? = nil) -> Spectrum1D? {
        fromCube(values: values.map { Double($0) }, axis: axis, bunit: bunit, what: what, observation: observation,
                 reader: reader, hdu: hdu, uncertainty: uncertainty)
    }

    /// The same from a file's own values, kept at their precision.
    public static func fromCube(values: [Double], axis: SpectralWCS, bunit: String, what: String,
                                observation: Observation = Observation(), reader: String = "Cube", hdu: Int? = nil,
                                uncertainty: [Double]? = nil) -> Spectrum1D? {
        let channels = values.indices
        var assumptions: [String] = []
        let unit: SpectralUnit
        let spectral: [Double]
        if let own = axis.spectralUnit {
            unit = own
            spectral = channels.map { axis.value(atChannel: $0) }
        } else if let convention = axis.velocityConvention, axis.restfrq != nil {
            unit = .gigahertz
            spectral = channels.map { axis.wavelengthMetres(atChannel: $0).flatMap { unit.value(fromMetres: $0) } ?? .nan }
            assumptions.append("frequencies from the \(convention.rawValue) velocity axis and RESTFRQ")
        } else {
            return nil
        }
        let parsedFlux = FluxUnit.parse(bunit)
        let fluxUnit = parsedFlux ?? .relative
        if parsedFlux == nil { assumptions.append(bunit.isEmpty ? "the cube names no BUNIT: shown as relative" : "BUNIT \(bunit) is not one known here: shown as relative") }
        let ctype = axis.ctype.uppercased()
        let medium: Medium = ctype.hasPrefix("AWAV") ? .air : .vacuum
        guard let segment = Segment.make(spectral: spectral, flux: values, uncertainty: uncertainty) else { return nil }
        return Spectrum1D(spectralUnit: unit, fluxUnit: fluxUnit, fluxUnitText: bunit.isEmpty ? nil : bunit, medium: medium,
                          segments: [segment], observation: observation,
                          provenance: .init(reader: reader, hdu: hdu, detail: what, assumptions: assumptions))
    }
}

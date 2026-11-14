// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// Smoothing for the eye (plan 66 P3): a weak line seen through the noise.
/// What a viewer shows, never what is measured: runs and exports take the
/// data as read.
public enum SpectrumSmoothing: Hashable, Sendable {
    case none
    /// The radio astronomer's three channels, ¼ ½ ¼; the channels are kept, not halved.
    case hanning
    /// `width` channels, equally weighted; odd.
    case boxcar(Int)
    /// A Gaussian of `fwhm` channels, out to 3σ each side.
    case gaussian(fwhm: Double)

    /// What a viewer offers, in order.
    public static let offered: [SpectrumSmoothing] = [
        .none, .hanning, .boxcar(3), .boxcar(5), .boxcar(9),
        .gaussian(fwhm: 2), .gaussian(fwhm: 3), .gaussian(fwhm: 5), .gaussian(fwhm: 10),
    ]

    /// Its name for tools and settings: "none", "hanning", "boxcar5", "gaussian3".
    public var id: String {
        switch self {
        case .none: "none"
        case .hanning: "hanning"
        case .boxcar(let width): "boxcar\(width)"
        case .gaussian(let fwhm): fwhm == fwhm.rounded() ? "gaussian\(Int(fwhm))" : "gaussian\(fwhm)"
        }
    }

    /// One of `offered`, by its `id`.
    public init?(id: String) {
        guard let found = Self.offered.first(where: { $0.id == id }) else { return nil }
        self = found
    }

    /// The weights from −h to +h channels, summing to 1.
    public var kernel: [Double] {
        let weights: [Double]
        switch self {
        case .none:
            weights = [1]
        case .hanning:
            weights = [0.25, 0.5, 0.25]
        case .boxcar(let width):
            let n = max(1, width | 1)
            weights = Array(repeating: 1, count: n)
        case .gaussian(let fwhm):
            let sigma = max(fwhm, 0.1) / (2 * (2 * log(2.0)).squareRoot())
            let half = max(1, Int((3 * sigma).rounded(.up)))
            weights = (-half...half).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
        }
        let sum = weights.reduce(0, +)
        return weights.map { $0 / sum }
    }
}

extension Spectrum1D {
    /// The spectrum smoothed: each segment on its own (an echelle order
    /// never borrows from the next), each channel the weighted mean of its
    /// neighbours with a value, its σ √Σw²σ² over the weights used. At an
    /// edge or beside a gap the weights left are used, summing to 1 again:
    /// a flat spectrum stays flat to its ends. A gap stays a gap. The
    /// spectral axis is as it was.
    public func smoothed(_ smoothing: SpectrumSmoothing) -> Spectrum1D {
        guard smoothing != .none else { return self }
        let kernel = smoothing.kernel
        let made = segments.map { Self.smoothed($0, kernel: kernel) }
        return Spectrum1D(spectralUnit: spectralUnit, fluxUnit: fluxUnit, fluxUnitText: fluxUnitText, medium: medium,
                          segments: made, observation: observation, provenance: provenance) ?? self
    }

    private static func smoothed(_ segment: Segment, kernel: [Double]) -> Segment {
        let n = segment.count, half = kernel.count / 2
        var flux = [Double](repeating: .nan, count: n)
        var sigma: [Double]? = segment.uncertainty.map { _ in [Double](repeating: .nan, count: n) }
        for i in 0..<n where segment.flux[i].isFinite {
            var weight = 0.0, sum = 0.0, variance = 0.0, sigmaKnown = true
            for k in 0..<kernel.count {
                let j = i + k - half
                guard j >= 0, j < n, segment.flux[j].isFinite else { continue }
                weight += kernel[k]
                sum += kernel[k] * segment.flux[j]
                if let uncertainty = segment.uncertainty {
                    let s = uncertainty[j]
                    if s.isFinite { variance += kernel[k] * kernel[k] * s * s } else { sigmaKnown = false }
                }
            }
            flux[i] = sum / weight
            if sigma != nil { sigma?[i] = sigmaKnown ? variance.squareRoot() / weight : .nan }
        }
        return Segment(spectral: segment.spectral, flux: flux, uncertainty: sigma, extra: segment.extra, label: segment.label)
    }
}

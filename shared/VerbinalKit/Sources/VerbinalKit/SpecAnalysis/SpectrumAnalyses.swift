// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation

/// The analyses of a spectrum, one value each (plan 55 "CANFAR analyses"
/// and "Native analyses").
public enum SpectrumAnalyses {

    /// `spec_fit_line_profile`: the full fit of a line, on CANFAR — not the
    /// native one-Gaussian fit, which is another analysis with another name.
    public static let fitLineProfile = AnalysisDescriptor(
        id: "spec_fit_line_profile",
        version: "1.0.0",
        title: "Fit line profile",
        summary: "Fits one to three Gaussian or Voigt components and their continuum to a line in a band, each value with its σ.",
        method: "astropy.modeling Gaussian1D or Voigt1D components on a constant or linear continuum, fitted by trust-region least squares on scaled data; each σ from refits of Monte Carlo draws of the per-channel errors",
        area: .spectrum,
        engine: .canfar(needs: ["numpy", "scipy", "astropy"], runs: .session, calls: "fit_profile"),
        inputs: .init(.spectrum, band: .required),
        parameters: [
            .init("components", "Components", .integer(range: 1...3, default: 1),
                  help: "How many components to fit, side by side."),
            .init("profile", "Profile",
                  .choice([.init("gaussian", "Gaussian"), .init("voigt", "Voigt")], default: "gaussian"),
                  help: "The shape of each component."),
            .init("continuum", "Continuum",
                  .choice([.init("linear", "Linear"), .init("constant", "Constant"),
                           .init("none", "None: the spectrum has its continuum taken off")], default: "linear"),
                  help: "The continuum under the line, fitted with it."),
            .init("centres", "Starting centres", .numbers(unit: .spectral, max: 3),
                  help: "Where each component starts; without them, at the band's strongest peaks.",
                  suggested: .bandPeaks(countFrom: "components")),
            .init("draws", "Monte Carlo draws", .integer(range: 0...2000, default: 200),
                  help: "How many draws of the errors give each σ; 0 gives the fit's covariance σ only."),
        ],
        outputs: [
            .init("centre", "Centre", .value(.spectral), perComponent: true),
            .init("fwhm", "FWHM", .value(.spectral), perComponent: true),
            .init("amplitude", "Peak above the continuum", .value(.flux), perComponent: true),
            .init("flux", "Line flux", .value(.lineFlux), perComponent: true),
            .init("chi2r", "Reduced χ²", .value(.none)),
            .init("model", "Model", .series),
            .init("residuals", "Residuals", .series),
            .init("profile", "Data, model, components and residuals", .product(fileExtension: "ecsv")),
        ],
        usualSeconds: 5...20)

    /// `spec_normalize_continuum`: the continuum under a spectrum, the lines
    /// left out, and the spectrum divided by it, on CANFAR.
    public static let normalizeContinuum = AnalysisDescriptor(
        id: "spec_normalize_continuum",
        version: "1.0.0",
        title: "Normalize continuum",
        summary: "Fits the continuum under a spectrum, leaving its lines out, and divides the spectrum by it.",
        method: "scipy cubic smoothing spline (LSQUnivariateSpline) or running median through the continuum points, found against a running median and then by iterative asymmetric σ-clipping; σ the larger of each point's error and the continuum points' scatter",
        area: .spectrum,
        engine: .canfar(needs: ["numpy", "scipy", "astropy"], runs: .session, calls: "normalize_continuum"),
        inputs: .init(.spectrum, band: .optional),
        parameters: [
            .init("method", "Continuum",
                  .choice([.init("spline", "Smoothing spline"), .init("median", "Running median")], default: "spline"),
                  help: "How the continuum is drawn through its points."),
            .init("spacing", "Knot spacing", .integer(range: 5...5000, default: 100),
                  help: "Points between the spline's knots, or in the median's window: wider follows the continuum less closely, and lines less."),
            .init("low", "Clip below", .number(unit: .none, range: 0.5...10, default: 2),
                  help: "Points this many σ below the continuum are left out of it: absorption."),
            .init("high", "Clip above", .number(unit: .none, range: 0.5...10, default: 3),
                  help: "Points this many σ above the continuum are left out of it: emission."),
            .init("iterations", "Iterations", .integer(range: 1...50, default: 10),
                  help: "At most this many rounds of clipping and fitting again."),
        ],
        outputs: [
            .init("rms", "Scatter about 1", .value(.none)),
            .init("snr", "S/N of the continuum", .value(.none), optional: true),
            .init("continuumFraction", "Share taken as continuum", .value(.none)),
            .init("continuum", "Continuum", .series),
            .init("normalized", "Normalized spectrum", .series),
            .init("table", "Normalized spectrum, continuum and continuum points", .product(fileExtension: "ecsv")),
        ],
        usualSeconds: 3...15)
}

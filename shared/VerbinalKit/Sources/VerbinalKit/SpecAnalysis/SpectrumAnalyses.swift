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
}

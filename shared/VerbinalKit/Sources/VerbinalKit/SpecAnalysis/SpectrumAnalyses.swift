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
        version: "1.3.0",
        title: "Fit line profile",
        summary: "Fits one to three Gaussian or Voigt components and their continuum to a line in a band, each value with its σ.",
        method: "astropy.modeling Gaussian1D or Voigt1D components on a constant or linear continuum, fitted by trust-region least squares on scaled data; each σ from refits of Monte Carlo draws of the per-channel errors, widened by √χ²ᵣ when χ²ᵣ is beyond three times its spread above 1, unless asked otherwise",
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
            .init("sigmaFrom", "σ from",
                  .choice([.init("auto", "Automatic: the errors, widened when the model does not fit"),
                           .init("errors", "The errors alone"),
                           .init("scaled", "The errors, scaled by the fit's misfit")], default: "auto"),
                  help: "When χ²ᵣ is well above 1 the model does not describe the line within its errors, and the errors' σ claims too much: widened by √χ²ᵣ, the errors' own σ is kept beside it."),
        ],
        outputs: [
            .init("centre", "Centre", .value(.spectral), perComponent: true),
            .init("fwhm", "FWHM", .value(.spectral), perComponent: true, width: true),
            .init("amplitude", "Peak above the continuum", .value(.flux), perComponent: true),
            .init("flux", "Line flux", .value(.lineFlux), perComponent: true),
            .init("centreErrorSigma", "Centre's σ from the errors alone", .value(.spectral), perComponent: true, optional: true, uncertainty: true),
            .init("fwhmErrorSigma", "FWHM's σ from the errors alone", .value(.spectral), perComponent: true, optional: true, uncertainty: true),
            .init("amplitudeErrorSigma", "Peak's σ from the errors alone", .value(.flux), perComponent: true, optional: true, uncertainty: true),
            .init("fluxErrorSigma", "Line flux's σ from the errors alone", .value(.lineFlux), perComponent: true, optional: true, uncertainty: true),
            .init("chi2r", "Reduced χ²", .value(.none)),
            .init("sigmaScale", "σ widened by", .value(.none)),
            .init("model", "Model", .series),
            .init("residuals", "Residuals", .series),
            .init("profile", "Data, model, components and residuals", .product(fileExtension: "ecsv")),
        ],
        usualSeconds: 5...20,
        cautions: [.noErrorColumn], telling: "centre_1", overlay: "model")

    /// `spec_line_moments`: an emission line's integrated intensity, centroid
    /// and dispersion over the band, on a zero baseline, without a model, on
    /// CANFAR (plan 66 P1, plan 68 T2–T3) — what a radio astronomer reports,
    /// said in K km/s on a velocity axis.
    public static let lineMoments = AnalysisDescriptor(
        id: "spec_line_moments",
        version: "1.3.0",
        title: "Line moments",
        summary: "Measures an emission line's integrated intensity, centroid and dispersion over a window, on a zero baseline, without assuming its shape.",
        method: "Over the band's channels, each as wide as half the distance between its neighbours, of a line on a zero baseline: moment 0 the sum of flux times width, moment 1 the flux-weighted centroid and moment 2 the flux-weighted dispersion, these two optionally over the channels above a clip in σ; each σ propagated to first order from the channels' errors or the rms given, the channels' noise taken as independent — not the baseline's uncertainty unless the baseline's channels are given, never the calibration's",
        area: .spectrum,
        engine: .canfar(needs: ["numpy", "astropy"], runs: .session, calls: "line_moments"),
        inputs: .init(.spectrum, band: .required, errorsParameter: "rms"),
        parameters: [
            .init("clip", "Clip", .number(unit: .none, range: 0...10, default: 0),
                  help: "Moments 1 and 2 take only the channels above this many σ; 0 takes them all. Moment 0 always takes them all."),
            .init("rms", "Channel rms", .number(unit: .none, range: nil, default: nil),
                  help: "Each channel's σ, in the spectrum's own flux unit, when its file has no errors: the scatter of the line-free channels, which Baseline gives.",
                  suggested: .fromRun(analysis: "spec_baseline", value: "rms", rule: .withoutErrors), optional: true,
                  aboveZero: true),
            .init("baselineChannels", "Baseline's channels", .integer(range: 2...100_000_000, default: nil),
                  help: "How many channels the baseline taken off was fitted on, which Baseline gives: σ of the integrated intensity then holds the baseline's own error as well as the channels'.",
                  suggested: .fromRun(analysis: "spec_baseline", value: "channels", rule: .onItsProduct), optional: true),
        ],
        outputs: [
            .init("m0", "Integrated intensity", .value(.lineFlux)),
            .init("m1", "Centroid", .value(.spectral), optional: true),
            .init("m2", "Dispersion", .value(.spectral), optional: true, width: true),
            .init("fwhm", "FWHM of a Gaussian of that dispersion", .value(.spectral), optional: true, width: true),
            .init("peak", "Peak", .value(.flux)),
            .init("peakAt", "Peak at", .value(.spectral), sigma: false),
            .init("snr", "S/N of the integrated intensity", .value(.none), optional: true),
            .init("channels", "Channels", .value(.none)),
            .init("channelsUsed", "Channels in moments 1 and 2", .value(.none)),
            .init("sigmaCovers", "What σ covers", .text, optional: true),
            .init("flux", "Flux", .series),
            .init("used", "Channels used", .series),
        ],
        usualSeconds: 3...15,
        cautions: [.noErrorColumn, .normalizedFlux, .notOnZero], telling: "m0")

    /// `spec_normalize_continuum`: the continuum under a spectrum, the lines
    /// left out, and the spectrum divided by it, on CANFAR.
    public static let normalizeContinuum = AnalysisDescriptor(
        id: "spec_normalize_continuum",
        version: "1.5.0",
        title: "Normalize continuum",
        summary: "Fits the continuum under a spectrum, leaving its lines out, and divides the spectrum by it.",
        method: "scipy least-squares cubic spline on fixed knots (LSQUnivariateSpline) or running median through the continuum points, found against a running median and then by iterative asymmetric σ-clipping; σ the larger of each point's error and the continuum points' scatter; the S/N from that scatter's robust measure, 1.4826 × the median absolute deviation, widened for the tails the clipping cut",
        area: .spectrum,
        engine: .canfar(needs: ["numpy", "scipy", "astropy"], runs: .session, calls: "normalize_continuum"),
        inputs: .init(.spectrum, band: .optional),
        parameters: [
            .init("method", "Continuum",
                  .choice([.init("spline", "Cubic spline on fixed knots"), .init("median", "Running median")], default: "spline"),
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
            .init("table", "Normalized spectrum, continuum and continuum points", .product(fileExtension: "ecsv"),
                  spectra: [.init("Normalized", column: "normalized", uncertainty: "normalized_uncertainty", unit: "normalized"),
                            .init("Spectrum", column: "flux", uncertainty: "uncertainty"),
                            .init("Continuum", column: "continuum")]),
        ],
        usualSeconds: 3...15,
        cautions: [.noErrorColumn], telling: "snr", overlay: "continuum")

    /// `spec_baseline`: a polynomial through a spectrum's line-free channels,
    /// taken off (plan 66 P2), on CANFAR.
    public static let baseline = AnalysisDescriptor(
        id: "spec_baseline",
        version: "1.3.0",
        title: "Baseline",
        summary: "Fits a polynomial to a spectrum's line-free channels and takes it off, saying the rms of what is left.",
        method: "numpy.polynomial.Polynomial.fit of the chosen order, by least squares, to the channels outside the line windows — or, without windows, to those that iterative clipping keeps: a channel whose residual, over its σ when the file has errors, is more than 3 × their robust rms (1.4826 × the median absolute deviation) from their median is left out with one channel each side — each weighted by 1/σ when the file has errors; the subtracted spectrum keeps each channel's σ, else the rms",
        area: .spectrum,
        engine: .canfar(needs: ["numpy", "astropy"], runs: .session, calls: "fit_baseline"),
        inputs: .init(.spectrum, band: .optional),
        parameters: [
            .init("order", "Order", .integer(range: 0...7, default: 1),
                  help: "The polynomial's order: 0 a constant, 1 a slope, higher for a curved baseline."),
            .init("exclude", "Leave out", .ranges(unit: .spectral, max: 8),
                  help: "The line windows, left out of the fit; without any, the line is found and left out by clipping at 3σ.",
                  suggested: .bandMarks),
        ],
        outputs: [
            .init("rms", "Residual rms", .value(.flux), sigma: false),
            .init("channels", "Channels fitted", .value(.none)),
            .init("polynomial", "Polynomial", .text),
            .init("baseline", "Baseline", .series),
            .init("subtracted", "Subtracted spectrum", .series),
            .init("table", "Subtracted spectrum, its baseline and the channels fitted", .product(fileExtension: "ecsv"),
                  spectra: [.init("Subtracted", column: "subtracted", uncertainty: "subtracted_uncertainty"),
                            .init("Spectrum", column: "flux", uncertainty: "uncertainty"),
                            .init("Baseline", column: "baseline")]),
        ],
        usualSeconds: 2...10,
        cautions: [.noErrorColumn], telling: "rms", overlay: "baseline")

    /// `spec_stack_epochs`: several spectra of one source on one grid,
    /// combined, on CANFAR.
    public static let stackEpochs = AnalysisDescriptor(
        id: "spec_stack_epochs",
        version: "1.5.0",
        title: "Stack epochs",
        summary: "Puts several spectra of one source on one grid and combines them.",
        method: "Spectra put in the first's units (astropy), air in vacuum when both are there, each not yet in a frame in the barycentric one (astropy) unless asked otherwise, resampled conserving flux onto the coarsest one's points over the stretch all share, optionally scaled to the first by the median ratio, then combined by the inverse-variance weighted mean or the median",
        area: .spectrum,
        engine: .canfar(needs: ["numpy", "scipy", "astropy"], runs: .session, calls: "stack_epochs"),
        inputs: .init(.spectrum, count: 2...50, band: .optional, observations: true,
                      correctsFrames: .init(parameter: "frames", corrects: "correct")),
        parameters: [
            .init("combine", "Combine",
                  .choice([.init("mean", "Weighted mean"), .init("median", "Median")], default: "mean"),
                  help: "How the epochs are combined at each point: their mean weighted by each one's σ, or their median, which one bad epoch moves less."),
            .init("grid", "Grid",
                  .choice([.init("coarsest", "The coarsest spectrum's"), .init("first", "The first spectrum's")], default: "coarsest"),
                  help: "Whose points the stack is on: the coarsest one's makes nothing finer than it was measured."),
            .init("scale", "Scale to the first", .flag(default: true),
                  help: "Each spectrum scaled to the first by their median ratio where they overlap: for epochs of different brightness or calibration."),
            .init("frames", "Frames",
                  .choice([.init("correct", "Correct what can be corrected"), .init("asTheyAre", "Stack them as they are")],
                          default: "correct"),
                  help: "Epochs months apart are tens of km/s apart until each is in one frame: a spectrum not in a frame gets its barycentric correction from its time, position and observatory; one already in a frame is never corrected again."),
        ],
        outputs: [
            .init("epochs", "Epochs", .value(.none)),
            .init("lower", "From", .value(.spectral), sigma: false),
            .init("upper", "To", .value(.spectral), sigma: false),
            .init("snr", "Median S/N", .value(.none), optional: true),
            .init("stack", "Stack", .series),
            .init("table", "Stack, its σ and each epoch resampled", .product(fileExtension: "ecsv"),
                  spectra: [.init("Stack", column: "flux", uncertainty: "uncertainty"),
                            .init("Epoch", column: "epoch_", numbered: true)]),
        ],
        usualSeconds: 3...30,
        cautions: [.noErrorColumn, .mixedMedia, .mediumUnknownAmongKnown, .notInFrame, .mixedFrames], telling: "snr",
        overlay: "stack")

    /// `spec_radial_velocity`: each spectrum's velocity against the first,
    /// by cross-correlation, on CANFAR.
    public static let radialVelocity = AnalysisDescriptor(
        id: "spec_radial_velocity",
        version: "1.3.0",
        title: "Radial velocity",
        summary: "Measures each spectrum's velocity against the first, to see whether a star's velocity changes.",
        method: "Spectra on one logarithmic grid, telluric bands left out and the continuum taken off, cross-correlated with the first, each channel weighted by its σ; astropy's barycentric correction for those not already in a frame; each σ from Monte Carlo draws of the per-channel errors on each spectrum's own pixels, lightly smoothed, each draw prepared and measured as the data, or from the scatter between stretches of the spectrum when that is well beyond them",
        area: .spectrum,
        engine: .canfar(needs: ["numpy", "scipy", "astropy"], runs: .session, calls: "radial_velocities"),
        inputs: .init(.spectrum, count: 2...50, band: .optional, observations: true,
                      correctsFrames: .init(parameter: "correction", corrects: "auto")),
        parameters: [
            .init("reach", "Reach", .number(unit: .fixed("km/s"), range: 1...3000, default: 200),
                  help: "How far either way to look for the best match: the span of velocities the correlation is searched over, its velocity search window."),
            .init("correction", "Correction",
                  .choice([.init("auto", "Barycentric, unless already corrected"), .init("none", "None: as observed")], default: "auto"),
                  help: "A spectrum its file says is corrected is never corrected again; the others need their time, position and observatory."),
            .init("telluric", "Leave out telluric bands", .flag(default: true),
                  help: "The atmosphere's lines stay at rest at the observatory: left in, they pull the velocity towards the difference of the corrections."),
            .init("draws", "Monte Carlo draws", .integer(range: 0...1000, default: 100),
                  help: "How many draws of the errors give each σ; 0 gives the σ from the correlation's shape."),
            .init("sigmaFrom", "σ from",
                  .choice([.init("auto", "Automatic: the scatter between stretches when well beyond the errors'"),
                           .init("errors", "The errors alone"),
                           .init("scatter", "The scatter between stretches")], default: "auto"),
                  help: "The errors say what photon noise allows; the scatter between stretches of the spectrum — segments of it, each measured alone — also holds what they cannot: lines formed at different depths, a drifting wavelength scale."),
        ],
        outputs: [
            .init("epochs", "Epochs", .value(.none)),
            .init("rv", "Velocity", .value(.velocity), perComponent: true),
            .init("peak", "Correlation peak", .value(.none), perComponent: true),
            .init("errorSigma", "σ from the errors", .value(.velocity), perComponent: true, optional: true, uncertainty: true),
            .init("stretchSigma", "σ between stretches", .value(.velocity), perComponent: true, optional: true, uncertainty: true),
            .init("span", "Span", .value(.velocity)),
            .init("velocities", "Velocity against time", .series),
            .init("ccf", "Correlation of the last spectrum", .series),
            .init("table", "Each epoch's velocity, σ, correction and frame", .product(fileExtension: "ecsv")),
            .init("ccfs", "Each correlation", .product(fileExtension: "ecsv")),
        ],
        usualSeconds: 5...60,
        cautions: [.noErrorColumn, .mixedMedia, .mediumUnknownAmongKnown, .notInFrame, .mixedFrames, .mixedCorrections],
        telling: "span")

    public static let templateRedshift = AnalysisDescriptor(
        id: "spec_template_redshift",
        version: "1.2.0",
        title: "Template redshift",
        summary: "Finds a spectrum's redshift from the quasar, galaxy or star in CADC's archive that it looks most like.",
        method: "The spectrum and a small library of real spectra from CADC on one logarithmic grid, continua taken off and strong lines softened; each template's best amplitude fitted at every redshift, weighted by the spectrum's σ; σ from the fit's curvature, or from the scatter between stretches of the spectrum when that is well beyond it, with the library's own 250 km/s added",
        area: .spectrum,
        engine: .canfar(needs: ["numpy", "scipy", "astropy"], runs: .session, calls: "template_redshift"),
        // The library's rest range (templates/index.json) and the recipe's LEAST_Z; a test holds both to them.
        inputs: .init(.spectrum, band: .optional, absoluteAxis: true,
                      reach: .init(rest: 1115.3e-10...10486.5e-10, leastZ: -0.005, zmax: "zmax")),
        parameters: [
            .init("templates", "Templates",
                  .choice([.init("all", "All"), .init("galaxy", "Galaxies"), .init("quasar", "Quasars and broad-line AGN"),
                           .init("star", "Stars")], default: "all"),
                  help: "Stars are only tried near rest, galaxies to z 1.5, quasars as far as you ask."),
            .init("zmax", "Largest redshift", .number(unit: .none, range: 0.01...7, default: 2),
                  help: "How far to look. Further finds more, and more chance matches."),
            .init("telluric", "Leave out telluric bands", .flag(default: true),
                  help: "The atmosphere's bands stay at rest at the observatory; a spectrum taken from space has none."),
        ],
        outputs: [
            .init("z", "Redshift", .value(.redshift)),
            .init("template", "Closest template", .text),
            .init("peak", "Correlation peak", .value(.none)),
            .init("fitSigma", "σ from the fit", .value(.redshift), optional: true, uncertainty: true),
            .init("stretchSigma", "σ between stretches", .value(.redshift), optional: true, uncertainty: true),
            .init("alternatives", "Next-best redshifts", .text, optional: true),
            .init("score", "How well each redshift fits", .series),
            .init("spectrum", "The spectrum at rest", .series),
            .init("match", "The template at this redshift", .series),
            .init("candidates", "The best redshifts and their templates", .product(fileExtension: "ecsv")),
            .init("comparison", "The spectrum and the template at rest", .product(fileExtension: "ecsv")),
        ],
        usualSeconds: 5...60,
        cautions: [.noErrorColumn, .mediumUnknown], telling: "z")
}

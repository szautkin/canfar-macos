// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// A recipe's warning in the person's language (plan 55): said by its
/// analysis and code — `noErrorColumn` means another thing in each recipe —
/// with its numbers, as a parameter's problem is. One this build does not
/// know, or without the numbers it needs, is said in the recipe's English,
/// which is what tools give.
enum AnalysisWarnings {
    /// `names`: the run's sources as the person tells them apart, in its
    /// order; a warning about one names it (plan 59 2.2), else "Spectrum 2".
    static func said(_ note: AnalysisEnvelope.Note, analysis: String, names: [String] = []) -> String {
        func count(_ name: String) -> Int? { note.number(name).flatMap { Int(exactly: $0.rounded()) } }
        func source(_ index: Int) -> String {
            names.indices.contains(index - 1) ? names[index - 1] : String(localized: "Spectrum \(index)")
        }
        func share(_ name: String) -> String? {
            note.number(name).map { $0.formatted(.percent.precision(.fractionLength(0))) }
        }
        switch (analysis, note.code) {
        case (_, "seriesBinned"):
            if let points = count("points") {
                return String(localized: "Each curve is binned to \(points) points, so the answer fits.")
            }
        case (_, "noSigma"):
            if case .string(let name)? = note.args?["name"] {
                return String(localized: "\(name) has no usable σ.")
            }
        case ("spec_fit_line_profile", "noErrorColumn"):
            return String(localized: "The spectrum has no error column: each σ comes from the scatter around the fit, and χ²ᵣ is 1 by construction.")
        case ("spec_fit_line_profile", "monteCarloFailures"):
            if let failed = count("failed"), let draws = count("draws") {
                return String(localized: "\(failed) of \(draws) Monte Carlo refits did not converge; each σ comes from the rest.")
            }
        case ("spec_fit_line_profile", "narrowerThanSampling"):
            if let component = count("component") {
                return String(localized: "Component \(component)'s FWHM is under 2.5 channels: it may be unresolved.")
            }
        case ("spec_fit_line_profile", "poorFit"):
            if let chi2r = note.number("chi2r"), let factor = note.number("factor") {
                let misfit = String(format: "%.3g", chi2r), widened = String(format: "%.3g", factor)
                return String(localized: "The model does not describe this line within its errors (χ²ᵣ \(misfit)): σ is widened by \(widened).")
            }
        case ("spec_fit_line_profile", "poorFitErrorsKept"):
            if let chi2r = note.number("chi2r") {
                let misfit = String(format: "%.3g", chi2r)
                return String(localized: "The model does not describe this line within its errors (χ²ᵣ \(misfit)): σ is the errors' alone, as asked.")
            }
        case ("spec_fit_line_profile", "errorsTooLarge"):
            if let chi2r = note.number("chi2r") {
                let misfit = String(format: "%.3g", chi2r)
                return String(localized: "The errors look too large for this line (χ²ᵣ \(misfit)).")
            }
        case ("spec_normalize_continuum", "tooFewContinuumPoints"):
            return String(localized: "Clipping would leave too few points to fit: the continuum is the one before it.")
        case ("spec_normalize_continuum", "noErrorColumn"):
            return String(localized: "The spectrum has no error column: the clipping σ is the scatter of the continuum points.")
        case ("spec_normalize_continuum", "continuumNotPositive"):
            if let points = count("points") {
                return String(localized: "The continuum is zero or negative at \(points) points: the normalized spectrum is left out there.")
            }
        case ("spec_normalize_continuum", "fewContinuumPoints"):
            if let taken = share("fraction") {
                return String(localized: "Only \(taken) of the spectrum was taken as continuum: lines may fill the band, or the spacing may be too fine.")
            }
        case ("spec_stack_epochs", "partialOverlap"):
            if let lower = note.number("lower"), let upper = note.number("upper"), let lost = share("lost") {
                let from = NumberText.said(lower), to = NumberText.said(upper)
                return String(localized: "The spectra cover different stretches: the stack is where all of them do, from \(from) to \(to); \(lost) of one is left out.")
            }
        case ("spec_stack_epochs", "notScaled"):
            if let spectrum = count("spectrum") {
                return String(localized: "\(source(spectrum)) could not be scaled to the first: it is stacked as it is.")
            }
        case ("spec_stack_epochs", "mixedMedia"):
            return String(localized: "These spectra are in air and in vacuum: they are put in vacuum.")
        case ("spec_stack_epochs", "notCorrected"):
            if let spectrum = count("spectrum") {
                return String(localized: "\(source(spectrum)) is not in a frame and cannot be corrected: its time, position or observatory is not known. It is stacked as it is.")
            }
        case ("spec_stack_epochs", "mixedFrames"):
            return String(localized: "These epochs are corrected to different frames: heliocentric and barycentric differ by up to 13 m/s.")
        case ("spec_stack_epochs", "noErrorColumn"):
            return String(localized: "A spectrum has no error column: the stack is the plain mean, with no σ.")
        case ("spec_template_redshift", "noErrorColumn"):
            return String(localized: "The spectrum has no error column: every channel counts the same.")
        case ("spec_template_redshift", "mediumUnknown"):
            return String(localized: "The spectrum does not say whether it is in air or vacuum: its redshift may be off by 0.0003.")
        case ("spec_template_redshift", "notAllTried"):
            if let low = note.number("low"), let high = note.number("high") {
                let from = String(format: "%.3g", low), to = String(format: "%.3g", high)
                return String(localized: "Only redshifts from \(from) to \(to) were tried: outside them, no template covers half of this spectrum.")
            }
        case ("spec_template_redshift", "shortUltraviolet"):
            return String(localized: "This is a short stretch of the ultraviolet, where the library is thin: in checks with its own spectra, more than one redshift in three was wrong. Confirm it with a line you know, or use a longer spectrum.")
        case ("spec_template_redshift", "atEdge"):
            if let z = note.number("z") {
                let shown = String(format: "%.4g", z)
                return String(localized: "The best match is at the edge of the range, z \(shown): widen it.")
            }
        case ("spec_template_redshift", "scatterAcrossSpectrum"):
            if let scatter = note.number("scatter") {
                let shown = String(format: "%.3g", scatter)
                return String(localized: "The redshift differs across the spectrum by more than the fit allows: its σ includes that scatter, \(shown).")
            }
        case ("spec_template_redshift", "weakMatch"):
            if let peak = note.number("peak") {
                let height = peak.formatted(.number.precision(.fractionLength(2)))
                return String(localized: "The best template correlates weakly with the spectrum (peak \(height)): its redshift may mean little.")
            }
        case ("spec_template_redshift", "ambiguous"):
            if let z = note.number("z") {
                let shown = String(format: "%.4g", z)
                return String(localized: "Another redshift, z \(shown), fits nearly as well: look at both.")
            }
        case ("spec_radial_velocity", "noErrorColumn"):
            return String(localized: "A spectrum has no error column: each σ comes from the shape of its correlation.")
        case ("spec_radial_velocity", "mediumUnknown"):
            return String(localized: "Some spectra do not say whether they are in air or vacuum, and others do: their velocities may be off by 83 km/s.")
        case ("spec_radial_velocity", "mixedFrames"):
            return String(localized: "The spectra are in different frames: heliocentric and barycentric differ by up to 13 m/s.")
        case ("spec_radial_velocity", "notCorrected"):
            if let spectrum = count("spectrum") {
                return String(localized: "\(source(spectrum)) has no barycentric correction: its time, position or observatory is not known.")
            }
        case ("spec_radial_velocity", "scatterAcrossSpectrum"):
            if let spectrum = count("spectrum"), let scatter = note.number("scatter"), let errors = note.number("errors") {
                let between = String(format: "%.3g", scatter), from = String(format: "%.3g", errors)
                return String(localized: "The velocity of \(source(spectrum)) differs across the spectrum by more than its errors allow: its σ is from that scatter, \(between) km/s, not the errors' \(from).")
            }
        case ("spec_radial_velocity", "peakAtEdge"):
            if let spectrum = count("spectrum") {
                return String(localized: "The best match of \(source(spectrum)) is at or beyond the edge of the reach: widen it.")
            }
        case ("spec_radial_velocity", "weakPeak"):
            if let spectrum = count("spectrum"), let peak = note.number("peak") {
                let height = peak.formatted(.number.precision(.fractionLength(2)))
                return String(localized: "\(source(spectrum)) correlates weakly with the first (peak \(height)): its velocity may mean little.")
            }
        // Line moments (plan 66 P1).
        case ("spec_line_moments", "noErrorColumn"):
            return String(localized: "The spectrum has no error column and no rms was given: the moments come without σ. Give the channel rms.")
        case ("spec_line_moments", "clipWithoutSigma"):
            return String(localized: "The clip needs each channel's σ: every channel is used.")
        case ("spec_line_moments", "lineCut"):
            return String(localized: "The window's first or last channel is above 3σ: the window cuts the line, and the moments miss its wing. Widen the band.")
        case ("spec_line_moments", "notDetected"):
            if let snr = note.number("snr") {
                let shown = snr.formatted(.number.precision(.fractionLength(1)))
                return String(localized: "Moment 0 is \(shown)σ: no line is detected at 3σ, and its centroid and dispersion are not given.")
            }
        case ("spec_line_moments", "noCentroid"):
            return String(localized: "Too few channels are above the clip for a centroid.")
        case ("spec_line_moments", "noDispersion"):
            return String(localized: "The weighted spread is not positive: the noise in the window's wings outweighs the line. Narrow the band, or set a clip.")
        case ("spec_line_moments", "absorptionLine"):
            return String(localized: "Moment 0 is negative: this looks like an absorption feature. Line moments is for emission lines; Peak and clip target positive flux.")
        case ("spec_line_moments", "notOnZero"):
            // Plan 68 T2: a continuum under the window.
            if let level = note.number("level") {
                let shown = String(format: "%.3g", level)
                var unit = ""
                if case .string(let text)? = note.args?["unit"] { unit = MeasuredText.unit(text) }
                let at = unit.isEmpty ? shown : "\(shown) \(unit)"
                return String(localized: "The window's ends are at about \(at), not at zero: the moments are of a line on a zero baseline. Take the baseline or the continuum off first (Baseline; then run on its Subtracted spectrum).")
            }
        // Baseline (plan 66 P2, plan 68 T1, T4, T8).
        case ("spec_baseline", "fewFitted"):
            if let fitted = count("count"), let of = count("of") {
                // As the recipe writes them: 1201, not 1,201.
                let some = String(fitted), all = String(of)
                return String(localized: "Only \(some) of \(all) channels are fitted: the baseline is drawn from little of the spectrum.")
            }
        case ("spec_baseline", "emptyWindow"):
            if let lower = note.number("lower"), let upper = note.number("upper") {
                let from = NumberText.said(lower), to = NumberText.said(upper)
                return String(localized: "The window \(from)–\(to) holds none of the spectrum's channels: nothing is left out for it.")
            }
        case ("spec_baseline", "curvedWithoutWindows"):
            if let order = count("order") {
                return String(localized: "An order of \(order) with no line windows can follow a broad line: give the windows, or lower the order.")
            }
        case ("spec_baseline", "tooFewChannels"):
            return String(localized: "Clipping would leave too few channels to fit: the baseline is the one before it.")
        case ("spec_baseline", "notSettled"):
            if let rounds = count("rounds") {
                return String(localized: "The clipping did not settle in \(rounds) rounds: give the line windows.")
            }
        default:
            break
        }
        return note.text
    }
}

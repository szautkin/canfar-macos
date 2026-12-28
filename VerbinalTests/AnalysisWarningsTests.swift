// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import VerbinalKit
import XCTest
@testable import Verbinal

/// A recipe's warnings in the person's language (plan 55, from the live
/// check of 2026-11-10: they were shown in the recipe's English). In
/// English, the app's words are the recipe's, number for number — what
/// tools give; a warning it does not know, or without its numbers, is the
/// recipe's English.
final class AnalysisWarningsTests: XCTestCase {
    private func note(_ code: String, _ text: String, _ args: [String: JSONValue]? = nil) -> AnalysisEnvelope.Note {
        .init(code: code, text: text, args: args)
    }

    func testInEnglishTheAppSaysWhatTheRecipeSays() {
        let recipes: [(String, AnalysisEnvelope.Note)] = [
            ("spec_fit_line_profile", note("noErrorColumn", "The spectrum has no error column: each σ comes from the scatter around the fit, and χ²ᵣ is 1 by construction.")),
            ("spec_fit_line_profile", note("monteCarloFailures", "3 of 200 Monte Carlo refits did not converge; each σ comes from the rest.",
                                           ["failed": .int(3), "draws": .int(200)])),
            ("spec_fit_line_profile", note("narrowerThanSampling", "Component 2's FWHM is under 2.5 channels: it may be unresolved.",
                                           ["component": .int(2)])),
            ("spec_fit_line_profile", note("poorFit", "The model does not describe this line within its errors (χ²ᵣ 667): σ is widened by 25.8.",
                                           ["chi2r": .double(666.7), "factor": .double(25.82)])),
            ("spec_fit_line_profile", note("poorFitErrorsKept", "The model does not describe this line within its errors (χ²ᵣ 667): σ is the errors' alone, as asked.",
                                           ["chi2r": .double(666.7), "factor": .double(1)])),
            ("spec_fit_line_profile", note("errorsTooLarge", "The errors look too large for this line (χ²ᵣ 0.0102).", ["chi2r": .double(0.0102)])),
            ("spec_stack_epochs", note("mixedMedia", "These spectra are in air and in vacuum: they are put in vacuum.")),
            ("spec_stack_epochs", note("notCorrected", "Spectrum 2 is not in a frame and cannot be corrected: its time, position or observatory is not known. It is stacked as it is.",
                                       ["spectrum": .int(2)])),
            ("spec_stack_epochs", note("mixedFrames", "These epochs are corrected to different frames: heliocentric and barycentric differ by up to 13 m/s.")),
            ("spec_normalize_continuum", note("tooFewContinuumPoints", "Clipping would leave too few points to fit: the continuum is the one before it.")),
            ("spec_normalize_continuum", note("noErrorColumn", "The spectrum has no error column: the clipping σ is the scatter of the continuum points.")),
            ("spec_normalize_continuum", note("continuumNotPositive", "The continuum is zero or negative at 12 points: the normalized spectrum is left out there.",
                                              ["points": .int(12)])),
            ("spec_normalize_continuum", note("fewContinuumPoints", "Only 12% of the spectrum was taken as continuum: lines may fill the band, or the spacing may be too fine.",
                                              ["fraction": .double(0.12)])),
            ("spec_stack_epochs", note("partialOverlap", "The spectra cover different stretches: the stack is where all of them do, from 6540 to 6620; 33% of one is left out.",
                                       ["lower": .double(6540), "upper": .double(6620), "lost": .double(1.0 / 3)])),
            ("spec_stack_epochs", note("notScaled", "Spectrum 2 could not be scaled to the first: it is stacked as it is.", ["spectrum": .int(2)])),
            ("spec_stack_epochs", note("noErrorColumn", "A spectrum has no error column: the stack is the plain mean, with no σ.")),
            ("spec_stack_epochs", note("seriesBinned", "Each curve is binned to 512 points, so the answer fits.", ["points": .int(512)])),
            ("spec_radial_velocity", note("noErrorColumn", "A spectrum has no error column: each σ comes from the shape of its correlation.")),
            ("spec_radial_velocity", note("mediumUnknown", "Some spectra do not say whether they are in air or vacuum, and others do: their velocities may be off by 83 km/s.")),
            ("spec_radial_velocity", note("mixedFrames", "The spectra are in different frames: heliocentric and barycentric differ by up to 13 m/s.")),
            ("spec_radial_velocity", note("notCorrected", "Spectrum 2 has no barycentric correction: its time, position or observatory is not known.", ["spectrum": .int(2)])),
            ("spec_radial_velocity", note("scatterAcrossSpectrum", "The velocity of Spectrum 2 differs across the spectrum by more than its errors allow: its σ is from that scatter, 0.163 km/s, not the errors' 0.000712.",
                                          ["spectrum": .int(2), "scatter": .double(0.163), "errors": .double(0.000712)])),
            ("spec_radial_velocity", note("peakAtEdge", "The best match of Spectrum 2 is at or beyond the edge of the reach: widen it.", ["spectrum": .int(2)])),
            ("spec_radial_velocity", note("weakPeak", "Spectrum 2 correlates weakly with the first (peak 0.12): its velocity may mean little.",
                                          ["spectrum": .int(2), "peak": .double(0.12)])),
            ("spec_template_redshift", note("noErrorColumn", "The spectrum has no error column: every channel counts the same.")),
            ("spec_template_redshift", note("mediumUnknown", "The spectrum does not say whether it is in air or vacuum: its redshift may be off by 0.0003.")),
            ("spec_template_redshift", note("notAllTried", "Only redshifts from 0 to 0.13 were tried: outside them, no template covers half of this spectrum.",
                                            ["low": .double(0), "high": .double(0.13012)])),
            ("spec_template_redshift", note("shortUltraviolet", "This is a short stretch of the ultraviolet, where the library is thin: in checks with its own spectra, more than one redshift in three was wrong. Confirm it with a line you know, or use a longer spectrum.")),
            ("spec_template_redshift", note("atEdge", "The best match is at the edge of the range, z 1.234: widen it.", ["z": .double(1.234)])),
            ("spec_template_redshift", note("scatterAcrossSpectrum", "The redshift differs across the spectrum by more than the fit allows: its σ includes that scatter, 0.00123.",
                                            ["scatter": .double(0.00123)])),
            ("spec_template_redshift", note("weakMatch", "The best template correlates weakly with the spectrum (peak 0.12): its redshift may mean little.",
                                            ["peak": .double(0.12)])),
            ("spec_template_redshift", note("ambiguous", "Another redshift, z 0.4321, fits nearly as well: look at both.", ["z": .double(0.4321)])),
        ]
        for (analysis, warning) in recipes {
            // Said from its code and numbers alone: a warning the app does not know keeps its text, "x" here.
            XCTAssertEqual(AnalysisWarnings.said(note(warning.code, "x", warning.args), analysis: analysis), warning.text,
                           "\(analysis) \(warning.code)")
        }
    }

    /// Plan 66 P1: the moments recipe's warnings are the app's own words —
    /// the recipe's English word for word, so they can be put in French —
    /// not its text passed through ("x" here).
    func testTheMomentsWarningsAreTheAppsOwnWords() {
        let expected: [(AnalysisEnvelope.Note, String)] = [
            (note("noErrorColumn", "x"), "The spectrum has no error column and no rms was given: the moments come without σ. Give the channel rms."),
            (note("clipWithoutSigma", "x"), "The clip needs each channel's σ: every channel is used."),
            (note("lineCut", "x"), "The window's first or last channel is above 3σ: the window cuts the line, and the moments miss its wing. Widen the band."),
            (note("notDetected", "x", ["snr": .double(2.4)]),
             "Moment 0 is 2.4σ: no line is detected at 3σ, and its centroid and dispersion are not given."),
            (note("noCentroid", "x"), "Too few channels are above the clip for a centroid."),
            (note("noDispersion", "x"), "The weighted spread is not positive: the noise in the window's wings outweighs the line. Narrow the band, or set a clip."),
            (note("absorptionLine", "x"), "Moment 0 is negative: this looks like an absorption feature. Line moments is for emission lines; Peak and clip target positive flux."),
        ]
        for (warning, english) in expected {
            XCTAssertEqual(AnalysisWarnings.said(warning, analysis: "spec_line_moments"), english, warning.code)
        }
    }

    /// Plan 68 T1, T2, T4, T8: Baseline's warnings and Line moments' off
    /// zero are the app's own words — the recipe's English, number for
    /// number, as the recipe writes them — so they can be put in French; an
    /// older run's, without its numbers, is the recipe's English.
    func testBaselineAndOffZeroWarningsAreTheAppsOwnWords() {
        let expected: [(String, AnalysisEnvelope.Note, String)] = [
            ("spec_baseline", note("fewFitted", "x", ["count": .int(100), "of": .int(1201)]),
             "Only 100 of 1201 channels are fitted: the baseline is drawn from little of the spectrum."),
            ("spec_baseline", note("emptyWindow", "x", ["lower": .double(654.5), "upper": .double(656)]),
             "The window 654.5–656 holds none of the spectrum's channels: nothing is left out for it."),
            ("spec_baseline", note("curvedWithoutWindows", "x", ["order": .int(3)]),
             "An order of 3 with no line windows can follow a broad line: give the windows, or lower the order."),
            ("spec_baseline", note("notSettled", "x", ["rounds": .int(20)]),
             "The clipping did not settle in 20 rounds: give the line windows."),
            ("spec_line_moments", note("notOnZero", "x", ["level": .double(1.00213), "unit": .string("K")]),
             "The window's ends are at about 1 K, not at zero: the moments are of a line on a zero baseline. Take the baseline or the continuum off first (Baseline; then run on its Subtracted spectrum)."),
            ("spec_line_moments", note("notOnZero", "x", ["level": .double(0.998), "unit": .string("")]),
             "The window's ends are at about 0.998, not at zero: the moments are of a line on a zero baseline. Take the baseline or the continuum off first (Baseline; then run on its Subtracted spectrum)."),
        ]
        for (analysis, warning, english) in expected {
            XCTAssertEqual(AnalysisWarnings.said(warning, analysis: analysis), english, "\(analysis) \(warning.code)")
        }
        XCTAssertEqual(AnalysisWarnings.said(note("fewFitted", "Only 3 of 9 channels are fitted: …", [:]), analysis: "spec_baseline"),
                       "Only 3 of 9 channels are fitted: …", "kept before its numbers were given: the recipe's English")
    }

    /// Plan 59 2.2 (U3): a warning about one spectrum names it, as the person tells it apart.
    func testAWarningAboutOneSourceNamesIt() {
        let names = ["Betelgeuse · 2012-09-26", "Betelgeuse · 2013-01-02"]
        XCTAssertEqual(AnalysisWarnings.said(note("peakAtEdge", "x", ["spectrum": .int(2)]), analysis: "spec_radial_velocity", names: names),
                       "The best match of Betelgeuse · 2013-01-02 is at or beyond the edge of the reach: widen it.")
        XCTAssertEqual(AnalysisWarnings.said(note("peakAtEdge", "x", ["spectrum": .int(3)]), analysis: "spec_radial_velocity", names: names),
                       "The best match of Spectrum 3 is at or beyond the edge of the reach: widen it.", "not one of them: its number")
    }

    func testOneCodeIsSaidAsItsAnalysisMeansIt() {
        let fit = AnalysisWarnings.said(note("noErrorColumn", "x"), analysis: "spec_fit_line_profile")
        let stack = AnalysisWarnings.said(note("noErrorColumn", "x"), analysis: "spec_stack_epochs")
        XCTAssertNotEqual(fit, stack)
        XCTAssertTrue(stack.contains("plain mean"), stack)
    }

    func testWhatItDoesNotKnowIsTheRecipesEnglish() {
        XCTAssertEqual(AnalysisWarnings.said(note("somethingNew", "A new recipe's words."), analysis: "spec_stack_epochs"),
                       "A new recipe's words.")
        XCTAssertEqual(AnalysisWarnings.said(note("notScaled", "Spectrum 2 could not…"), analysis: "spec_stack_epochs"),
                       "Spectrum 2 could not…", "an older run's warning, without its numbers")
        XCTAssertEqual(AnalysisWarnings.said(note("noSigma", "fwhm_1 has no usable σ (nan).", ["name": .string("fwhm_1")]),
                                             analysis: "spec_fit_line_profile"), "fwhm_1 has no usable σ.")
    }
}

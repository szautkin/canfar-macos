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
    static func said(_ note: AnalysisEnvelope.Note, analysis: String) -> String {
        func count(_ name: String) -> Int? { note.number(name).map { Int($0.rounded()) } }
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
                let from = AnalysisTools.number(lower), to = AnalysisTools.number(upper)
                return String(localized: "The spectra cover different stretches: the stack is where all of them do, from \(from) to \(to); \(lost) of one is left out.")
            }
        case ("spec_stack_epochs", "notScaled"):
            if let spectrum = count("spectrum") {
                return String(localized: "Spectrum \(spectrum) could not be scaled to the first: it is stacked as it is.")
            }
        case ("spec_stack_epochs", "noErrorColumn"):
            return String(localized: "A spectrum has no error column: the stack is the plain mean, with no σ.")
        default:
            break
        }
        return note.text
    }
}

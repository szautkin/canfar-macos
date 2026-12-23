// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// Every sentence of a caution or a remedy, by code — `<analysis>.<code>`
/// where it differs by analysis — as an English template with `%@` for each
/// named arg in order. The tools read the English; the app looks the
/// template up in its strings for the person's language, and a test holds
/// each one to its French.
public enum AnalysisWording {
    public struct Wording: Sendable, Equatable {
        public let template: String
        /// The args that fill its `%@`, in order.
        public let args: [String]

        public init(_ template: String, _ args: [String] = []) {
            self.template = template
            self.args = args
        }
    }

    public static let cautions: [String: Wording] = [
        "spec_fit_line_profile.noErrorColumn": .init(
            "%@ has no error column: each σ comes from the scatter around the fit, and χ²ᵣ is 1 by construction.", ["name"]),
        "spec_normalize_continuum.noErrorColumn": .init(
            "%@ has no error column: the clipping σ is the scatter of the continuum points.", ["name"]),
        "spec_stack_epochs.noErrorColumn": .init(
            "%@ has no error column: the stack is the plain mean, with no σ.", ["name"]),
        "spec_radial_velocity.noErrorColumn": .init(
            "%@ has no error column: its σ comes from the shape of its correlation.", ["name"]),
        "spec_template_redshift.noErrorColumn": .init(
            "%@ has no error column: every channel counts the same.", ["name"]),
        "spec_line_moments.noErrorColumn": .init(
            "%@ has no error column: give the channel rms, or the moments come without σ.", ["name"]),
        "spec_baseline.noErrorColumn": .init(
            "%@ has no error column: every channel weighs the same, and the subtracted spectrum's σ is the rms.", ["name"]),
        "spec_line_moments.normalizedFlux": .init(
            "%@ is normalized: its continuum is at 1, and Line moments measures a line on a zero baseline.", ["name"]),
        "spec_line_moments.notOnZero": .init(
            "%@'s band ends are at about %@, not at zero: Line moments measures a line on a zero baseline. Take the baseline off first (Baseline; then run on its Subtracted spectrum).", ["name", "level"]),
        "spec_radial_velocity.mediumUnknown": .init(
            "%@ does not say whether it is in air or vacuum, and the others do: its velocity may be off by 83 km/s.", ["name"]),
        "spec_template_redshift.mediumUnknown": .init(
            "%@ does not say whether it is in air or vacuum: its redshift may be off by 0.0003.", ["name"]),
        "spec_stack_epochs.mediumUnknown": .init(
            "%@ does not say whether it is in air or vacuum, and the others do: it is stacked as it is.", ["name"]),
        // Media and frames (plan 59 1.3, 1.4).
        "mixedMedia": .init("These spectra are in air and in vacuum: they are put in vacuum."),
        "notInFrame": .init("%@ is not in a frame and cannot be corrected: its time, position or observatory is not known.", ["name"]),
        "mixedFrames": .init("These epochs are corrected to different frames: heliocentric and barycentric differ by up to 13 m/s."),
        "mixedCorrections": .init("%@ is as observed, and others are already corrected: their velocities cannot be compared as they are.", ["name"]),
        "bandLeftSelected": .init("A band is selected, %@, and this runs on the whole spectrum.", ["band"]),
    ]

    /// What stops a run before it is sent (plan 65).
    public static let refusals: [String: Wording] = [
        "bandMissesSource": .init("The band, %@, holds none of %@'s points, which cover %@.", ["band", "name", "extent"]),
        "windowsMissSource": .init("None of the windows, %@, holds any of %@'s points, which cover %@: fitted through the line, it would be no baseline. Give the windows over its lines.",
                                   ["windows", "name", "extent"]),
        "notOneAxis": .init("%@ is on a velocity axis and %@ is not: they cannot be put on one axis.", ["name", "other"]),
        "noSharedStretch": .init("These spectra share no stretch of the axis: %@ covers %@, and %@ covers %@.",
                                 ["name", "extent", "other", "otherExtent"]),
        "noSharedStretch.several": .init("These spectra share no stretch of the axis: the earlier ones share %@, and %@ covers %@.",
                                         ["extent", "other", "otherExtent"]),
        "valueNotOnAxis": .init("%@ holds a value that has no place on %@'s axis.", ["parameter", "name"]),
        "spec_template_redshift.outOfReach": .init(
            "%@ covers %@; up to z %@, the templates reach only %@: none can be compared with it.", ["name", "extent", "zmax", "reach"]),
    ]

    public static let remedies: [String: Wording] = [
        "inAir": .init("It is in air"),
        "inVacuum": .init("It is in vacuum"),
        // Fit line profile (plan 59 1.2).
        "moreComponents": .init("Fit %@ components and run again", ["components"]),
        "voigt": .init("Fit a Voigt profile and run again"),
        "narrowBand": .init("Narrow the band to the line"),
        "errorsAlone": .init("Use the errors' σ as it is"),
        "widenSigma": .init("Widen σ by the misfit and run again"),
        "scatterSigma": .init("Use σ from the scatter"),
        // Media and frames (plan 59 1.3, 1.4).
        "asTheyAre": .init("Use them as they are"),
        "leaveOut": .init("Leave it out"),
        "correctOthers": .init("Correct the others"),
        "sayCorrected": .init("It is already %@", ["frame"]),
        // Radial velocity (plan 59 1.4).
        "widenReach": .init("Widen to %@ km/s and run again", ["reach"]),
        "useWholeSpectrum": .init("Use the whole spectrum"),
        "useSelectedBand": .init("Use this band"),
    ]

    /// `code`'s sentence for `analysis`, filled from `args` — `<code>.several`
    /// when the plain one names an arg they lack; nil when this build has no
    /// wording for it or an arg it needs is missing.
    public static func saying(_ table: [String: Wording], code: String, analysis: String,
                              args: [String: JSONValue]) -> AnalysisSaying? {
        for wording in [table["\(analysis).\(code)"] ?? table[code], table["\(code).several"]].compactMap({ $0 }) {
            let values = wording.args.compactMap { args[$0].flatMap(said) }
            if values.count == wording.args.count { return AnalysisSaying(wording.template, values) }
        }
        return nil
    }

    /// Every template, once: what the app's strings must hold in French.
    public static var texts: [String] {
        Array(Set((cautions.values.map(\.template) + refusals.values.map(\.template) + remedies.values.map(\.template)))).sorted()
    }

    /// A value as a sentence takes it: a number to six figures at most.
    static func said(_ value: JSONValue) -> String? {
        switch value {
        case .string(let text): text
        case .int(let number): String(number)
        case .double(let number): number.wholeText ?? String(format: "%.6g", number)
        case .bool(let flag): flag ? "true" : "false"
        default: nil
        }
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore

/// What can be known before a run from the sources as they are open, said
/// with what the person can do about it (plan 59 M2): its code, the facts it
/// names (`args`), the source it is about, and its remedies. The Inspector
/// shows the list above Run; `check_analysis` and each analysis tool's
/// answer give the same list for the same request, in the same order.
public struct AnalysisCaution: Codable, Sendable, Equatable {
    public let code: String
    /// Its English, for tools; the app says it from the wording, by code.
    public let text: String
    public let args: [String: JSONValue]
    /// The source it is about, by identity; nil when it is about them all.
    public let source: String?
    public let remedies: [AnalysisRemedy]

    public init(code: String, text: String, args: [String: JSONValue] = [:], source: String? = nil,
                remedies: [AnalysisRemedy] = []) {
        self.code = code
        self.text = text
        self.args = args
        self.source = source
        self.remedies = remedies
    }

    /// Its sentence for the person, from the wording of `analysis`'s code —
    /// a caution's, or a refusal's.
    public func saying(analysis: String) -> AnalysisSaying? {
        AnalysisWording.saying(AnalysisWording.cautions, code: code, analysis: analysis, args: args)
            ?? AnalysisWording.saying(AnalysisWording.refusals, code: code, analysis: analysis, args: args)
    }
}

/// The cautions of a request (plan 59 M2): one function from the descriptor,
/// the sources as they would be sent — the person's facts laid over what was
/// read — and the band. Which checks an analysis makes is its descriptor's
/// to say (`AnalysisDescriptor.cautions`); a new analysis that needs only
/// these checks is one value, and no `switch` is edited.
public enum AnalysisCautions {
    /// What can be known of a source before it is sent.
    public enum Check: String, Codable, Sendable, CaseIterable {
        /// A spectrum has no usable error column over the band.
        case noErrorColumn
        /// A spectrum does not say air or vacuum, and its answer depends on it.
        case mediumUnknown
        /// Some spectra say air or vacuum and others do not: they are
        /// compared, so the ones that do not can be off.
        case mediumUnknownAmongKnown
        /// Some are in air and some in vacuum: the air ones are put in vacuum.
        case mixedMedia
        /// A spectrum the analysis would put in a frame cannot be: its time,
        /// position or observatory is not known (the descriptor's `correctsFrames`).
        case notInFrame
        /// Spectra already in a frame are in different ones.
        case mixedFrames
        /// Frames are not corrected, and some are in one and others as
        /// observed: they cannot be compared as they are (plan 59 S6).
        case mixedCorrections
        /// A band is selected in the viewer, and an analysis that would take
        /// one runs on the whole spectrum (plan 59 2.8, U5): every analysis
        /// with an optional band checks it.
        case bandLeftSelected
        /// A spectrum's flux is normalized — its continuum at 1 — and the
        /// analysis measures a line on a zero baseline (plan 68 T2).
        case normalizedFlux
        /// Both ends of the band sit off zero, on one side: a continuum under
        /// the line, which a measure on a zero baseline takes for the line
        /// (QA 2026-11-14) — said before the run, by the recipe's own rule.
        case notOnZero

        /// The code its cautions carry.
        public var code: String {
            switch self {
            case .mediumUnknown, .mediumUnknownAmongKnown: "mediumUnknown"
            default: rawValue
            }
        }

        /// Whether it is of several spectra compared, which only an analysis
        /// of several, with their observations, can make.
        var comparesSpectra: Bool { ![.noErrorColumn, .mediumUnknown, .bandLeftSelected, .normalizedFlux, .notOnZero].contains(self) }
    }

    /// A source as a run would take it.
    public struct Source: Sendable, Equatable {
        public let identity: String
        /// How the person tells it from the others: its title, and what tells it apart.
        public let name: String
        /// The spectrum as it would be sent, the person's facts laid over it;
        /// nil for an image or photometry.
        public let spectrum: Spectrum1D?

        public init(identity: String, name: String, spectrum: Spectrum1D?) {
            self.identity = identity
            self.name = name
            self.spectrum = spectrum
        }
    }

    /// The cautions of running `descriptor` on `sources` over `band` with
    /// `parameters` (those set; the rest their defaults): by the order of
    /// its checks, then of the sources.
    /// `selected`: the band selected in the viewer, which a run with no band
    /// leaves aside.
    public static func cautions(for descriptor: AnalysisDescriptor, sources: [Source], band: AnalysisBand?,
                                parameters: [String: JSONValue] = [:], selected: AnalysisBand? = nil) -> [AnalysisCaution] {
        let context = Context(descriptor: descriptor, sources: sources, band: band, parameters: parameters, selected: selected)
        let checks = descriptor.cautions + (descriptor.inputs.band == .optional ? [.bandLeftSelected] : [])
        return checks.flatMap { check in cautions(check, context) }
    }

    private struct Context {
        let descriptor: AnalysisDescriptor
        let sources: [Source]
        let band: AnalysisBand?
        let parameters: [String: JSONValue]
        let selected: AnalysisBand?

        var analysis: String { descriptor.id }
        var spectra: [Source] { sources.filter { $0.spectrum != nil } }

        /// Whether the run would put spectra not in a frame in one.
        var corrects: Bool {
            guard let choice = descriptor.inputs.correctsFrames, let parameter = descriptor.parameter(choice.parameter) else { return false }
            return (try? parameter.checked(parameters[choice.parameter]).get()) == .string(choice.corrects)
        }
    }

    private static func cautions(_ check: Check, _ context: Context) -> [AnalysisCaution] {
        let spectra = context.spectra
        let analysis = context.analysis
        switch check {
        case .noErrorColumn:
            // The person gave each point's σ (plan 66: moments' rms): nothing is missing.
            if let given = context.descriptor.inputs.errorsParameter, context.parameters[given] != nil { return [] }
            return spectra.compactMap { source in
                // A band that holds none of its points is a refusal (`refusals`), not a lack of errors.
                guard let spectrum = source.spectrum, let range = inBand(spectrum, context.band),
                      spectrum.extent(over: range) != nil, !spectrum.hasUsableErrors(over: range) else { return nil }
                return caution(check, analysis: analysis, source: source)
            }
        case .normalizedFlux:
            return spectra.filter { $0.spectrum?.fluxUnit.saysNormalized == true }.map { caution(check, analysis: analysis, source: $0) }
        case .notOnZero:
            let rms = context.descriptor.inputs.errorsParameter.flatMap { context.parameters[$0]?.number }
            return spectra.compactMap { source -> AnalysisCaution? in
                // A normalized one is said so (normalizedFlux): one fact, said once.
                guard let spectrum = source.spectrum, !spectrum.fluxUnit.saysNormalized, let range = inBand(spectrum, context.band),
                      let level = offZero(spectrum, over: range, rms: rms) else { return nil }
                let unit = spectrum.fluxUnitText ?? spectrum.fluxUnit.label
                let args: [String: JSONValue] = ["name": .string(source.name), "level": .string(String(format: "%.3g", level) + (unit.isEmpty ? "" : " \(unit)"))]
                let text = AnalysisWording.saying(AnalysisWording.cautions, code: check.code, analysis: analysis, args: args)?.english
                    ?? "\(source.name): \(check.code)"
                return AnalysisCaution(code: check.code, text: text, args: args, source: source.identity)
            }
        case .mediumUnknown:
            return spectra.filter { $0.spectrum?.medium == .unknown }.map {
                caution(check, analysis: analysis, source: $0, remedies: sayMedium(of: $0))
            }
        case .mediumUnknownAmongKnown:
            let unknown = spectra.filter { $0.spectrum?.medium == .unknown }
            guard !unknown.isEmpty, unknown.count < spectra.count else { return [] }
            return unknown.map { caution(check, analysis: analysis, source: $0, remedies: sayMedium(of: $0)) }
        case .mixedMedia:
            let media = Set(spectra.compactMap(\.spectrum?.medium))
            guard media.contains(.air), media.contains(.vacuum) else { return [] }
            return [caution(check, analysis: analysis)]
        case .notInFrame:
            guard context.corrects else { return [] }
            // Leaving one out is a way only while enough remain to run (QA 2026-11-14).
            let canLeaveOne = context.sources.count - 1 >= context.descriptor.inputs.count.lowerBound
            return spectra.filter { $0.spectrum?.observation.canBeInAFrame == false }.map { source in
                var remedies = canLeaveOne ? [AnalysisRemedy(code: "leaveOut", text: wording("leaveOut"), leaveOut: [source.identity])] : []
                if let choice = context.descriptor.inputs.correctsFrames, case .choice(let options, _)? = context.descriptor.parameter(choice.parameter)?.kind,
                   let other = options.first(where: { $0.id != choice.corrects }) {
                    remedies.insert(AnalysisRemedy(code: "asTheyAre", text: wording("asTheyAre"), set: [choice.parameter: .string(other.id)]), at: 0)
                }
                return caution(check, analysis: analysis, source: source, remedies: remedies)
            }
        case .mixedFrames:
            let inFrames = Set(spectra.compactMap(\.spectrum?.observation.frameCorrection?.frame))
            guard inFrames.count > 1 else { return [] }
            return [caution(check, analysis: analysis)]
        case .bandLeftSelected:
            guard context.band == nil, let selected = context.selected else { return [] }
            // A band of these spectra, holding points of each: another spectrum's band is not theirs, and
            // "Use this band" would be refused (QA 2026-11-14).
            guard !spectra.isEmpty, spectra.allSatisfy({ source in
                guard let spectrum = source.spectrum, let range = selected.range(in: spectrum.spectralUnit) else { return false }
                return spectrum.extent(over: range) != nil
            }) else { return [] }
            // The band the line windows leave out is what it is selected for, not a band left aside.
            if leftOut(context).contains(where: { $0.covers(selected.lower...selected.upper) }) { return [] }
            let said = "\(MeasuredText.said(selected.lower, sigma: nil))–\(MeasuredText.said(selected.upper, sigma: nil)) \(MeasuredText.unit(selected.unit))"
            let args: [String: JSONValue] = ["band": .string(said)]
            let text = AnalysisWording.saying(AnalysisWording.cautions, code: check.code, analysis: analysis, args: args)?.english ?? said
            return [AnalysisCaution(code: check.code, text: text, args: args, remedies: [
                AnalysisRemedy(code: "useSelectedBand", text: wording("useSelectedBand"), band: .band(selected)),
            ])]
        case .mixedCorrections:
            guard !context.corrects, let choice = context.descriptor.inputs.correctsFrames else { return [] }
            let framed = spectra.compactMap(\.spectrum?.observation.frameCorrection?.frame)
            guard let frame = framed.first, framed.count < spectra.count else { return [] }
            return spectra.filter { $0.spectrum?.observation.frameCorrection == nil }.map { source in
                caution(check, analysis: analysis, source: source, remedies: [
                    AnalysisRemedy(code: "correctOthers", text: wording("correctOthers"),
                                   set: [choice.parameter: .string(choice.corrects)]),
                    AnalysisRemedy(code: "sayCorrected", text: AnalysisSaying(wording("sayCorrected"), [frame]).english,
                                   args: ["frame": .string(frame)],
                                   facts: [.init(source: source.identity, facts: SourceFacts(frame: SourceFacts.Frame(rawValue: frame)))]),
                ])
            }
        }
    }

    /// What stops a run before anything is sent (plan 65), said as a caution
    /// is, with no remedy: a band that holds none of a spectrum's points, and
    /// a spectrum wholly outside what the analysis's library can reach.
    /// `parametersUnit` is the unit its spectral parameters are in without a
    /// band; with one, they are in the band's.
    public static func refusals(for descriptor: AnalysisDescriptor, sources: [Source], band: AnalysisBand?,
                                parameters: [String: JSONValue] = [:], parametersUnit: String? = nil) -> [AnalysisCaution] {
        let analysis = descriptor.id
        // Spectra compared must be on one axis and share a stretch of it (QA 2026-11-14: a star in nm
        // and a radio cube in GHz, an echelle against a velocity cut, were offered as a stack).
        if descriptor.inputs.count.upperBound > 1, let apart = notOnOneAxis(sources, band: band, analysis: analysis) {
            return [apart]
        }
        return sources.compactMap { source -> AnalysisCaution? in
            guard let spectrum = source.spectrum, let range = inBand(spectrum, band) else { return nil }
            guard let extent = spectrum.extent(over: range) else {
                guard let band, let whole = spectrum.extent(over: nil) else { return nil }
                return refusal("bandMissesSource", analysis: analysis, source: source, args: [
                    "band": .string(said(band.lower...band.upper, MeasuredText.unit(band.unit))),
                    "name": .string(source.name),
                    "extent": .string(said(whole, spectrum.spectralUnit.label)),
                ])
            }
            // Windows to leave out, none over any of its points: fitted through the line, it is no
            // baseline. The recipe refused it, after a session ran it (QA 79, 79-P-1).
            let windowsUnit = band?.unit ?? parametersUnit
            let windows = leftOut(descriptor, parameters)
            if !windows.isEmpty, windows.allSatisfy({ holdsNone($0, unit: windowsUnit, spectrum, within: range) }) {
                let unit = windowsUnit.map { MeasuredText.unit($0) } ?? spectrum.spectralUnit.label
                return refusal("windowsMissSource", analysis: analysis, source: source, args: [
                    "windows": .string(windows.map { said($0, unit) }.joined(separator: ", ")),
                    "name": .string(source.name),
                    "extent": .string(said(extent, spectrum.spectralUnit.label)),
                ])
            }
            guard let reach = descriptor.inputs.reach, let z = zmax(of: reach, descriptor, parameters),
                  let lower = SpectralUnit.convert(extent.lowerBound, from: spectrum.spectralUnit, to: .metres),
                  let upper = SpectralUnit.convert(extent.upperBound, from: spectrum.spectralUnit, to: .metres) else { return nil }
            let reached = reach.observed(upTo: z)
            guard max(lower, upper) < reached.lowerBound || min(lower, upper) > reached.upperBound else { return nil }
            return refusal("outOfReach", analysis: analysis, source: source, args: [
                "name": .string(source.name),
                "extent": .string(said(extent, spectrum.spectralUnit.label)),
                "zmax": .double(z),
                "reach": .string(said((reached.lowerBound / 1e-10)...(reached.upperBound / 1e-10), SpectralUnit.angstroms.label)),
            ])
        }
    }

    /// Why spectra cannot be compared: one on a velocity axis and another
    /// not, or no stretch of the axis that all of them share; nil when they can.
    private static func notOnOneAxis(_ sources: [Source], band: AnalysisBand?, analysis: String) -> AnalysisCaution? {
        let spectra = sources.compactMap { source in source.spectrum.map { (source, $0) } }
        guard spectra.count > 1 else { return nil }
        if let velocity = spectra.first(where: { $0.1.spectralUnit.dimension == .velocity }),
           let other = spectra.first(where: { $0.1.spectralUnit.dimension != .velocity }) {
            return refusal("notOneAxis", analysis: analysis, source: velocity.0,
                           args: ["name": .string(velocity.0.name), "other": .string(other.0.name)])
        }
        var shared: ClosedRange<Double>?
        for (index, (source, spectrum)) in spectra.enumerated() {
            guard let range = inBand(spectrum, band), let extent = spectrum.extent(over: range),
                  let a = SpectralUnit.convert(extent.lowerBound, from: spectrum.spectralUnit, to: .metres),
                  let b = SpectralUnit.convert(extent.upperBound, from: spectrum.spectralUnit, to: .metres) else { continue }
            let here = min(a, b)...max(a, b)
            guard let before = shared else { shared = here; continue }
            guard before.overlaps(here) else {
                // What the ones before share, in the first one's unit: its own extent, with one before.
                let unit = spectra[0].1.spectralUnit
                let ends = [before.lowerBound, before.upperBound].compactMap { SpectralUnit.convert($0, from: .metres, to: unit) }
                return refusal("noSharedStretch", analysis: analysis, source: source, args: [
                    "name": .string(index == 1 ? spectra[0].0.name : "the spectra before it"),
                    "extent": .string(ends.count == 2 ? said(ends.min()!...ends.max()!, unit.label) : ""),
                    "other": .string(source.name),
                    "otherExtent": .string(said(extent, spectrum.spectralUnit.label)),
                ])
            }
            shared = max(before.lowerBound, here.lowerBound)...min(before.upperBound, here.upperBound)
        }
        return nil
    }

    /// Where a band's two ends sit, when both are off zero on one side — the
    /// median of the first and of the last k points, k = max(3, n / 20), each
    /// more than 3 × its σ/√k from zero — their mean; else nil. The recipe's
    /// own rule (`spec_line_moments.off_zero`), with σ from the errors or `rms`.
    static func offZero(_ spectrum: Spectrum1D, over range: ClosedRange<Double>?, rms: Double?) -> Double? {
        let withErrors = rms == nil && spectrum.hasUsableErrors(over: range)
        guard rms != nil || withErrors else { return nil }
        var points: [(x: Double, y: Double, sigma: Double)] = []
        for segment in spectrum.segments {
            for i in 0..<segment.count where range?.contains(segment.spectral[i]) ?? true {
                let y = segment.flux[i], sigma = rms ?? segment.uncertainty?[i] ?? .nan
                guard y.isFinite, sigma.isFinite, sigma > 0 else { continue }
                points.append((segment.spectral[i], y, sigma))
            }
        }
        points.sort { $0.x < $1.x }
        let n = points.count, k = max(3, n / 20)
        guard n >= 2 * k else { return nil }
        func median(_ values: [Double]) -> Double {
            let sorted = values.sorted()
            return sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
        }
        var ends: [Double] = []
        for part in [points.prefix(k), points.suffix(k)] {
            let level = median(part.map(\.y))
            let error = (part.map { $0.sigma * $0.sigma }.reduce(0, +) / Double(k)).squareRoot() / Double(k).squareRoot()
            guard abs(level) > 3 * error else { return nil }
            ends.append(level)
        }
        guard (ends[0] > 0) == (ends[1] > 0) else { return nil }
        return (ends[0] + ends[1]) / 2
    }

    /// The windows `context`'s parameters leave out of the axis, in the unit runs are set up in.
    private static func leftOut(_ context: Context) -> [ClosedRange<Double>] {
        leftOut(context.descriptor, context.parameters)
    }

    /// Whether `window`, in `unit` (the spectrum's when nil), holds none of
    /// the spectrum's points within `range`. One in a unit that cannot be put
    /// on its axis is not judged: nothing can be said of it here.
    private static func holdsNone(_ window: ClosedRange<Double>, unit: String?, _ spectrum: Spectrum1D,
                                  within range: ClosedRange<Double>?) -> Bool {
        let converted = unit.map { AnalysisBand(lower: window.lowerBound, upper: window.upperBound, unit: $0).range(in: spectrum.spectralUnit) }
            ?? window
        guard let converted else { return false }
        let lower = max(converted.lowerBound, range?.lowerBound ?? -.infinity)
        let upper = min(converted.upperBound, range?.upperBound ?? .infinity)
        guard lower <= upper else { return true }
        return spectrum.extent(over: lower...upper) == nil
    }

    private static func leftOut(_ descriptor: AnalysisDescriptor, _ parameters: [String: JSONValue]) -> [ClosedRange<Double>] {
        descriptor.parameters.flatMap { parameter -> [ClosedRange<Double>] in
            guard case .ranges(.spectral, _) = parameter.kind, case .array(let items)? = parameters[parameter.name] else { return [] }
            return items.compactMap { item in
                guard case .array(let ends) = item, ends.count == 2, let a = ends[0].number, let b = ends[1].number else { return nil }
                return min(a, b)...max(a, b)
            }
        }
    }

    /// The band in the spectrum's unit; the whole spectrum (`nil...`) without one.
    /// Nil when the band's unit is not a spectral one: nothing can be said of it here.
    private static func inBand(_ spectrum: Spectrum1D, _ band: AnalysisBand?) -> ClosedRange<Double>?? {
        guard let band else { return .some(nil) }
        return band.range(in: spectrum.spectralUnit).map { .some($0) }
    }

    /// The largest redshift a run tries: its parameter's value, or default.
    private static func zmax(of reach: AnalysisDescriptor.Reach, _ descriptor: AnalysisDescriptor,
                             _ parameters: [String: JSONValue]) -> Double? {
        guard let parameter = descriptor.parameter(reach.zmax), let value = try? parameter.checked(parameters[reach.zmax]).get() else { return nil }
        switch value {
        case .double(let z): return z
        case .int(let z): return Double(z)
        default: return nil
        }
    }

    /// "6560–6563 Å".
    private static func said(_ range: ClosedRange<Double>, _ unit: String) -> String {
        "\(MeasuredText.said(range.lowerBound, sigma: nil))–\(MeasuredText.said(range.upperBound, sigma: nil)) \(unit)"
    }

    private static func refusal(_ code: String, analysis: String, source: Source, args: [String: JSONValue]) -> AnalysisCaution {
        let text = AnalysisWording.saying(AnalysisWording.refusals, code: code, analysis: analysis, args: args)?.english
            ?? "\(source.name): \(code)"
        return AnalysisCaution(code: code, text: text, args: args, source: source.identity)
    }

    private static func wording(_ code: String) -> String { AnalysisWording.remedies[code]?.template ?? code }

    private static func caution(_ check: Check, analysis: String, source: Source? = nil,
                                remedies: [AnalysisRemedy] = []) -> AnalysisCaution {
        let args: [String: JSONValue] = source.map { ["name": .string($0.name)] } ?? [:]
        let text = AnalysisWording.saying(AnalysisWording.cautions, code: check.code, analysis: analysis, args: args)?.english
            ?? "\(source?.name ?? analysis): \(check.code)"
        return AnalysisCaution(code: check.code, text: text, args: args, source: source?.identity, remedies: remedies)
    }

    /// "It is in air", "It is in vacuum": the person says which (M4).
    private static func sayMedium(of source: Source) -> [AnalysisRemedy] {
        [(Spectrum1D.Medium.air, "inAir"), (.vacuum, "inVacuum")].map { medium, code in
            AnalysisRemedy(code: code, text: AnalysisWording.remedies[code]?.template ?? code,
                           facts: [.init(source: source.identity, facts: SourceFacts(medium: medium))])
        }
    }
}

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

    /// `code`'s sentence for `analysis`, filled from `args`; nil when this
    /// build has no wording for it or an arg it needs is missing.
    public static func saying(_ table: [String: Wording], code: String, analysis: String,
                              args: [String: JSONValue]) -> AnalysisSaying? {
        guard let wording = table["\(analysis).\(code)"] ?? table[code] else { return nil }
        var values: [String] = []
        for name in wording.args {
            guard let value = args[name].flatMap(said) else { return nil }
            values.append(value)
        }
        return AnalysisSaying(wording.template, values)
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
        case .double(let number): number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : String(format: "%.6g", number)
        case .bool(let flag): flag ? "true" : "false"
        default: nil
        }
    }
}

extension ClosedRange where Bound == Double {
    /// Whether it holds all of `other`, a hair wide: the same window
    /// converted twice is not off by its last digit.
    func covers(_ other: ClosedRange<Double>) -> Bool {
        let hair = Swift.max(abs(lowerBound), abs(upperBound), abs(other.lowerBound), abs(other.upperBound)) * 1e-9
        return lowerBound <= other.lowerBound + hair && upperBound >= other.upperBound - hair
    }
}

extension AnalysisBand {
    /// The band in `unit`, lower to higher (a band in Å becomes one in GHz), a
    /// hair wider than converted: 655 nm is 6550.000000000001 Å, and the point
    /// at its edge stays in. Nil when its unit is not a spectral one.
    public func range(in unit: SpectralUnit) -> ClosedRange<Double>? {
        guard let from = SpectralUnit.parse(self.unit) ?? SpectralUnit.unit(withID: self.unit),
              let a = SpectralUnit.convert(lower, from: from, to: unit),
              let b = SpectralUnit.convert(upper, from: from, to: unit) else { return nil }
        let hair = max(abs(a), abs(b)) * 1e-12
        return (min(a, b) - hair)...(max(a, b) + hair)
    }
}

extension Spectrum1D {
    /// The least and greatest of its points with a flux over `range` (nil:
    /// all), on its own axis; nil when there are none.
    public func extent(over range: ClosedRange<Double>?) -> ClosedRange<Double>? {
        var least = Double.infinity, most = -Double.infinity
        for segment in segments {
            for (x, flux) in zip(segment.spectral, segment.flux) where flux.isFinite && x.isFinite && range?.contains(x) ?? true {
                least = min(least, x)
                most = max(most, x)
            }
        }
        return least <= most ? least...most : nil
    }

    /// Whether its errors can weigh its points over `range` (nil: all): as
    /// the recipes read them, an error column mostly empty is none.
    public func hasUsableErrors(over range: ClosedRange<Double>?) -> Bool {
        var points = 0, usable = 0
        for segment in segments {
            for i in 0..<segment.count where range?.contains(segment.spectral[i]) ?? true && segment.flux[i].isFinite {
                points += 1
                if let sigma = segment.uncertainty?[i], sigma.isFinite, sigma > 0 { usable += 1 }
            }
        }
        return points > 0 && Double(usable) >= 0.5 * Double(points)
    }
}

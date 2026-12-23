// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
@testable import VerbinalKit
import XCTest

/// Cautions before a run and remedies (plan 59 M2, M3): what can be known of
/// the sources as they are open is said before Run, from the descriptor's
/// checks, with what the person can change; a remedy names only what its
/// analysis has, or the contract refuses the result that carries it.
final class AnalysisCautionTests: XCTestCase {
    private func source(_ name: String, medium: Spectrum1D.Medium = .vacuum, sigma: [Double]? = [0.1, 0.1, 0.1, 0.1]) -> AnalysisCautions.Source {
        let segment = Spectrum1D.Segment.make(spectral: [6560, 6561, 6562, 6563], flux: [1, 2, 3, 2], uncertainty: sigma)!
        let spectrum = Spectrum1D(spectralUnit: .angstroms, fluxUnit: .jansky, medium: medium, segments: [segment],
                                  provenance: .init(reader: "test", hdu: nil, detail: ""))!
        return .init(identity: "vos:\(name).fits", name: name, spectrum: spectrum)
    }

    func testASpectrumWithoutErrorsIsSaidBeforeTheRunInEachAnalysisWords() {
        let bare = source("Vega", sigma: nil)
        let fit = AnalysisCautions.cautions(for: SpectrumAnalyses.fitLineProfile, sources: [bare], band: nil)
        XCTAssertEqual(fit.map(\.code), ["noErrorColumn"])
        XCTAssertEqual(fit.first?.text, "Vega has no error column: each σ comes from the scatter around the fit, and χ²ᵣ is 1 by construction.")
        XCTAssertEqual(fit.first?.source, "vos:Vega.fits")
        XCTAssertEqual(AnalysisCautions.cautions(for: SpectrumAnalyses.templateRedshift, sources: [bare], band: nil).first?.text,
                       "Vega has no error column: every channel counts the same.")
        XCTAssertEqual(AnalysisCautions.cautions(for: SpectrumAnalyses.fitLineProfile, sources: [source("Vega")], band: nil), [])

        let mostlyEmpty = source("Deneb", sigma: [.nan, .nan, .nan, 0.1])
        XCTAssertEqual(AnalysisCautions.cautions(for: SpectrumAnalyses.fitLineProfile, sources: [mostlyEmpty], band: nil).map(\.code),
                       ["noErrorColumn"], "an error column mostly empty is none, as the recipes read it")
        let inBand = AnalysisBand(lower: 656.25, upper: 656.35, unit: "nm")
        XCTAssertEqual(AnalysisCautions.cautions(for: SpectrumAnalyses.fitLineProfile, sources: [mostlyEmpty], band: inBand), [],
                       "over the band, where it has its errors")
    }

    /// Plan 66 P1: moments take each channel's σ from the file, or from the
    /// rms the person gives; given, there is nothing to say.
    func testMomentsWithoutErrorsSayTheRmsGivesThem() {
        let moments = SpectrumAnalyses.lineMoments
        let bare = source("CO", sigma: nil)
        XCTAssertEqual(AnalysisCautions.cautions(for: moments, sources: [bare], band: nil).first?.text,
                       "CO has no error column: give the channel rms, or the moments come without σ.")
        XCTAssertEqual(AnalysisCautions.cautions(for: moments, sources: [bare], band: nil, parameters: ["rms": .double(0.05)]), [],
                       "the rms is each channel's σ")
        XCTAssertEqual(moments.inputs.errorsParameter, "rms")
    }

    /// Plan 68 T2: a normalized spectrum's continuum is at 1, and Line moments
    /// measures a line on a zero baseline: said before the run. A spectrum in
    /// K, or "relative" — which says nothing of where its continuum is — is not.
    func testMomentsOfANormalizedSpectrumAreSaidBeforeTheRun() throws {
        func spectrum(_ unit: FluxUnit) throws -> AnalysisCautions.Source {
            let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: [6560, 6561, 6562, 6563], flux: [1, 0.4, 0.5, 1],
                                                                uncertainty: [0.01, 0.01, 0.01, 0.01]))
            let made = try XCTUnwrap(Spectrum1D(spectralUnit: .angstroms, fluxUnit: unit, medium: .air, segments: [segment],
                                                provenance: .init(reader: "test", hdu: nil, detail: "")))
            return .init(identity: "vos:betelgeuse.fits", name: "Betelgeuse", spectrum: made)
        }
        let moments = SpectrumAnalyses.lineMoments
        let normalized = try XCTUnwrap(FluxUnit.parse("normalized"))
        let said = AnalysisCautions.cautions(for: moments, sources: [try spectrum(normalized)], band: nil)
        XCTAssertEqual(said.map(\.code), ["normalizedFlux"])
        XCTAssertEqual(said.first?.text, "Betelgeuse is normalized: its continuum is at 1, and Line moments measures a line on a zero baseline.")
        XCTAssertEqual(said.first?.source, "vos:betelgeuse.fits")
        let kelvin = try XCTUnwrap(FluxUnit.parse("K"))
        XCTAssertEqual(AnalysisCautions.cautions(for: moments, sources: [try spectrum(kelvin)], band: nil), [])
        XCTAssertEqual(AnalysisCautions.cautions(for: moments, sources: [try spectrum(.relative)], band: nil), [], "relative says nothing of 1")
        XCTAssertEqual(AnalysisCautions.cautions(for: SpectrumAnalyses.fitLineProfile, sources: [try spectrum(normalized)], band: nil), [],
                       "a fit takes its continuum with the line")
    }

    // MARK: - QA 2026-11-14

    /// A spectrum `name` of `count` points from `start` by `step` in `unit`, its flux `flux(x)`, σ 0.05 or none.
    private func made(_ name: String, unit: SpectralUnit, start: Double, step: Double, count: Int = 161, fluxUnit: FluxUnit = .jansky,
                      sigma: Bool = true, flux: (Double) -> Double = { _ in 1 }) throws -> AnalysisCautions.Source {
        let x = (0..<count).map { start + Double($0) * step }
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: x, flux: x.map(flux), uncertainty: sigma ? x.map { _ in 0.05 } : nil,
                                                            anyValue: unit.dimension == .velocity))
        let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: unit, fluxUnit: fluxUnit, medium: .vacuum, segments: [segment],
                                                provenance: .init(reader: "test", hdu: nil, detail: "")))
        return .init(identity: "vos:\(name)", name: name, spectrum: spectrum)
    }

    /// "A band is selected" is said of the spectra it holds points of: a
    /// radio window selected on a cube is not a star's (its Use this band was
    /// refused), and a band the line windows leave out is what they are for.
    func testABandLeftSelectedIsSaidOnlyOfTheSpectraItIsOf() throws {
        let star = try made("star", unit: .nanometres, start: 640, step: 0.2)
        let normalize = SpectrumAnalyses.normalizeContinuum
        let window = AnalysisBand(lower: 230.508, upper: 230.557, unit: "GHz")
        XCTAssertEqual(AnalysisCautions.cautions(for: normalize, sources: [star], band: nil, selected: window).map(\.code), [],
                       "the CO window holds none of the star")
        let own = AnalysisBand(lower: 650, upper: 660, unit: "nm")
        XCTAssertEqual(AnalysisCautions.cautions(for: normalize, sources: [star], band: nil, selected: own).map(\.code), ["bandLeftSelected"])

        let baseline = SpectrumAnalyses.baseline
        XCTAssertEqual(AnalysisCautions.cautions(for: baseline, sources: [star], band: nil,
                                                 parameters: ["exclude": .array([.array([.double(649.99999999), .double(660)])])],
                                                 selected: own).map(\.code), [],
                       "the band selected is the line window left out: the whole spectrum is what is meant")
        XCTAssertEqual(AnalysisCautions.cautions(for: baseline, sources: [star], band: nil,
                                                 parameters: ["exclude": .array([.array([.double(655), .double(657)])])],
                                                 selected: own).map(\.code), ["bandLeftSelected"], "a narrower window: still said")
    }

    /// Line moments over a band whose ends sit off zero, on one side, is said
    /// before the run, by the recipe's rule: not on zero, not without σ, not
    /// twice for a normalized spectrum.
    func testMomentsOffZeroAreSaidBeforeTheRun() throws {
        let moments = SpectrumAnalyses.lineMoments
        let kelvin = try XCTUnwrap(FluxUnit.parse("K"))
        let line = { (x: Double) in 2 * exp(-0.5 * pow((x - 230.54) / 0.001, 2)) }
        let onContinuum = try made("co", unit: .gigahertz, start: 230.532, step: 0.0001, fluxUnit: kelvin) { 1 + line($0) }
        let said = AnalysisCautions.cautions(for: moments, sources: [onContinuum], band: nil)
        XCTAssertEqual(said.map(\.code), ["notOnZero"])
        XCTAssertEqual(said.first?.text, "co's band ends are at about 1 K, not at zero: Line moments measures a line on a zero baseline. Take the baseline off first (Baseline; then run on its Subtracted spectrum).")
        XCTAssertEqual(AnalysisCautions.cautions(for: moments, sources: [try made("co", unit: .gigahertz, start: 230.532, step: 0.0001,
                                                                                   fluxUnit: kelvin, flux: line)], band: nil), [],
                       "on zero: nothing to say")
        let bare = try made("bare", unit: .gigahertz, start: 230.532, step: 0.0001, fluxUnit: kelvin, sigma: false) { 1 + line($0) }
        XCTAssertEqual(AnalysisCautions.cautions(for: moments, sources: [bare], band: nil).map(\.code), ["noErrorColumn"],
                       "without σ, off zero by how much? The rms is asked for")
        XCTAssertEqual(AnalysisCautions.cautions(for: moments, sources: [bare], band: nil, parameters: ["rms": .double(0.05)]).map(\.code),
                       ["notOnZero"], "with the rms given, it is measured")
        let normalized = try made("star", unit: .nanometres, start: 655, step: 0.01, fluxUnit: try XCTUnwrap(FluxUnit.parse("normalized"))) {
            1 - 0.5 * exp(-0.5 * pow(($0 - 655.8) / 0.05, 2))
        }
        XCTAssertEqual(AnalysisCautions.cautions(for: moments, sources: [normalized], band: nil).map(\.code), ["normalizedFlux"], "said once")
    }

    /// Spectra compared must be on one axis and share a stretch of it: a
    /// star in nm and a radio cube in GHz, an echelle against a velocity
    /// cut, are refused before anything is sent.
    func testSpectraThatShareNoAxisAreRefusedBeforeTheRun() throws {
        let stack = SpectrumAnalyses.stackEpochs
        let star = try made("star", unit: .nanometres, start: 370, step: 4)
        let cube = try made("cube", unit: .gigahertz, start: 230.425, step: 0.001)
        let refused = AnalysisCautions.refusals(for: stack, sources: [star, cube], band: nil)
        XCTAssertEqual(refused.map(\.code), ["noSharedStretch"])
        XCTAssertEqual(refused.first?.text, "These spectra share no stretch of the axis: star covers 370–1010 nm, and cube covers 230.425–230.585 GHz.")
        // km/s of CO 2–1, radio, LSRK: a cut of one line's velocities (its rest in metres).
        let kms = try XCTUnwrap(SpectralUnit.unit(withID: "kms|radio|LSRK|0.0013004|0"))
        let cut = try made("cut", unit: kms, start: -150, step: 1)
        XCTAssertEqual(AnalysisCautions.refusals(for: SpectrumAnalyses.radialVelocity, sources: [star, cut], band: nil).map(\.code),
                       ["notOneAxis"])
        let again = try made("again", unit: .nanometres, start: 500, step: 4)
        XCTAssertEqual(AnalysisCautions.refusals(for: stack, sources: [star, again], band: nil), [], "they share 500–1010 nm")
    }

    func testAnUnknownMediumComesWithTheWayToSayWhich() throws {
        let unknown = source("Altair", medium: .unknown)
        let redshift = AnalysisCautions.cautions(for: SpectrumAnalyses.templateRedshift, sources: [unknown], band: nil)
        XCTAssertEqual(redshift.map(\.code), ["mediumUnknown"])
        let remedies = try XCTUnwrap(redshift.first?.remedies)
        XCTAssertEqual(remedies.map(\.code), ["inAir", "inVacuum"])
        XCTAssertEqual(remedies.first?.facts, [.init(source: "vos:Altair.fits", facts: SourceFacts(medium: .air))])
        XCTAssertEqual(remedies.first?.kinds, [.fact])
        XCTAssertEqual(remedies.first?.saying(analysis: SpectrumAnalyses.templateRedshift.id)?.english, "It is in air")

        let velocity = SpectrumAnalyses.radialVelocity
        XCTAssertEqual(AnalysisCautions.cautions(for: velocity, sources: [unknown, source("Vega", medium: .unknown)], band: nil)
            .filter { $0.code == "mediumUnknown" }, [], "all alike: compared with each other, none is off")
        let mixed = AnalysisCautions.cautions(for: velocity, sources: [source("Vega"), unknown], band: nil)
            .filter { $0.code == "mediumUnknown" }
        XCTAssertEqual(mixed.map(\.source), ["vos:Altair.fits"])
        XCTAssertEqual(mixed.first?.text, "Altair does not say whether it is in air or vacuum, and the others do: its velocity may be off by 83 km/s.")
    }

    func testTheOrderIsTheChecksThenTheSources() {
        let cautions = AnalysisCautions.cautions(for: SpectrumAnalyses.radialVelocity,
                                                 sources: [source("A", sigma: nil), source("B", medium: .unknown, sigma: nil)], band: nil)
        XCTAssertEqual(cautions.map { "\($0.code) \($0.source ?? "")" },
                       ["noErrorColumn vos:A.fits", "noErrorColumn vos:B.fits", "mediumUnknown vos:B.fits",
                        "notInFrame vos:A.fits", "notInFrame vos:B.fits"], "neither says when or where it was observed")
    }

    // MARK: - Media and frames (plan 59 1.3, 1.4)

    private func observed(_ name: String, medium: Spectrum1D.Medium = .vacuum, frame: String? = nil, placed: Bool = true) -> AnalysisCautions.Source {
        let segment = Spectrum1D.Segment.make(spectral: [6560, 6561, 6562, 6563], flux: [1, 2, 3, 2], uncertainty: [0.1, 0.1, 0.1, 0.1])!
        var observation = Spectrum1D.Observation()
        if placed {
            observation.mjd = 56000.5
            observation.rightAscension = 88.79
            observation.declination = 7.41
            observation.siteLatitude = 19.8
            observation.siteLongitude = -155.5
        }
        observation.frameCorrection = frame.map { .init(frame: $0, velocity: nil) }
        let spectrum = Spectrum1D(spectralUnit: .angstroms, fluxUnit: .jansky, medium: medium, segments: [segment],
                                  observation: observation, provenance: .init(reader: "test", hdu: nil, detail: ""))!
        return .init(identity: "vos:\(name).fits", name: name, spectrum: spectrum)
    }

    func testStackEpochsSaysWhatItDoesToMediaAndFramesBeforeTheRun() throws {
        let stack = SpectrumAnalyses.stackEpochs
        XCTAssertEqual(AnalysisCautions.cautions(for: stack, sources: [observed("a"), observed("b")], band: nil), [],
                       "in one medium, both can be put in a frame: nothing to say")
        let media = AnalysisCautions.cautions(for: stack, sources: [observed("a", medium: .air), observed("b")], band: nil)
        XCTAssertEqual(media.map(\.code), ["mixedMedia"])
        XCTAssertEqual(media.first?.text, "These spectra are in air and in vacuum: they are put in vacuum.")

        let unplaced = AnalysisCautions.cautions(for: stack, sources: [observed("a"), observed("b", placed: false)], band: nil)
        XCTAssertEqual(unplaced.map(\.code), ["notInFrame"])
        XCTAssertEqual(unplaced.first?.text, "b is not in a frame and cannot be corrected: its time, position or observatory is not known.")
        // Of two, leaving one out leaves one, which a stack refuses (QA 2026-11-14: the remedy's call was refused).
        XCTAssertEqual(unplaced.first?.remedies.map(\.code), ["asTheyAre"])
        XCTAssertEqual(unplaced.first?.remedies.first?.set, ["frames": .string("asTheyAre")])
        let ofThree = AnalysisCautions.cautions(for: stack, sources: [observed("a"), observed("b", placed: false), observed("c")], band: nil)
        XCTAssertEqual(ofThree.first?.remedies.map(\.code), ["asTheyAre", "leaveOut"], "of three, two remain")
        XCTAssertEqual(ofThree.first?.remedies.last?.leaveOut, ["vos:b.fits"])
        for remedy in ofThree.first?.remedies ?? [] { XCTAssertEqual(remedy.problems(for: stack), [], remedy.code) }
        XCTAssertEqual(AnalysisCautions.cautions(for: stack, sources: [observed("a"), observed("b", placed: false)], band: nil,
                                                 parameters: ["frames": .string("asTheyAre")]), [],
                       "stacked as they are, none needs a frame")
        XCTAssertEqual(AnalysisCautions.cautions(for: stack, sources: [observed("a", frame: "heliocentric", placed: false),
                                                                       observed("b", frame: "barycentric", placed: false)],
                                                 band: nil).map(\.code), ["mixedFrames"], "already in frames, but two")
    }

    /// S6: with the correction off, some corrected and some as observed were mixed without a word.
    func testRadialVelocitySaysSomeAreCorrectedAndOthersNotWithBothWaysOut() throws {
        let velocity = SpectrumAnalyses.radialVelocity
        let sources = [observed("upena", frame: "heliocentric"), observed("raw")]
        XCTAssertEqual(AnalysisCautions.cautions(for: velocity, sources: sources, band: nil), [],
                       "corrected automatically, the raw one gets its correction")
        let off = AnalysisCautions.cautions(for: velocity, sources: sources, band: nil, parameters: ["correction": .string("none")])
        XCTAssertEqual(off.map { "\($0.code) \($0.source ?? "")" }, ["mixedCorrections vos:raw.fits"])
        let remedies = try XCTUnwrap(off.first?.remedies)
        XCTAssertEqual(remedies.map(\.code), ["correctOthers", "sayCorrected"])
        XCTAssertEqual(remedies[0].set, ["correction": .string("auto")])
        XCTAssertEqual(remedies[1].facts, [.init(source: "vos:raw.fits", facts: SourceFacts(frame: .heliocentric))])
        XCTAssertEqual(remedies[1].saying(analysis: velocity.id)?.english, "It is already heliocentric")
    }

    func testACautionThatComparesSpectraNeedsAnAnalysisThatDoes() {
        let one = AnalysisDescriptor(
            id: "spec_one", version: "1.0.0", title: "One", summary: "One.", method: "none", area: .spectrum,
            engine: .canfar(needs: [], runs: .session, calls: "one"), inputs: .oneSpectrum,
            outputs: [.init("n", "N", .value(.none))], usualSeconds: 1...2, cautions: [.notInFrame])
        XCTAssertEqual(AnalysisCatalog.problems(in: [one]), [
            "spec_one: caution notInFrame compares spectra and their observations: it takes neither",
            "spec_one: caution notInFrame needs to know which choice corrects frames (correctsFrames)",
        ])
    }

    func testEveryCautionAnAnalysisChecksHasItsWordingAndItsFrenchListed() {
        for descriptor in AnalysisCatalog.standard.all {
            for check in descriptor.cautions {
                let wording = AnalysisWording.cautions["\(descriptor.id).\(check.code)"] ?? AnalysisWording.cautions[check.code]
                XCTAssertNotNil(wording, "\(descriptor.id) \(check)")
                XCTAssertTrue(AnalysisSchema.texts(of: .standard).contains(wording?.template ?? "∅"), "\(descriptor.id) \(check)")
            }
        }
        let silent = AnalysisDescriptor(
            id: "spec_quiet", version: "1.0.0", title: "Quiet", summary: "Says nothing.", method: "none", area: .spectrum,
            engine: .canfar(needs: [], runs: .session, calls: "quiet"), inputs: .oneSpectrum,
            outputs: [.init("n", "N", .value(.none))], usualSeconds: 1...2, cautions: [.mediumUnknown])
        XCTAssertEqual(AnalysisCatalog.problems(in: [silent]), ["spec_quiet: caution mediumUnknown has no wording"])
    }

    func testASayingFillsItsTemplateInOrder() {
        XCTAssertEqual(AnalysisSaying("%@ of %@: done", ["Two", "three"]).english, "Two of three: done")
        XCTAssertEqual(AnalysisSaying("No values").english, "No values")
        XCTAssertNil(AnalysisWording.saying(AnalysisWording.cautions, code: "noErrorColumn", analysis: "spec_fit_line_profile", args: [:]),
                     "without the name it needs, the English is said instead")
        XCTAssertEqual(AnalysisWording.said(.double(400)), "400")
        XCTAssertEqual(AnalysisWording.said(.double(0.000312345678)), "0.000312346")
    }

    // MARK: - Remedies (M3)

    func testARemedyReadsAsARecipeWritesIt() throws {
        let json = #"""
        {"code": "moreComponents", "text": "Fit 2 components and run again", "args": {"components": 2},
         "set": {"components": 2}, "run": true}
        """#
        let remedy = try JSONDecoder().decode(AnalysisRemedy.self, from: Data(json.utf8))
        XCTAssertEqual(remedy.set, ["components": .int(2)])
        XCTAssertEqual(remedy.kinds, [.parameter, .runAgain])
        let whole = try JSONDecoder().decode(AnalysisRemedy.self, from: Data(#"{"code": "useWholeSpectrum", "band": "whole"}"#.utf8))
        XCTAssertEqual(whole.band, .whole)
        XCTAssertFalse(whole.run)
        let fact = try JSONDecoder().decode(AnalysisRemedy.self,
                                            from: Data(#"{"code": "inAir", "facts": [{"source": "vos:a.fits", "medium": "air"}]}"#.utf8))
        XCTAssertEqual(fact.facts, [.init(source: "vos:a.fits", facts: SourceFacts(medium: .air))])
        for remedy in [remedy, whole, fact, AnalysisRemedy(code: "x", text: "", band: .band(.init(lower: 1, upper: 2, unit: "nm")), leaveOut: ["vos:b"])] {
            XCTAssertEqual(try JSONDecoder().decode(AnalysisRemedy.self, from: JSONEncoder().encode(remedy)), remedy)
        }
    }

    func testAWarningsRemedyThatNamesNoParameterBreaksTheContract() {
        let fit = SpectrumAnalyses.fitLineProfile
        var envelope = AnalysisEnvelope(analysis: fit.id, version: fit.version, values: [
            "centre_1": .init(value: 6563, sigma: 0.1, unit: "Angstrom"), "fwhm_1": .init(value: 2, sigma: 0.1, unit: "Angstrom"),
            "amplitude_1": .init(value: 1, sigma: 0.1, unit: "Jy"), "flux_1": .init(value: 1, sigma: 0.1, unit: "Jy Angstrom"),
            "chi2r": .init(value: 666.7), "sigmaScale": .init(value: 25.8),
        ], series: ["model": .init(x: [], y: []), "residuals": .init(x: [], y: [])],
           products: ["profile": "products/r_profile.ecsv"])
        XCTAssertEqual(envelope.problems(for: fit), [])
        envelope.warnings = [.init(code: "poorFit", text: "…", remedies: [
            AnalysisRemedy(code: "moreComponents", text: "", set: ["components": .int(2)], run: true),
            AnalysisRemedy(code: "shape", text: "", set: ["shape": .string("voigt")], run: true),
            AnalysisRemedy(code: "tooMany", text: "", set: ["components": .int(9)], run: true),
            AnalysisRemedy(code: "whole", text: "", band: .whole),
            AnalysisRemedy(code: "nothing", text: ""),
        ])]
        XCTAssertEqual(envelope.problems(for: fit), [
            "warning poorFit: remedy shape sets shape, which is not one of its parameters",
            "warning poorFit: remedy tooMany sets components, which must be from 1 to 3",
            "warning poorFit: remedy whole asks for the whole spectrum, and it needs a band",
            "warning poorFit: remedy nothing changes nothing",
        ])
    }

    // MARK: - Refused before the run (plan 65, seen live 2026-11-13)

    private func spanning(_ name: String, _ spectral: [Double], _ unit: SpectralUnit) -> AnalysisCautions.Source {
        let segment = Spectrum1D.Segment.make(spectral: spectral, flux: spectral.map { _ in 1 }, uncertainty: spectral.map { _ in 0.1 })!
        let spectrum = Spectrum1D(spectralUnit: unit, fluxUnit: .jansky, medium: .vacuum, segments: [segment],
                                  provenance: .init(reader: "test", hdu: nil, detail: ""))!
        return .init(identity: "vos:\(name).fits", name: name, spectrum: spectrum)
    }

    /// Seen live: a band given in Å, the unit shown, for a spectrum in GHz
    /// held none of its points; check_analysis said "ready", with "has no
    /// error column" — it has one. The run would only have been refused on
    /// CANFAR.
    /// QA 79, 79-P-1: Baseline's windows 1–2 on rox 39, in nm from 369 to
    /// 1048, were refused by the recipe after a session ran it.
    func testBaselineWindowsThatHoldNoneOfASpectrumsPointsAreRefusedBeforeTheRun() {
        let rox = spanning("rox 39", [369.28, 500, 700, 1048.15], .nanometres)
        let away: [String: JSONValue] = ["exclude": .array([.array([.double(1), .double(2)])])]
        let refused = AnalysisCautions.refusals(for: SpectrumAnalyses.baseline, sources: [rox], band: nil, parameters: away,
                                                parametersUnit: "nm")
        XCTAssertEqual(refused.map(\.code), ["windowsMissSource"])
        XCTAssertEqual(refused.first?.text, "None of the windows, 1–2 nm, holds any of rox 39's points, which cover 369.28–1048.15 nm: "
                       + "fitted through the line, it would be no baseline. Give the windows over its lines.")

        let oneOn: [String: JSONValue] = ["exclude": .array([.array([.double(1), .double(2)]), .array([.double(690), .double(710)])])]
        XCTAssertEqual(AnalysisCautions.refusals(for: SpectrumAnalyses.baseline, sources: [rox], band: nil, parameters: oneOn,
                                                 parametersUnit: "nm"), [], "one window over its points: the empty one is a warning")
        let inAngstrom: [String: JSONValue] = ["exclude": .array([.array([.double(6900), .double(7100)])])]
        XCTAssertEqual(AnalysisCautions.refusals(for: SpectrumAnalyses.baseline, sources: [rox], band: nil, parameters: inAngstrom,
                                                 parametersUnit: "Angstrom"), [], "690–710 nm, given in Å")
        XCTAssertEqual(AnalysisCautions.refusals(for: SpectrumAnalyses.baseline, sources: [rox], band: nil), [], "no windows: clipped")
    }

    /// QA 79, 79-P-4: the tools said every value with a unit came "± σ";
    /// Baseline's rms and Line moments' peak channel came without one.
    func testAValueGivenWithoutASigmaIsNotSaidToHaveOne() {
        let baseline = AnalysisSchema.description(of: SpectrumAnalyses.baseline)
        XCTAssertTrue(baseline.contains("(Residual rms, the spectrum's flux unit, no σ)"), baseline)
        let moments = AnalysisSchema.description(of: SpectrumAnalyses.lineMoments)
        XCTAssertTrue(moments.contains("(Peak at, the spectrum's spectral unit, no σ)"), moments)
        XCTAssertTrue(moments.contains("(Peak, the spectrum's flux unit, ± σ)"), moments)
    }

    func testABandThatHoldsNoneOfASpectrumsPointsIsRefusedNotSaidToLackErrors() {
        let vega = source("Vega")
        let away = AnalysisBand(lower: 230.53, upper: 230.545, unit: "Angstrom")
        XCTAssertEqual(AnalysisCautions.cautions(for: SpectrumAnalyses.fitLineProfile, sources: [vega], band: away), [],
                       "its errors are there: it is the band that misses it")
        let refused = AnalysisCautions.refusals(for: SpectrumAnalyses.fitLineProfile, sources: [vega], band: away)
        XCTAssertEqual(refused.map(\.code), ["bandMissesSource"])
        XCTAssertEqual(refused.first?.source, "vos:Vega.fits")
        XCTAssertEqual(refused.first?.text, "The band, 230.53–230.545 Å, holds none of Vega's points, which cover 6560–6563 Å.")
        XCTAssertEqual(AnalysisCautions.refusals(for: SpectrumAnalyses.fitLineProfile, sources: [vega],
                                                 band: .init(lower: 656.0, upper: 656.2, unit: "nm")), [], "a band on it, in another unit")
        XCTAssertEqual(AnalysisCautions.refusals(for: SpectrumAnalyses.fitLineProfile, sources: [vega], band: nil), [])

        let stack = AnalysisCautions.refusals(for: SpectrumAnalyses.stackEpochs, sources: [vega, spanning("Rigel", [4000, 4001, 4002], .angstroms)],
                                              band: .init(lower: 6561, upper: 6562, unit: "Angstrom"))
        XCTAssertEqual(stack.map { "\($0.code) \($0.source ?? "")" }, ["bandMissesSource vos:Rigel.fits"], "each source, by itself")
    }

    /// Seen live: the template redshift of a CO 2–1 spectrum at 230 GHz was
    /// "ready". The library is ultraviolet to near-infrared: what it can
    /// reach is its rest range stretched by the redshifts tried, and a
    /// spectrum wholly outside it is refused before anything is sent.
    func testATemplateRedshiftOfASpectrumNoTemplateReachesIsRefused() throws {
        let redshift = SpectrumAnalyses.templateRedshift
        let reach = try XCTUnwrap(redshift.inputs.reach)
        XCTAssertEqual(reach.zmax, "zmax")

        let co = spanning("16293-2422", [230.42476995544826, 230.5, 230.66102293142092], .gigahertz)
        let refused = AnalysisCautions.refusals(for: redshift, sources: [co], band: nil)
        XCTAssertEqual(refused.map(\.code), ["outOfReach"])
        XCTAssertEqual(refused.first?.text,
                       "16293-2422 covers 230.425–230.661 GHz; up to z 2, the templates reach only 1109.72–31459.5 Å: none can be compared with it.")

        XCTAssertEqual(AnalysisCautions.refusals(for: redshift, sources: [spanning("SDSS", [3814, 6000, 9192], .angstroms)], band: nil), [])
        let infrared = spanning("Gl 251", [20000, 21000, 22000, 23000, 24000], .angstroms)
        XCTAssertEqual(AnalysisCautions.refusals(for: redshift, sources: [infrared], band: nil), [],
                       "reached at z 2: whether enough is shared is the recipe's to say")
        XCTAssertEqual(AnalysisCautions.refusals(for: redshift, sources: [infrared], band: nil, parameters: ["zmax": .double(0.6)])
            .first?.text, "Gl 251 covers 20000–24000 Å; up to z 0.6, the templates reach only 1109.72–16778.4 Å: none can be compared with it.")
        XCTAssertEqual(AnalysisCautions.refusals(for: redshift, sources: [infrared], band: .init(lower: 2100, upper: 2300, unit: "nm"),
                                                 parameters: ["zmax": .double(0.6)]).first?.text,
                       "Gl 251 covers 21000–23000 Å; up to z 0.6, the templates reach only 1109.72–16778.4 Å: none can be compared with it.",
                       "over the band, as it would be sent")
        XCTAssertEqual(AnalysisCautions.refusals(for: redshift, sources: [infrared], band: .init(lower: 2100, upper: 2300, unit: "nm"))
            .map(\.code), [], "the band is reached at z 2")
        XCTAssertNil(SpectrumAnalyses.fitLineProfile.inputs.reach, "a fit takes any axis")
    }

    func testEveryRefusalHasItsWordingAndItsFrenchListed() {
        for code in ["bandMissesSource", "spec_template_redshift.outOfReach"] {
            let wording = AnalysisWording.refusals[code]
            XCTAssertNotNil(wording, code)
            XCTAssertTrue(AnalysisSchema.texts(of: .standard).contains(wording?.template ?? "∅"), code)
        }
    }

    func testABandIsTakenInAnyUnitAHairWide() throws {
        let band = AnalysisBand(lower: 655, upper: 657, unit: "nm")
        let range = try XCTUnwrap(band.range(in: .angstroms))
        XCTAssertTrue(range.contains(6550) && range.contains(6570))
        XCTAssertNil(AnalysisBand(lower: 1, upper: 2, unit: "Jy").range(in: .angstroms))
    }

    func testAVelocityBandIsItsSpectrumsOwnKmPerSecond() throws {
        let velocity = SpectralUnit.velocity(.init(rest: 2.6e-3, convention: .radio, offset: 0, frame: "LSRK"))
        let band = AnalysisBand(lower: -20, upper: 30, unit: velocity.machine)
        let range = try XCTUnwrap(band.range(in: velocity))
        XCTAssertTrue(range.contains(-20) && range.contains(30) && !range.contains(31))
        XCTAssertNil(band.range(in: .angstroms), "km/s with no rest is no place in Å")
    }

    func testARmsThatIsNoneDoesNotHideTheMissingErrors() {
        let bare = source("CO", sigma: nil)
        for rms in [JSONValue.null, .double(0), .double(-1)] {
            XCTAssertEqual(AnalysisCautions.cautions(for: SpectrumAnalyses.lineMoments, sources: [bare], band: nil,
                                                     parameters: ["rms": rms]).map(\.code), ["noErrorColumn"], "\(rms)")
        }
    }

    func testAReversedBandIsTakenLowFirstAndDoesNotTrap() {
        let reversed = AnalysisBand(lower: 6563, upper: 6560, unit: "Angstrom")
        XCTAssertEqual(AnalysisCautions.cautions(for: SpectrumAnalyses.normalizeContinuum, sources: [source("a")], band: nil,
                                                 selected: reversed).map(\.code), ["bandLeftSelected"])
        XCTAssertEqual(AnalysisCautions.refusals(for: SpectrumAnalyses.fitLineProfile, sources: [source("a")],
                                                 band: .init(lower: 7000, upper: 6900, unit: "Angstrom")).map(\.code),
                       ["bandMissesSource"])
    }

    func testACentreWithNoPlaceOnTheDataAxisStopsTheRun() {
        let radio = spanning("CO", [230.5, 230.6], .gigahertz)
        let refused = AnalysisCautions.refusals(for: SpectrumAnalyses.fitLineProfile, sources: [radio], band: nil,
                                                parameters: ["centres": .array([.double(0)])], parametersUnit: "nm")
        XCTAssertEqual(refused.map(\.code), ["valueNotOnAxis"])
        XCTAssertEqual(refused.first?.text, "centres holds a value that has no place on CO's axis.")
        let windows: [String: JSONValue] = ["exclude": .array([.array([.double(0), .double(10)])])]
        XCTAssertEqual(SpectrumAnalyses.baseline.spectralValues(windows, from: .nanometres, to: .gigahertz), windows,
                       "never half converted")
    }

    func testSpectraApartFromSeveralBeforeThemAreSaidSo() {
        let empty = spanning("none", [100, 101], .angstroms)
        let a = spanning("a", [6000, 6500], .angstroms), b = spanning("b", [6200, 6700], .angstroms)
        let far = spanning("far", [9000, 9500], .angstroms)
        let stack = SpectrumAnalyses.stackEpochs
        XCTAssertEqual(AnalysisCautions.refusals(for: stack, sources: [a, b, far], band: nil).first?.text,
                       "These spectra share no stretch of the axis: the earlier ones share 6200–6500 Å, and far covers 9000–9500 Å.")
        let band = AnalysisBand(lower: 6000, upper: 9500, unit: "Angstrom")
        XCTAssertEqual(AnalysisCautions.refusals(for: stack, sources: [empty, a, far], band: band).first?.text,
                       "These spectra share no stretch of the axis: a covers 6000–6500 Å, and far covers 9000–9500 Å.",
                       "one with no point in the band is not one before")
    }

    func testARemedyThatCouldNotApplyBreaksTheContract() {
        let fit = SpectrumAnalyses.fitLineProfile
        let remedies = [
            AnalysisRemedy(code: "again", text: "", run: true),
            AnalysisRemedy(code: "reversed", text: "", band: .band(.init(lower: 2, upper: 1, unit: "nm"))),
            AnalysisRemedy(code: "noSource", text: "", facts: [.init(source: "", facts: SourceFacts(medium: .air))]),
            AnalysisRemedy(code: "leaveOut", text: "", leaveOut: ["vos:a"]),
        ]
        XCTAssertEqual(remedies.flatMap { $0.problems(for: fit) }, [
            "remedy again changes nothing",
            "remedy reversed sets a band that is not [from, to] in a unit",
            "remedy noSource says facts of no source, or none of one",
            "remedy leaveOut leaves out a source it cannot",
        ])
    }
}

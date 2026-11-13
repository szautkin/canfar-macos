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
        XCTAssertEqual(unplaced.first?.remedies.map(\.code), ["asTheyAre", "leaveOut"])
        XCTAssertEqual(unplaced.first?.remedies.first?.set, ["frames": .string("asTheyAre")])
        XCTAssertEqual(unplaced.first?.remedies.last?.leaveOut, ["vos:b.fits"])
        for remedy in unplaced.first?.remedies ?? [] { XCTAssertEqual(remedy.problems(for: stack), [], remedy.code) }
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

    func testABandIsTakenInAnyUnitAHairWide() throws {
        let band = AnalysisBand(lower: 655, upper: 657, unit: "nm")
        let range = try XCTUnwrap(band.range(in: .angstroms))
        XCTAssertTrue(range.contains(6550) && range.contains(6570))
        XCTAssertNil(AnalysisBand(lower: 1, upper: 2, unit: "Jy").range(in: .angstroms))
    }
}

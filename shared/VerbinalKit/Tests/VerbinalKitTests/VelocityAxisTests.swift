// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// A velocity axis, as a radio astronomer reads a line (plan 64): km/s
/// from the line's rest, in a convention, in a frame — a spectral unit like
/// the others, so whatever goes through metres follows it.
final class VelocityAxisTests: XCTestCase {
    private let c = PhysicalConstants.codata2018.speedOfLight
    private let co21 = 230.538e9 // Hz

    private func radio(offset: Double = 0, frame: String = "barycentric") -> SpectralUnit {
        .velocity(.init(rest: c / co21, convention: .radio, offset: offset, frame: frame))
    }

    /// Worked by hand: radio v = c(1 − ν/ν₀); optical v = c(λ/λ₀ − 1).
    func testAVelocityIsTheRestsDopplerShiftEachWay() throws {
        let unit = radio()
        XCTAssertEqual(unit.dimension, .velocity)
        XCTAssertEqual(unit.label, "km/s")
        let at = 230.535e9
        let v = try XCTUnwrap(SpectralUnit.convert(at / 1e9, from: .gigahertz, to: unit))
        XCTAssertEqual(v, c * (1 - at / co21) / 1000, accuracy: 1e-9, "3.9 km/s, redshifted: positive")
        XCTAssertEqual(try XCTUnwrap(SpectralUnit.convert(v, from: unit, to: .gigahertz)), 230.535, accuracy: 1e-12, "and back")
        let blue = try XCTUnwrap(SpectralUnit.convert(230.545, from: .gigahertz, to: unit))
        XCTAssertLessThan(blue, 0, "a velocity below zero is a place on the axis")
        XCTAssertEqual(try XCTUnwrap(SpectralUnit.convert(blue, from: unit, to: .gigahertz)), 230.545, accuracy: 1e-12)

        let hAlpha = 656.461e-9 // vacuum
        let optical = SpectralUnit.velocity(.init(rest: hAlpha, convention: .optical, offset: 0, frame: "heliocentric"))
        let seen = 656.5e-9
        XCTAssertEqual(try XCTUnwrap(optical.value(fromMetres: seen)), c * (seen / hAlpha - 1) / 1000, accuracy: 1e-9)
    }

    /// LSRK is the file's frame plus the Sun's motion along the line of
    /// sight: an offset, added one way and taken off the other.
    func testAFrameOffsetIsAddedOnTheWayInAndTakenOffOnTheWayOut() throws {
        let file = radio(), lsr = radio(offset: 5_000, frame: "LSRK")
        let v = try XCTUnwrap(SpectralUnit.convert(230.535, from: .gigahertz, to: file))
        XCTAssertEqual(try XCTUnwrap(SpectralUnit.convert(230.535, from: .gigahertz, to: lsr)), v + 5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(SpectralUnit.convert(v + 5, from: lsr, to: .gigahertz)), 230.535, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(SpectralUnit.convert(v, from: file, to: lsr)), v + 5, accuracy: 1e-9,
                       "two velocity units are never one by their dimension alone")
        XCTAssertNotEqual(file, lsr)
    }

    /// LSRK from the barycentre, against astropy 8.0.1's SpectralCoord
    /// (`with_observer_stationary_relative_to('lsrk')`) on the person's
    /// CANFAR session, 2026-11-13: a source at rest in the barycentric frame,
    /// seen from LSRK, as a radio velocity. Fitted over 32 directions, its
    /// corrections are one vector of 20.000 km/s toward ICRS (270.9593926°,
    /// +30.0046709°) — B1900's 18h +30°, precessed — to 0.0007 km/s.
    func testTheLSRKCorrectionIsAstropys() {
        let astropy: [(ra: Double, dec: Double, kms: Double)] = [
            (248.095458333333, -24.4765555555556, 10.380702773181126), // 16293-2422, the JCMT file's
            (270.9, 30.0, 19.99932479177385), (90.9, -30.0, -20.000659047088813),
            (10.0, 41.0, 4.50752545484553), (83.82, -5.39, -18.0494424941297),
        ]
        for case let (ra, dec, kms) in astropy {
            XCTAssertEqual(RestFrames.lsrkCorrection(rightAscension: ra, declination: dec) / 1000, kms, accuracy: 0.001, "\(ra), \(dec)")
        }
    }

    /// A velocity unit is kept by its id — in a project, a mark, a band —
    /// and read back as the same unit, rest, convention, frame and all.
    func testAVelocityUnitIsReadBackByItsId() throws {
        let unit = radio(offset: -1234.5678, frame: "LSRK")
        XCTAssertEqual(SpectralUnit.unit(withID: unit.id), unit)
        XCTAssertEqual(SpectralUnit.kept(unit.id), unit)
        let coded = try JSONDecoder().decode(SpectralUnit.self, from: try JSONEncoder().encode(unit))
        XCTAssertEqual(coded, unit)
        XCTAssertNil(SpectralUnit.unit(withID: "kms|radio|LSRK|nonsense|0"))
        XCTAssertNil(SpectralUnit.unit(withID: "kms|radio|LSRK|0|0"), "a rest of 0 is no axis")
        XCTAssertNil(SpectralUnit.unit(withID: "kms|radio|LSRK|inf|0"), "nor one that is not finite")
        for convention in VelocityConvention.allCases {
            XCTAssertNil(Doppler.velocity(observed: 6.563e-7, rest: 0, convention: convention), "\(convention): no rest, no velocity")
            XCTAssertNil(Doppler.wavelength(velocity: 1000, rest: 0, convention: convention), "\(convention): nor a wavelength")
        }
    }

    /// Past the speed of light a convention's own definition has no wavelength to give.
    func testAVelocityTheConventionHasNoWavelengthForGivesNone() {
        for (convention, velocities) in [(VelocityConvention.radio, [c, 2 * c]), (.optical, [-c, -2 * c]),
                                         (.relativistic, [c, -c, 2 * c])] {
            for velocity in velocities {
                XCTAssertNil(Doppler.wavelength(velocity: velocity, rest: 6.563e-7, convention: convention), "\(convention) at \(velocity) m/s")
            }
        }
    }

    /// A spectrum converted to a velocity keeps every channel, those below
    /// zero too, in order along the axis.
    func testASpectrumOnAVelocityAxisKeepsItsNegativeVelocities() throws {
        let ghz = [230.530, 230.535, 230.540, 230.545]
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: ghz, flux: [1, 2, 3, 4]))
        let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: .gigahertz, fluxUnit: .relative, medium: .vacuum, segments: [segment],
                                                provenance: .init(reader: "test", hdu: nil, detail: "")))
        let shown = try XCTUnwrap(spectrum.converted(spectral: radio(), flux: .relative))
        XCTAssertEqual(shown.segments[0].count, 4, "none dropped")
        let velocities = shown.segments[0].spectral
        XCTAssertLessThan(try XCTUnwrap(velocities.first), 0)
        XCTAssertGreaterThan(try XCTUnwrap(velocities.last), 0)
        XCTAssertEqual(velocities, velocities.sorted())
        XCTAssertEqual(shown.segments[0].flux, [4, 3, 2, 1], "ascending velocity is descending frequency")
    }

    /// The JCMT CO 2–1 spectrum: its file says the rest, the convention, the
    /// frames and the direction; the axis is offered in each frame, radio
    /// first, the source's frame (LSRK) first.
    func testTheJCMTSpectrumOffersItsVelocities() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "jcmt-acsis-co21-cut", withExtension: "fits", subdirectory: "Fixtures"))
        let spectrum = try XCTUnwrap(SpectrumFile.read(data: try Data(contentsOf: url)).first?.spectrum)
        let o = spectrum.observation
        XCTAssertEqual(try XCTUnwrap(o.restFrequency), 230.538e9, accuracy: 1)
        XCTAssertEqual(o.velocityConvention, .radio, "DOPPLER")
        XCTAssertEqual(o.sourceFrame, "LSRK", "SSYSSRC")
        XCTAssertEqual(o.line, "CO 2 - 1", "MOLECULE and TRANSITI")
        XCTAssertEqual(try XCTUnwrap(o.rightAscension), 248.095458333333, accuracy: 1e-9, "OBSRA")
        XCTAssertEqual(try XCTUnwrap(o.declination), -24.4765555555556, accuracy: 1e-9)

        let choices = SpectralUnit.velocityChoices(for: spectrum)
        XCTAssertEqual(try choices.map { choice in
            let v = try XCTUnwrap(choice.velocity)
            return "\(v.convention.rawValue) \(v.frame)"
        },
                       ["radio LSRK", "radio barycentric", "optical LSRK", "optical barycentric"])
        guard choices.count == 4 else { return }
        XCTAssertEqual(choices[1].velocity?.offset, 0, "the file's own frame: no offset")
        XCTAssertEqual(try XCTUnwrap(choices[0].velocity?.offset), 10_380.70, accuracy: 1, "barycentric to LSRK toward 16293-2422: astropy's")
    }

    /// Plan 65: a table written on a velocity axis said "km / s" and nothing
    /// of its rest, and could not be placed again. Its rest, convention,
    /// frame and offset go with it — ECSV's meta, CSV's comments — and it
    /// reads back on the same axis, in the same places.
    func testATableWrittenOnAVelocityAxisReadsBackOnIt() throws {
        let ghz = [230.530, 230.535, 230.540]
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: ghz, flux: [1, 2, 3], uncertainty: [0.1, 0.1, 0.1]))
        let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: .gigahertz, fluxUnit: .relative, medium: .vacuum, segments: [segment],
                                                provenance: .init(reader: "test", hdu: nil, detail: "")))
        let unit = radio(offset: 10_380.70, frame: "LSRK")
        let shown = try XCTUnwrap(spectrum.converted(spectral: unit, flux: .relative))
        for format in SpectrumTable.Format.allCases {
            let text = SpectrumTable.text(shown, format: format)
            XCTAssertTrue(text.contains("velocity_frame: LSRK"), "\(format): \(text)")
            let read = try XCTUnwrap(SpectrumFile.read(data: Data(text.utf8), url: URL(fileURLWithPath: "/tmp/v.\(format.rawValue)")).first?.spectrum,
                                     "\(format) reads back")
            XCTAssertEqual(read.spectralUnit, unit, "\(format): the same velocity axis")
            let back = try XCTUnwrap(read.converted(spectral: .gigahertz, flux: .relative))
            for (a, b) in zip(back.segments[0].spectral, ghz) { XCTAssertEqual(a, b, accuracy: 1e-9, "\(format): the same places") }
        }
    }

    /// Plan 65: a radio spectrum's lines named. Rest frequencies as vacuum
    /// wavelengths, c/ν; CO 2–1 at the JCMT file's own RESTFRQ.
    func testTheRadioListHoldsItsLinesAtTheirRestFrequencies() throws {
        let list = try XCTUnwrap(SpectralLineLists.list(id: "radio"))
        XCTAssertTrue(SpectralLineLists.all.contains(list))
        let co21 = try XCTUnwrap(list.lines.first { $0.name == "CO 2–1" })
        XCTAssertEqual(co21.vacuum, c / 230.538e9, accuracy: 1e-15)
        XCTAssertEqual(try XCTUnwrap(SpectralUnit.gigahertz.value(fromMetres: co21.vacuum)), 230.538, accuracy: 1e-9)
        let hi = try XCTUnwrap(list.lines.first { $0.name == "H I 21 cm" })
        XCTAssertEqual(c / hi.vacuum, 1_420_405_751.768, accuracy: 1e-3)
        XCTAssertEqual(Set(list.lines.map(\.id)).count, list.lines.count, "each line once")
        XCTAssertFalse(list.source.isEmpty)
        // On the JCMT file's own velocity axis, CO 2–1 is at the axis's zero, in the file's frame.
        let file = radio(frame: "barycentric")
        XCTAssertEqual(try XCTUnwrap(file.value(fromMetres: co21.vacuum)), 0, accuracy: 1e-9)
    }

    /// Plan 65: a fit's results in the units a radio astronomer reports them
    /// in. Radio convention, v = c(1 − ν/ν₀): a width Δν is c·Δν/ν₀ exactly,
    /// and a line flux ∫T dν is ∫T dv × ν₀/c — K GHz to K km/s.
    func testAFitsValuesAreSaidOnTheVelocityAxis() throws {
        let unit = radio(offset: 10_380.70, frame: "LSRK")
        let cKms = c / 1000
        let centre = try XCTUnwrap(VelocityValues.converted(230.535, sigma: 0.0001, as: .position, at: nil, from: .gigahertz, to: unit))
        XCTAssertEqual(centre.value, cKms * (1 - 230.535 / 230.538) + 10.38070, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(centre.sigma), cKms * 0.0001 / 230.538, accuracy: 1e-6, "σ through dv/dν")
        let width = try XCTUnwrap(VelocityValues.converted(0.001, sigma: 0.00002, as: .interval, at: 230.535, from: .gigahertz, to: unit))
        XCTAssertEqual(width.value, cKms * 0.001 / 230.538, accuracy: 1e-6, "1.30039 km/s")
        let flux = try XCTUnwrap(VelocityValues.converted(2, sigma: 0.1, as: .interval, at: 230.535, from: .gigahertz, to: unit))
        XCTAssertEqual(flux.value, 2 * cKms / 230.538, accuracy: 1e-6, "2 K GHz is 2600.8 K km/s")
        XCTAssertEqual(try XCTUnwrap(width.sigma), cKms * 0.00002 / 230.538, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(flux.sigma), cKms * 0.1 / 230.538, accuracy: 1e-6)
        // The optical convention on a frequency axis is curved: |dv/dν| = c ν₀/ν², so where the interval is matters.
        let optical = SpectralUnit.velocity(.init(rest: c / co21, convention: .optical, offset: 0, frame: "barycentric"))
        for at in [200.0, 250.0] {
            let there = try XCTUnwrap(VelocityValues.converted(0.001, sigma: 0.0001, as: .interval, at: at, from: .gigahertz, to: optical))
            let slope = cKms * 230.538 / (at * at)
            XCTAssertEqual(there.value, slope * 0.001, accuracy: 1e-8, "at \(at) GHz")
            XCTAssertEqual(try XCTUnwrap(there.sigma), slope * 0.0001, accuracy: 1e-9, "at \(at) GHz")
        }
        XCTAssertNil(VelocityValues.converted(0.001, sigma: nil, as: .interval, at: nil, from: .gigahertz, to: unit),
                     "a width needs the place it is at")
        let fit = SpectrumAnalyses.fitLineProfile
        XCTAssertEqual(fit.outputs.first { $0.name == "fwhm" }?.isInterval, true)
        XCTAssertEqual(fit.outputs.first { $0.name == "centreErrorSigma" }?.isInterval, true)
        XCTAssertEqual(fit.outputs.first { $0.name == "centre" }?.isInterval, false)
    }

    /// Plan 65: an optical spectrum whose file names no rest gets a velocity
    /// axis from a line the person marks — in its own medium, so an air
    /// spectrum too: rest and data in air, their ratio holds.
    func testAMarkedLineGivesAVelocityAxisFromIt() throws {
        let nm = [655.0, 656.28, 657.5]
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: nm, flux: [1, 0.3, 1]))
        var o = Spectrum1D.Observation()
        o.frameCorrection = .init(frame: "heliocentric", velocity: -24_324)
        o.rightAscension = 88.7929
        o.declination = 7.4071
        let air = try XCTUnwrap(Spectrum1D(spectralUnit: .nanometres, fluxUnit: .relative, medium: .air, segments: [segment],
                                           observation: o, provenance: .init(reader: "test", hdu: nil, detail: "")))
        XCTAssertTrue(SpectralUnit.velocityChoices(for: air).isEmpty, "no rest of its own")
        let choices = SpectralUnit.velocityChoices(for: air, line: (name: "Hα", metres: 656.28e-9))
        XCTAssertEqual(try choices.map { choice in
            let v = try XCTUnwrap(choice.velocity)
            return "\(v.convention.rawValue) \(v.frame) \(v.line ?? "")"
        },
                       ["optical heliocentric Hα", "optical LSRK Hα", "radio heliocentric Hα", "radio LSRK Hα"],
                       "a wavelength axis: optical first; the file's frame first, as it names no source frame")
        guard choices.count == 4 else { return }
        let v = try XCTUnwrap(SpectralUnit.convert(656.28, from: .nanometres, to: choices[0]))
        XCTAssertEqual(v, 0, accuracy: 1e-9, "the line is the axis's zero")
        XCTAssertEqual(SpectralUnit.unit(withID: choices[0].id), choices[0], "kept and read back with its line")
        XCTAssertEqual(choices[0].id.split(separator: "|").count, 6, "the line is the id's sixth part")
        XCTAssertEqual(radio().id.split(separator: "|").count, 5, "a file's rest keeps the id it had")
    }

    /// No rest, or wavelengths in air against a vacuum rest: no velocity axis.
    func testNoRestOrAirGivesNoVelocity() throws {
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: [656.0, 656.5], flux: [1, 1]))
        var observation = Spectrum1D.Observation()
        let none = try XCTUnwrap(Spectrum1D(spectralUnit: .nanometres, fluxUnit: .relative, medium: .vacuum, segments: [segment],
                                            observation: observation, provenance: .init(reader: "test", hdu: nil, detail: "")))
        XCTAssertTrue(SpectralUnit.velocityChoices(for: none).isEmpty, "no rest")
        observation.restWavelength = 656.461e-9
        let air = try XCTUnwrap(Spectrum1D(spectralUnit: .nanometres, fluxUnit: .relative, medium: .air, segments: [segment],
                                           observation: observation, provenance: .init(reader: "test", hdu: nil, detail: "")))
        XCTAssertTrue(SpectralUnit.velocityChoices(for: air).isEmpty, "air against a vacuum rest would be 82 km/s off")
        let vacuum = try XCTUnwrap(Spectrum1D(spectralUnit: .nanometres, fluxUnit: .relative, medium: .vacuum, segments: [segment],
                                              observation: observation, provenance: .init(reader: "test", hdu: nil, detail: "")))
        XCTAssertEqual(SpectralUnit.velocityChoices(for: vacuum).first?.velocity?.convention, .optical, "a wavelength axis: optical first")
    }
}

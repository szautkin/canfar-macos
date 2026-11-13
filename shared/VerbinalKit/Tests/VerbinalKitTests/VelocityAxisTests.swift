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
        XCTAssertTrue(shown.segments[0].spectral.first! < 0 || shown.segments[0].spectral.last! < 0)
        XCTAssertEqual(shown.segments[0].flux, [4, 3, 2, 1], "ascending velocity is descending frequency")
    }

    /// The JCMT CO 2–1 spectrum: its file says the rest, the convention, the
    /// frames and the direction; the axis is offered in each frame, radio
    /// first, the source's frame (LSRK) first.
    func testTheJCMTSpectrumOffersItsVelocities() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "jcmt-acsis-co21-cut", withExtension: "fits", subdirectory: "Fixtures"))
        let spectrum = try XCTUnwrap(SpectrumFile.read(data: try Data(contentsOf: url)).first?.spectrum)
        let o = spectrum.observation
        XCTAssertEqual(o.restFrequency ?? 0, 230.538e9, accuracy: 1)
        XCTAssertEqual(o.velocityConvention, .radio, "DOPPLER")
        XCTAssertEqual(o.sourceFrame, "LSRK", "SSYSSRC")
        XCTAssertEqual(o.line, "CO 2 - 1", "MOLECULE and TRANSITI")
        XCTAssertEqual(o.rightAscension ?? 0, 248.095458333333, accuracy: 1e-9, "OBSRA")
        XCTAssertEqual(o.declination ?? 0, -24.4765555555556, accuracy: 1e-9)

        let choices = SpectralUnit.velocityChoices(for: spectrum)
        XCTAssertEqual(choices.map { "\($0.velocity!.convention.rawValue) \($0.velocity!.frame)" },
                       ["radio LSRK", "radio barycentric", "optical LSRK", "optical barycentric"])
        XCTAssertEqual(choices[1].velocity?.offset, 0, "the file's own frame: no offset")
        XCTAssertEqual(choices[0].velocity?.offset ?? 0, 10_380.70, accuracy: 1, "barycentric to LSRK toward 16293-2422: astropy's")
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

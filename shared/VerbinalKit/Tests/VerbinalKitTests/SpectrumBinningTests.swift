// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// A spectrum binned for an answer (plan 55 `get_spectrum`).
final class SpectrumBinningTests: XCTestCase {
    private func spectrum(_ segments: [[Double]]) throws -> Spectrum1D {
        let made = segments.compactMap { x in
            Spectrum1D.Segment.make(spectral: x, flux: x.map { $0 == 5005 ? .nan : 1 }, uncertainty: x.map { _ in 0.1 })
        }
        return try XCTUnwrap(Spectrum1D(spectralUnit: .angstroms, fluxUnit: .jansky, segments: made,
                                        provenance: .init(reader: "test", hdu: nil, detail: "test")))
    }

    func testBinsAreMeansWithTheirSigmaOverRootN() throws {
        let s = try spectrum([(0..<1000).map { 5000 + Double($0) }])
        let bins = s.binned(maxPoints: 100)
        XCTAssertEqual(bins.count, 1)
        XCTAssertEqual(bins[0].count, 100)
        XCTAssertEqual(bins[0][0].points, 9, "the NaN at 5005 is not a point")
        XCTAssertEqual(bins[0][1].flux, 1)
        XCTAssertEqual(bins[0][1].sigma ?? 0, 0.1 / 10.0.squareRoot(), accuracy: 1e-12)
        XCTAssertEqual(bins[0][1].x, 5014.5)
    }

    func testARangeKeepsOnlyWhatIsInIt() throws {
        let s = try spectrum([(0..<100).map { 5000 + Double($0) }, (0..<100).map { 6000 + Double($0) }])
        let bins = s.binned(maxPoints: 1000, over: 5050...5059)
        XCTAssertEqual(bins.count, 1, "the second segment is outside")
        XCTAssertEqual(bins[0].map(\.x), (50...59).map { 5000 + Double($0) })
    }
}

/// A cube's spaxel as a spectrum (plan 55 tier 1.5, Q6).
final class CubeSpectrumTests: XCTestCase {
    func testAWavelengthCubeKeepsItsAxisAndUnits() throws {
        let axis = SpectralWCS(ctype: "WAVE", cunit: "um", restfrq: nil, table: nil, crval: 4.9, crpix: 1, cdelt: 0.001)
        let s = try XCTUnwrap(Spectrum1D.fromCube([1, 2, .nan, 4], axis: axis, bunit: "MJy/sr", what: "spaxel (3, 4)"))
        XCTAssertEqual(s.spectralUnit, .micrometres)
        XCTAssertEqual(s.segments[0].spectral[1], 4.901, accuracy: 1e-12)
        XCTAssertTrue(s.segments[0].flux[2].isNaN, "a blank channel stays a gap")
        XCTAssertEqual(s.fluxUnit.kind, .perFrequency)
        XCTAssertTrue(s.fluxUnit.perSolidAngle)
        XCTAssertEqual(s.medium, .vacuum)
        XCTAssertEqual(s.provenance.detail, "spaxel (3, 4)")
    }

    func testAVelocityCubeBecomesFrequenciesAndSaysSo() throws {
        let axis = SpectralWCS(ctype: "VRAD", cunit: "km/s", restfrq: 230.538e9, table: nil, crval: -10, crpix: 1, cdelt: 1)
        let s = try XCTUnwrap(Spectrum1D.fromCube([1, 1, 1], axis: axis, bunit: "Jy/beam", what: "spaxel (0, 0)"))
        XCTAssertEqual(s.spectralUnit, .gigahertz)
        // −10 km/s radio: ν = ν₀ (1 − v/c), higher than ν₀; ascending order puts it last.
        XCTAssertEqual(s.segments[0].spectral.last ?? 0, 230.538 * (1 + 10 / 299_792.458), accuracy: 1e-9)
        XCTAssertTrue(s.provenance.assumptions.contains { $0.contains("radio velocity axis") })
    }

    func testAnAxisThatIsNoSpectrumIsNil() {
        let axis = SpectralWCS(ctype: "STOKES", cunit: "", restfrq: nil, table: nil, crval: 1, crpix: 1, cdelt: 1)
        XCTAssertNil(Spectrum1D.fromCube([1, 2], axis: axis, bunit: "", what: "x"))
    }
}

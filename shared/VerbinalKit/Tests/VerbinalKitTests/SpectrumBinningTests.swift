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
        let bins = s.binned(maxPoints: 100).segments
        XCTAssertEqual(bins.count, 1)
        XCTAssertEqual(bins[0].count, 100)
        XCTAssertEqual(bins[0][0].points, 9, "the NaN at 5005 is not a point")
        XCTAssertEqual(bins[0][1].flux, 1)
        XCTAssertEqual(bins[0][1].sigma ?? 0, 0.1 / 10.0.squareRoot(), accuracy: 1e-12)
        XCTAssertEqual(bins[0][1].x, 5014.5)
    }

    /// Plan 59 1.6 (S8): a bin's σ was mean(σ)/√n, which is the mean's σ
    /// only when every σ is the same. It is √Σσ²/n.
    func testABinsSigmaIsTheMeansWithUnequalSigma() throws {
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: [5000, 5001], flux: [1, 1], uncertainty: [1, 3]))
        let s = try XCTUnwrap(Spectrum1D(spectralUnit: .angstroms, fluxUnit: .jansky, segments: [segment],
                                         provenance: .init(reader: "test", hdu: nil, detail: "test")))
        let bin = try XCTUnwrap(s.binned(maxPoints: 1).segments.first?.first)
        XCTAssertEqual(bin.points, 2)
        XCTAssertEqual(bin.sigma ?? 0, (1.0 + 9.0).squareRoot() / 2, accuracy: 1e-12)
    }

    func testARangeKeepsOnlyWhatIsInIt() throws {
        let s = try spectrum([(0..<100).map { 5000 + Double($0) }, (0..<100).map { 6000 + Double($0) }])
        let bins = s.binned(maxPoints: 1000, over: 5050...5059).segments
        XCTAssertEqual(bins.count, 1, "the second segment is outside")
        XCTAssertEqual(bins[0].map(\.x), (50...59).map { 5000 + Double($0) })
    }

    // MARK: - The cap (plan 61 T5)

    /// The QA case: 16 asked of 37 orders gave ~36, one per order. At most
    /// 16 now, binned across the orders along the axis, and said so; every
    /// point is in a bin, none left out.
    func testFewerBinsThanSegmentsAreBinnedAcrossThem() throws {
        let orders = (0..<37).map { order in (0..<100).map { 5000 + Double(order * 100 + $0) } }
        let s = try spectrum(orders)
        let binned = s.binned(maxPoints: 16)
        XCTAssertTrue(binned.merged)
        XCTAssertEqual(binned.segments.count, 1, "one list along the axis")
        XCTAssertEqual(binned.segments[0].count, 16, "every equal stretch of the axis holds points")
        XCTAssertEqual(binned.segments[0].reduce(0) { $0 + $1.points }, 37 * 100 - 1, "every measured point, once (the NaN at 5005 is none)")
        XCTAssertTrue(zip(binned.segments[0], binned.segments[0].dropFirst()).allSatisfy { $0.x < $1.x }, "in order along the axis")
        let width = (8699.0 - 5000.0) / 16
        XCTAssertEqual(binned.segments[0][0].points, Int(width.rounded(.up)) - 1, "the first stretch, 5000–\(5000 + width), less the NaN")
    }

    /// Orders that overlap, as an echelle's do, merge by where they are on
    /// the axis, not by which order a point came from.
    func testOverlappingOrdersMergeByTheAxis() throws {
        let s = try spectrum([(0..<100).map { 6000 + Double($0) }, (0..<100).map { 6050 + Double($0) }])
        let binned = s.binned(maxPoints: 1)
        XCTAssertTrue(binned.merged)
        let bin = try XCTUnwrap(binned.segments.first?.first)
        XCTAssertEqual(bin.points, 200)
        XCTAssertEqual(bin.x, (6000.0 + 6099.0) / 2 / 2 + (6050.0 + 6149.0) / 2 / 2, accuracy: 1e-9)
        XCTAssertEqual(bin.sigma ?? 0, (200 * 0.01).squareRoot() / 200, accuracy: 1e-12)
    }

    /// A segment's share was at least one each, on top of its size's: one
    /// large order and five small ones asked for 10 gave 14.
    func testSharesNeverAddUpToMoreThanTheCap() throws {
        let large = (0..<10_000).map { 10_000 + Double($0) }
        let small = (0..<5).map { order in (0..<5).map { 30_000 + Double(order * 10 + $0) } }
        let binned = try spectrum([large] + small).binned(maxPoints: 10)
        XCTAssertFalse(binned.merged, "10 bins are enough for one in each of the 6 segments")
        XCTAssertEqual(binned.segments.count, 6, "no segment left out")
        XCTAssertEqual(binned.segments.reduce(0) { $0 + $1.count }, 10)
        XCTAssertEqual(binned.segments[0].count, 5, "the large one: one, and the 4 to spare, by its size")
        XCTAssertEqual(BinLayout(counts: [10_000, 5, 5, 5, 5, 5], maxPoints: 10), .perSegment([5, 1, 1, 1, 1, 1]))
        XCTAssertEqual(BinLayout(counts: [0, 7, 0], maxPoints: 3), .perSegment([0, 3, 0]), "an empty segment takes none")
        XCTAssertEqual(BinLayout(counts: [7, 7, 7], maxPoints: 2), .merged(2))
    }

    /// A bin's σ is its points' only when every one of them has one.
    func testABinWithAPointOfUnknownSigmaHasNone() throws {
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: [5000, 5001], flux: [1, 1], uncertainty: [1, .nan]))
        let s = try XCTUnwrap(Spectrum1D(spectralUnit: .angstroms, fluxUnit: .jansky, segments: [segment],
                                         provenance: .init(reader: "test", hdu: nil, detail: "test")))
        let bin = try XCTUnwrap(s.binned(maxPoints: 1).segments.first?.first)
        XCTAssertEqual(bin.points, 2)
        XCTAssertNil(bin.sigma)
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

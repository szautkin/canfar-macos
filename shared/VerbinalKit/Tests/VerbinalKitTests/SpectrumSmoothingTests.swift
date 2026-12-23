// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// Smoothing for the eye (plan 66 P3), against answers known without the
/// code: a kernel's response to one channel, the noise it leaves (1/√n for
/// n channels averaged; √Σw² in general, and as measured on seeded noise),
/// widths adding in quadrature, an area kept.
final class SpectrumSmoothingTests: XCTestCase {
    private func spectrum(_ flux: [Double], sigma: [Double]? = nil, more: [[Double]] = []) throws -> Spectrum1D {
        let first = try XCTUnwrap(Spectrum1D.Segment.make(spectral: flux.indices.map { 1000 + Double($0) }, flux: flux,
                                                          uncertainty: sigma))
        let others = more.compactMap { values in
            Spectrum1D.Segment.make(spectral: values.indices.map { 5000 + Double($0) }, flux: values)
        }
        return try XCTUnwrap(Spectrum1D(spectralUnit: .gigahertz, fluxUnit: .jansky, segments: [first] + others,
                                        provenance: .init(reader: "test", hdu: nil, detail: "test")))
    }

    /// Gaussian noise of σ 1, the same draws every run.
    private func noise(_ count: Int, seed: UInt64) -> [Double] {
        var state = seed
        func uniform() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return (Double(state >> 11) + 0.5) / Double(1 << 53)
        }
        return (0..<count).map { _ in (-2 * log(uniform())).squareRoot() * cos(2 * .pi * uniform()) }
    }

    private func scatter(_ values: ArraySlice<Double>) -> Double {
        let mean = values.reduce(0, +) / Double(values.count)
        return (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count - 1)).squareRoot()
    }

    /// Hanning is ¼ ½ ¼: one bright channel spreads to its neighbours so,
    /// and σ goes down by √(3/8).
    func testHanningIsTheRadioAstronomersThreeChannels() throws {
        var flux = [Double](repeating: 0, count: 11)
        flux[5] = 1
        let smoothed = try spectrum(flux, sigma: Array(repeating: 1, count: 11)).smoothed(.hanning).segments[0]
        XCTAssertEqual(Array(smoothed.flux[3...7]), [0, 0.25, 0.5, 0.25, 0])
        XCTAssertEqual(smoothed.uncertainty?[5] ?? 0, (3.0 / 8).squareRoot(), accuracy: 1e-12)
        XCTAssertEqual(smoothed.spectral, (0..<11).map { 1000 + Double($0) }, "the axis as it was: the channels kept")
    }

    /// Averaging n channels takes the noise down by √n: the σ said, and the
    /// scatter measured on noise.
    func testTheNoiseLeftIsTheSigmaSaid() throws {
        let draws = noise(40000, seed: 2026_11_14)
        // A Gaussian of σk channels: Σw² → 1/(2√π σk). In parts: Swift 6.1 (CI's Xcode 16.4) cannot
        // type-check it inside the list.
        let fwhmPerSigma: Double = 2 * (2 * log(2.0)).squareRoot()
        let gaussianSumOfSquares: Double = 2 * Double.pi.squareRoot() * 10 / fwhmPerSigma
        let cases: [(SpectrumSmoothing, Double)] = [
            (.boxcar(3), 1 / 3.0.squareRoot()), (.boxcar(5), 1 / 5.0.squareRoot()), (.boxcar(9), 1.0 / 3),
            (.hanning, (3.0 / 8).squareRoot()),
            (.gaussian(fwhm: 10), 1 / gaussianSumOfSquares.squareRoot()),
        ]
        let noisy = try spectrum(draws, sigma: Array(repeating: 1, count: draws.count))
        for (smoothing, expected) in cases {
            let smoothed = noisy.smoothed(smoothing).segments[0]
            XCTAssertEqual(smoothed.uncertainty?[20000] ?? 0, expected, accuracy: expected * 0.005, "\(smoothing): said")
            XCTAssertEqual(scatter(smoothed.flux[100..<39900]), expected, accuracy: expected * 0.03, "\(smoothing): measured")
        }
    }

    /// A Gaussian line smoothed by a Gaussian is wider in quadrature — FWHM
    /// 8 and 6 channels make 10 — and holds the same area.
    func testAGaussianWidensALineInQuadratureAndKeepsItsArea() throws {
        let sigmaLine = 8 / (2 * (2 * log(2.0)).squareRoot())
        let line = (0..<201).map { exp(-pow(Double($0) - 100, 2) / (2 * sigmaLine * sigmaLine)) }
        let smoothed = try spectrum(line).smoothed(.gaussian(fwhm: 6)).segments[0].flux
        func fwhm(_ values: [Double]) -> Double {
            let area = values.reduce(0, +)
            let variance = values.indices.reduce(0) { $0 + values[$1] * pow(Double($1) - 100, 2) } / area
            return variance.squareRoot() * 2 * (2 * log(2.0)).squareRoot()
        }
        XCTAssertEqual(fwhm(smoothed), 10, accuracy: 0.05)
        XCTAssertEqual(smoothed.reduce(0, +), line.reduce(0, +), accuracy: 1e-9)
        XCTAssertLessThan(smoothed.max() ?? 1, 1, "lower at its peak")
    }

    /// At an edge the channels there are used, their weights summing to 1:
    /// a flat spectrum stays flat to its ends, and the first channel's σ is
    /// that of the mean of the five it has.
    func testAFlatSpectrumStaysFlatToItsEnds() throws {
        let smoothed = try spectrum(Array(repeating: 5, count: 20), sigma: Array(repeating: 1, count: 20))
            .smoothed(.boxcar(9)).segments[0]
        for value in smoothed.flux { XCTAssertEqual(value, 5, accuracy: 1e-12) }
        XCTAssertEqual(smoothed.uncertainty?[0] ?? 0, 1 / 5.0.squareRoot(), accuracy: 1e-12)
        XCTAssertEqual(smoothed.uncertainty?[10] ?? 0, 1.0 / 3, accuracy: 1e-12)
    }

    /// A gap stays a gap, and its neighbours never borrow from it.
    func testAGapStaysAGapAndIsNotBorrowedFrom() throws {
        let smoothed = try spectrum([1, 2, .nan, 4, 5]).smoothed(.boxcar(3)).segments[0].flux
        XCTAssertEqual(smoothed[0], 1.5)
        XCTAssertEqual(smoothed[1], 1.5)
        XCTAssertTrue(smoothed[2].isNaN)
        XCTAssertEqual(smoothed[3], 4.5)
        XCTAssertEqual(smoothed[4], 4.5)
    }

    /// Unequal σ combine as a weighted mean's: √Σw²σ².
    func testUnequalSigmasCombineAsAWeightedMeans() throws {
        let smoothed = try spectrum([0, 0, 0], sigma: [1, 2, 3]).smoothed(.hanning).segments[0]
        XCTAssertEqual(smoothed.uncertainty?[1] ?? 0, (1.0 / 16 + 4.0 / 4 + 9.0 / 16).squareRoot(), accuracy: 1e-12)
        let unknown = try spectrum([0, 0, 0], sigma: [1, .nan, 1]).smoothed(.hanning).segments[0]
        XCTAssertTrue(unknown.uncertainty?[1].isNaN ?? false, "a σ not known makes the mean's not known")
    }

    /// An echelle's orders are smoothed each on its own: one never borrows
    /// from the next.
    func testEachOrderIsSmoothedOnItsOwn() throws {
        let smoothed = try spectrum([0, 0, 0], more: [[10, 10, 10]]).smoothed(.boxcar(9))
        XCTAssertEqual(smoothed.segments[0].flux, [0, 0, 0])
        // Borrowing from the other order would make them near 5, not 10 to rounding.
        for value in smoothed.segments[1].flux { XCTAssertEqual(value, 10, accuracy: 1e-12) }
    }

    /// None is the spectrum as read; each choice offered is found by its name.
    func testNoneIsTheSpectrumAsReadAndEachChoiceHasAName() throws {
        let s = try spectrum([1, 5, 2])
        XCTAssertEqual(s.smoothed(.none), s)
        for choice in SpectrumSmoothing.offered { XCTAssertEqual(SpectrumSmoothing(id: choice.id), choice, choice.id) }
        XCTAssertEqual(SpectrumSmoothing.offered.map(\.id),
                       ["none", "hanning", "boxcar3", "boxcar5", "boxcar9", "gaussian2", "gaussian3", "gaussian5", "gaussian10"])
        XCTAssertNil(SpectrumSmoothing(id: "boxcar4"))
    }
}

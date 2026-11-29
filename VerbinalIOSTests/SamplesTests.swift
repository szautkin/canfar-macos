// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import VerbinalKit
import XCTest

/// The samples bundled for the first run (plan 49 D4; the spectrum, plan 90):
/// each one listed is in Verbinal/iOS/Samples, small, whole by its own
/// CHECKSUM and DATASUM, and credits where it came from.
final class SamplesTests: XCTestCase {
    private func url(_ sample: iOSSample) -> URL {
        // …/VerbinalIOSTests/<this file> → the repository → the samples' folder.
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Verbinal/iOS/Samples").appendingPathComponent(sample.resource)
    }

    func testEachSampleIsSmallWholeAndCredited() async throws {
        XCTAssertEqual(iOSSample.all.count, 3)
        var total = 0
        for sample in iOSSample.all {
            let url = url(sample)
            let bytes = try Data(contentsOf: url)
            total += bytes.count
            let units = try await FITSCube.parseStructure(source: LocalFileCubeSource(url: url))
            XCTAssertEqual(units.count, 1, sample.resource)
            XCTAssertEqual(FITSVerify.integrity(of: units[0], headerStart: 0, in: bytes), .intact, sample.resource)
            let header = String(decoding: bytes.prefix(2880 * 4), as: UTF8.self)
            XCTAssertTrue(header.contains("Credit: NASA"), "\(sample.resource) credits the observation")
            XCTAssertTrue(header.contains("cut down for Verbinal"), "\(sample.resource) says what was done to it")
        }
        XCTAssertLessThan(total, 2_000_000, "the samples stay under 2 MB together")
    }

    /// Each holds what its place shows, read from its headers as the router reads them.
    func testTheImageOpensInFITSTheCubeInCubeAndTheSpectrumInSpec() async throws {
        let contents = try await iOSSample.all.asyncMap { sample in
            FITSContent.of(try await FITSCube.parseStructure(source: LocalFileCubeSource(url: url(sample))))
        }
        XCTAssertEqual(contents, [.image, .cube, .spectrum])
        XCTAssertEqual(iOSSample.all.map(\.place), [.fits, .cube, .spec])
        XCTAssertEqual(iOSSample.listed(forSpec: false).map(\.place), [.fits, .cube])
        XCTAssertEqual(iOSSample.listed(forSpec: true).map(\.place), [.spec])
    }

    /// The spectrum reads as Spec reads it: GN-z11 in JWST's vacuum
    /// wavelengths, its 80 channels in µm, H-gamma at z = 10.6 the brightest
    /// of its stretch, and no σ, as the cube had none.
    func testTheSpectrumIsGNz11sHGammaAtRedshift10point6() throws {
        let sample = try XCTUnwrap(iOSSample.all.first { $0.place == .spec })
        let read = try XCTUnwrap(SpectrumFile.read(data: try Data(contentsOf: url(sample)), url: url(sample)).first?.spectrum)
        XCTAssertEqual(read.observation.object, "GN-z11")
        XCTAssertEqual(read.pointCount, 80)
        XCTAssertEqual(read.medium, .vacuum)
        XCTAssertFalse(read.hasUncertainty)
        let segment = try XCTUnwrap(read.segments.first)
        let hGamma = 0.434169 * (1 + 10.6)
        let line = segment.spectral.indices.filter { abs(segment.spectral[$0] - hGamma) < 0.003 }
        let rest = segment.spectral.indices.filter { abs(segment.spectral[$0] - hGamma) > 0.008 }
        let mean = { (indices: [Int]) in indices.map { segment.flux[$0] }.reduce(0, +) / Double(indices.count) }
        XCTAssertGreaterThan(mean(line), 1.4 * mean(rest), "H-gamma stands above the continuum")
    }
}

private extension Array {
    func asyncMap<T>(_ transform: (Element) async throws -> T) async rethrows -> [T] {
        var out: [T] = []
        for element in self { out.append(try await transform(element)) }
        return out
    }
}

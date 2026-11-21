// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

private func c(_ key: String, _ value: String) -> String { FITSBytes.card(key, value) }

/// A file read where it is, a range at a time, as `RemoteCubeDataSource` reads.
private struct Ranged: CubeDataSource {
    let name: String
    let bytes: Data
    var size: Int { bytes.count }
    func read(offset: Int, length: Int) async throws -> Data {
        bytes.subdata(in: offset..<min(offset + length, bytes.count))
    }
}

/// Which of an observation's files hold a spectrum, from their headers
/// read where they are (plan 55 tier 1.5) — TOI-1235's planes, as CADC
/// lists them (2026-11-08): the `_x1d` among an `_flt` and an `_x2d` of
/// the same `productType`.
final class PlaneSpectraTests: XCTestCase {
    private func artifact(_ name: String, _ type: String? = "science") -> CAOM2Observation.Artifact {
        .init(uri: "mast:HST/product/\(name)", productType: type, releaseType: "data", contentLength: 1, contentType: nil, contentChecksum: nil)
    }

    private func plane(_ id: String, _ type: String?, level: Int?, _ artifacts: [CAOM2Observation.Artifact]) -> CAOM2Observation.Plane {
        .init(productID: id, creatorID: nil, metaRelease: nil, dataRelease: nil, dataProductType: type, calibrationLevel: level,
              provenance: nil, metrics: nil, quality: nil, position: nil, energy: nil, time: nil, polarization: nil, artifacts: artifacts)
    }

    private func observation(_ planes: [CAOM2Observation.Plane]) -> CAOM2Observation {
        .init(collection: "HST", observationID: "ofhjnq010", observationType: nil, intent: nil, sequenceNumber: nil,
              metaRelease: nil, algorithm: nil, proposal: nil, target: nil, telescope: nil, instrument: nil, environment: nil,
              planes: planes)
    }

    private var toi1235: CAOM2Observation {
        observation([
            plane("ofhjnq010-RAW_STANDARD", "spectrum", level: 1, [artifact("ofhjnq010_raw.fits"), artifact("ofhjnq010_spt.fits", "auxiliary")]),
            plane("ofhjnq010-CALIBRATED", "spectrum", level: 2, [
                artifact("ofhjnq010_flt.fits"), artifact("ofhjnq010_x1d.fits"), artifact("ofhjnq010_x1d.png", "preview"),
                artifact("ofhjnq010_x2d.fits"), artifact("ofhjnq010_x1d.fits.gz"),
            ]),
        ])
    }

    func testThePlanesAndFilesRead() {
        let named = PlaneSpectra.planes(of: toi1235, productID: "ofhjnq010-CALIBRATED")
        XCTAssertEqual(named.map(\.productID), ["ofhjnq010-CALIBRATED"], "the plane the product names")
        let none = PlaneSpectra.planes(of: toi1235, productID: "ofhjnq010")
        XCTAssertEqual(none.map(\.productID), ["ofhjnq010-CALIBRATED", "ofhjnq010-RAW_STANDARD"], "names none: the spectra, calibrated first")
        let files = PlaneSpectra.candidates(in: none).map { PlaneSpectra.File.name(of: $0.artifact.uri) }
        // A gzip is read since the person's word of 2026-11-21 (QA 76 V2); before, nothing compressed was.
        XCTAssertEqual(files, ["ofhjnq010_flt.fits", "ofhjnq010_x1d.fits", "ofhjnq010_x2d.fits", "ofhjnq010_x1d.fits.gz",
                               "ofhjnq010_raw.fits"],
                       "science FITS, gzip ones too: no preview, no auxiliary")
        let many = plane("p", nil, level: nil, (0..<20).map { artifact("f\($0).fits", nil) })
        XCTAssertEqual(PlaneSpectra.candidates(in: [many]).count, PlaneSpectra.limit)
    }

    func testTheSpectrumIsFoundByItsHeaders() async throws {
        let picture = FITSBytes.image([c("CTYPE1", "'RA---TAN'"), c("CRVAL1", "10.0"), c("CDELT1", "0.001")],
                                      rows: [[1, 2, 3], [4, 5, 6], [7, 8, 9]])
        let spectrum = try SpectrumReaderTests.fixture("x1d-echelle")
        // A gzip's headers, read where it is by ranges, as CADC keeps 1941103i.fits (QA 76 V2).
        let gzip = try XCTUnwrap(Bundle.module.url(forResource: "x1d-echelle.fits", withExtension: "gz", subdirectory: "Fixtures"))
        let bytes: [String: Data] = ["ofhjnq010_flt.fits": picture, "ofhjnq010_x1d.fits": spectrum,
                                     "ofhjnq010_x2d.fits": picture, "ofhjnq010_x1d.fits.gz": try Data(contentsOf: gzip)]
        let found = await PlaneSpectra.find(in: PlaneSpectra.planes(of: toi1235, productID: "ofhjnq010")) { artifact in
            let name = PlaneSpectra.File.name(of: artifact.uri)
            return bytes[name].map { Ranged(name: name, bytes: $0) }
        }
        XCTAssertEqual(found.map(\.name), ["ofhjnq010_flt.fits", "ofhjnq010_x1d.fits", "ofhjnq010_x2d.fits", "ofhjnq010_x1d.fits.gz",
                                           "ofhjnq010_raw.fits"])
        XCTAssertEqual(found.map(\.content), [.image, .spectrum, .image, .spectrum, .nothing],
                       "the raw one could not be read: nothing, not a guess")
        XCTAssertEqual(found.filter(\.isSpectrum).map(\.plane), ["ofhjnq010-CALIBRATED", "ofhjnq010-CALIBRATED"])
        let garbage = await FITSContent.of(source: Ranged(name: "x", bytes: Data("not a FITS file".utf8)))
        XCTAssertEqual(garbage, .nothing)
    }
}

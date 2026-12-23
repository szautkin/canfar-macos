// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// Where a figure's data came from (plan 56 part B, the person: "we miss
/// the observation source … for all three export flows").
@MainActor
final class ObservationSourceTests: XCTestCase {
    private let x1d = URL(fileURLWithPath: "/tmp/research/ofhjnq010_x1d.fits")
    private let publisherID = "ivo://cadc.nrc.ca/HST?ofhjnq010/ofhjnq010_x1d"

    private func origins() -> FileOrigins {
        let origins = FileOrigins(persistence: nil)
        let key = publisherID
        origins.research = { url in url.lastPathComponent == "ofhjnq010_x1d.fits" ? "caom:\(key)/ofhjnq010_x1d.fits" : nil }
        origins.archive = { recordKey in
            recordKey == key ? .init(collection: "HST", observationID: "ofhjnq010", publisherID: key, cutout: false) : nil
        }
        return origins
    }

    func testAResearchFileSaysItsObservation() throws {
        let source = try XCTUnwrap(ObservationSource.of(x1d, program: "17204", origins: origins()))
        XCTAssertEqual(source.line, "CADC · HST · ofhjnq010 · \(publisherID) · " + String(localized: "program 17204"))
        let meta = Dictionary(uniqueKeysWithValues: source.meta)
        XCTAssertEqual(meta["archive"], "CADC")
        XCTAssertEqual(meta["publisher_id"], publisherID, "the publisher ID, slashes and all")
        XCTAssertEqual(meta["observation_id"], "ofhjnq010")
        XCTAssertEqual(meta["program"], "17204")
    }

    func testStorageAndTheMacSayWhereTheFileIs() throws {
        let origins = origins()
        let fromStorage = URL(fileURLWithPath: "/tmp/download/m31.fits")
        origins.noteFromStorage(fromStorage, path: "projects/m31/m31.fits")
        XCTAssertEqual(ObservationSource.of(fromStorage, program: nil, origins: origins)?.line,
                       String(localized: "CANFAR storage") + " · projects/m31/m31.fits")
        let local = URL(fileURLWithPath: "/tmp/elsewhere/mine.fits")
        XCTAssertEqual(ObservationSource.of(local, program: nil, origins: origins)?.line,
                       String(localized: "This Mac") + " · mine.fits")
        XCTAssertEqual(ObservationSource.of(local, program: nil, origins: origins)?.meta.isEmpty, true)
        XCTAssertNil(ObservationSource.of(nil, program: nil, origins: origins))
    }

    func testACutoutSaysSo() throws {
        let origins = FileOrigins(persistence: nil)
        origins.research = { _ in "caom:\(self.publisherID)#cut1/cut.fits" }
        origins.archive = { key in
            key.hasSuffix("#cut1") ? .init(collection: "HST", observationID: "ofhjnq010", publisherID: self.publisherID, cutout: true) : nil
        }
        let line = try XCTUnwrap(ObservationSource.of(URL(fileURLWithPath: "/tmp/cut.fits"), program: nil, origins: origins)?.line)
        XCTAssertTrue(line.contains(String(localized: "cutout")), line)
    }

    /// Every plate is told: the FITS image's caption reads the program, and
    /// the figure's file names where it is.
    func testTheFiguresCarryTheirSource() async throws {
        let image = try FITSTestFixtures.writeImage()
        defer { try? FileManager.default.removeItem(at: image) }
        let fits = FITSViewerModel()
        await fits.open(url: image)
        XCTAssertEqual(fits.figureCaption.program, "13691", "HST's PROPOSID")
        XCTAssertEqual(ObservationSource.of(fits.figureCaption.fileURL, program: fits.figureCaption.program,
                                            origins: FileOrigins(persistence: nil))?.line,
                       "\(String(localized: "This Mac")) · \(image.lastPathComponent) · \(String(localized: "program 13691"))")

        let cubeURL = try FITSTestFixtures.writeCube()
        defer { try? FileManager.default.removeItem(at: cubeURL) }
        let cube = CubeViewerModel()
        await cube.open(url: cubeURL)
        XCTAssertEqual(cube.figureMetadata().source, "\(String(localized: "This Mac")) · \(cubeURL.lastPathComponent)")
    }
}

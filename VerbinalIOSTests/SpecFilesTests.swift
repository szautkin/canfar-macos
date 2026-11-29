// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest

/// Which files Spec opens on iPhone and iPad (plan 90), and which only Spec
/// opens: what Spec Viewer reads, by name, gzip or not.
final class SpecFilesTests: XCTestCase {
    func testSpecOpensFITSAndTablesAndTheirGzip() {
        for name in ["o4qx01010_x1d.fits", "spec.FIT", "a.fts", "x1d.fits.gz", "1941103i.fits.GZ",
                     "sed.csv", "spectrum.ecsv", "lines.txt", "columns.dat", "table.csv.gz"] {
            XCTAssertTrue(iOSSpecFiles.opens(name: name), name)
        }
    }

    func testSpecLeavesOutWhatItCannotRead() {
        for name in ["picture.png", "notes.md", "run.json", "archive.tar.gz", "noextension", "data.gz"] {
            XCTAssertFalse(iOSSpecFiles.opens(name: name), name)
        }
    }

    /// A table opens only in Spec, from wherever it is picked; a FITS file
    /// goes where what it holds belongs.
    func testOnlyTablesAreSpecsAlone() {
        for name in ["sed.csv", "spectrum.ecsv", "lines.txt", "columns.dat", "table.csv.gz"] {
            XCTAssertTrue(iOSSpecFiles.isTable(name: name), name)
        }
        for name in ["x1d.fits", "x1d.fits.gz", "cube.fits", "picture.png"] {
            XCTAssertFalse(iOSSpecFiles.isTable(name: name), name)
        }
    }

    func testTheExtensionIsTheOneUnderAGzips() {
        XCTAssertEqual(iOSSpecFiles.innerExtension("x1d.fits.gz"), "fits")
        XCTAssertEqual(iOSSpecFiles.innerExtension("SED.CSV"), "csv")
        XCTAssertEqual(iOSSpecFiles.innerExtension("data.gz"), "")
    }
}

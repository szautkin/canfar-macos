// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// A Research record is all its files (plan 57). The person's report
/// (2026-11-05): TDE2025AARM, WDFS0458-56 and TOI-133 kept their `_x1d` on
/// the Mac and in storage, fetched by name, and Research said "not
/// downloaded"; TOI-1235's `_x1d` beside its `_flt` could not be opened.
@MainActor
final class ResearchEveryFileTests: XCTestCase {
    private func record(main: String = "", files: [KeptFile]) -> DownloadedObservation {
        var record = DownloadedObservation(publisherID: "ivo://cadc.nrc.ca/mirror/HST?ofpe01020/ofpe01020-CALIBRATED",
                                           collection: "HST", observationID: "ofpe01020", targetName: "TDE2025AARM",
                                           instrument: "STIS/FUV-MAMA", filter: "G140L", ra: "", dec: "", startDate: "",
                                           calLevel: "2", localPath: main)
        if !main.isEmpty { record.fileSize = 10_535_040 }
        record.files = files
        return record
    }

    private func x1d(_ path: String = "/tmp/research/ofpe01020_x1d.fits", storage: String? = "Verbinal-Results/research/ofpe01020_x1d.fits") -> KeptFile {
        KeptFile(name: (path as NSString).lastPathComponent, localPath: path, bookmarkData: nil, size: 77_760,
                 downloadedAt: Date(), storagePath: storage)
    }

    func testARecordWhoseOnlyFileIsItsSpectrumIsKept() {
        let only = record(files: [x1d()])
        XCTAssertFalse(only.hasMainFile, "no main file: it was fetched by name")
        XCTAssertTrue(only.hasFiles)
        XCTAssertEqual(only.places, FilePlaces(onMac: true, inStorage: true), "on the Mac and in storage")
        XCTAssertEqual(only.filesSize, 77_760)
        XCTAssertEqual(only.openableFiles.map(\.name), ["ofpe01020_x1d.fits"], "Open reaches it")

        let both = record(main: "/tmp/research/ofhjnq010_flt.fits", files: [x1d()])
        XCTAssertEqual(both.openableFiles.map(\.name), ["ofhjnq010_flt.fits", "ofpe01020_x1d.fits"],
                       "the main file first — Open's — then the spectrum for Open In")
        XCTAssertEqual(both.filesSize, 10_535_040 + 77_760)

        let saved = record(files: [])
        XCTAssertFalse(saved.hasFiles, "kept to read about: not downloaded, rightly")
        XCTAssertEqual(saved.places, FilePlaces(onMac: false, inStorage: false))
        let away = record(files: [x1d("", storage: "Verbinal-Results/research/ofpe01020_x1d.fits")])
        XCTAssertEqual(away.places, FilePlaces(onMac: false, inStorage: true))
        XCTAssertTrue(away.openableFiles.isEmpty, "nothing on this Mac to open")
    }

    func testTheToolSaysItIsKept() throws {
        let file = FileOut(name: "ofpe01020_x1d.fits", localPath: "/tmp/research/ofpe01020_x1d.fits", fileExists: true,
                           size: 77_760, downloadedAtISO: "2026-11-04T09:02:10Z",
                           storagePath: "Verbinal-Results/research/ofpe01020_x1d.fits", places: "both")
        let out = DownloadedObservationOut(id: "74D6FA59", publisherID: "ivo://cadc.nrc.ca/mirror/HST?ofpe01020/ofpe01020-CALIBRATED",
                                           collection: "HST", observationID: "ofpe01020", targetName: "TDE2025AARM",
                                           instrument: "STIS/FUV-MAMA", filter: "G140L", calLevel: "2", localPath: "",
                                           fileExists: false, fileSize: nil, downloadedAt: Date(), files: [file])
        let entry = ListDownloadedObservationsTool.Output.Entry(out)
        XCTAssertTrue(entry.downloaded, "its spectrum is on this Mac")
        XCTAssertFalse(entry.mainFile)
        XCTAssertEqual(entry.places, "both")

        let gone = FileOut(name: "x.fits", localPath: "/tmp/gone.fits", fileExists: false, size: nil, downloadedAtISO: "")
        let missing = DownloadedObservationOut(id: "1", publisherID: "p", collection: "HST", observationID: "o", targetName: "",
                                               instrument: "", filter: "", calLevel: "", localPath: "", fileExists: false,
                                               fileSize: nil, downloadedAt: Date(), files: [gone])
        XCTAssertFalse(ListDownloadedObservationsTool.Output.Entry(missing).downloaded, "a file that is not there is not kept")
    }

    /// Open In reaches each file: TOI-1235's `_x1d` opens in Spec Viewer.
    func testEachFileOpensInItsViewer() async throws {
        let state = AppState()
        let spectrum = try FITSTestFixtures.writeSpectrumTable()
        addTeardownBlock { try? FileManager.default.removeItem(at: spectrum) }
        let image = try FITSTestFixtures.writeImage()
        addTeardownBlock { try? FileManager.default.removeItem(at: image) }
        let kept = KeptFile(name: spectrum.lastPathComponent, localPath: spectrum.path, bookmarkData: nil, size: nil,
                            downloadedAt: Date())
        let toi = record(main: image.path, files: [kept])
        var opened: [(URL, AppState.FileViewer?)] = []
        state.researchModel.onOpenFile = { url, viewer in opened.append((url, viewer)) }

        let contents = await ObservationDetailView.contents(of: toi.openableFiles)
        XCTAssertEqual(contents[image.lastPathComponent], .image)
        XCTAssertEqual(contents[spectrum.lastPathComponent], .spectrum, "Open In offers Spec Viewer for it")

        state.researchModel.open(kept, of: toi, in: .spec)
        XCTAssertEqual(opened.last?.0.lastPathComponent, spectrum.lastPathComponent)
        XCTAssertEqual(opened.last?.1, .spec)
    }
}

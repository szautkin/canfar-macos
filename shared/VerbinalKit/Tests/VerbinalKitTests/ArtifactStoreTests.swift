// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// Which archive files CADC keeps, as its data service answered on 2026-11-11
/// (plan 55): a CADC link is built only for those.
final class ArtifactStoreTests: XCTestCase {
    private let endpoints = APIEndpoints()

    func testWhatCADCServedIsKept() {
        for uri in [
            "cadc:CFHT/2206785o.fits.fz", "gemini:GEMINI/TX20071024_RED.5015.fits",
            "mast:HST/product/na6a07esq_raw.fits", "mast:JWST/product/jw03707122001_rateints.fits",
            "esa:EUCLID/Q1/EUC_MER_TILE.fits", "casda:RACS/RACS-DR1_2041-62A.fits", "nrao:VLASS/VLASS3.1.I.fits",
        ] {
            XCTAssertTrue(ArtifactStore.keptAtCADC(uri), uri)
            XCTAssertNotNil(endpoints.dataPubURL(forArtifactURI: uri), uri)
        }
    }

    func testWhatCADCAnswered404ForIsNotKept() {
        for uri in [
            "sdss:sdss/spectro/redux/26/spectra/0520/spec-0520-52288-0266.fits",
            "mast:TESS/product/tess2021038194908-s0034-1-1-0204-s_ffir.fits",
            "noao:c09i_160504_052936_ori.fits.fz", "lsst:dp1/LSSTComCam/deep_coadd.fits",
            "chandra:5/2925/primary/", "vos://cadc.nrc.ca!vault/APASS/north/n111130.0531.cat",
        ] {
            XCTAssertFalse(ArtifactStore.keptAtCADC(uri), uri)
            XCTAssertNil(endpoints.dataPubURL(forArtifactURI: uri), "no CADC link for \(uri)")
        }
    }

    func testAnUnknownSchemeIsNotAssumedToBeCADCs() {
        XCTAssertFalse(ArtifactStore.keptAtCADC("newarchive:THING/file.fits"))
        XCTAssertFalse(ArtifactStore.keptAtCADC("mastHST/product/x.fits"), "the beginning must match whole")
    }

    func testAKeptFileIsAddressedAtCADC() {
        let address = ArtifactStore.address(of: "cadc:DAO/dao_c182_2017_019392.fits", dataLink: [:], endpoints: endpoints)
        XCTAssertEqual(address.url?.absoluteString, "https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/data/pub/DAO/dao_c182_2017_019392.fits")
        XCTAssertTrue(address.atCADC)
    }

    func testAFileKeptElsewhereTakesDataLinksAddressAndSaysSo() throws {
        let sdss = try XCTUnwrap(URL(string: "https://dr14.sdss.org/sas/dr14/sdss/spectro/redux/26/spectra/0520/spec-0520-52288-0266.fits"))
        let address = ArtifactStore.address(
            of: "sdss:sdss/spectro/redux/26/spectra/0520/spec-0520-52288-0266.fits",
            dataLink: ["spec-0520-52288-0266.fits": sdss], endpoints: endpoints)
        XCTAssertEqual(address.url, sdss)
        XCTAssertFalse(address.atCADC)
    }

    func testDataLinksAddressOnCADCIsCADCs() throws {
        let url = try XCTUnwrap(URL(string: "https://cadc-west-01.canfar.net/raven/files/lsst/deep_coadd.fits"))
        let address = ArtifactStore.address(of: "lsst:dp1/LSSTComCam/deep_coadd.fits", dataLink: ["deep_coadd.fits": url], endpoints: endpoints)
        XCTAssertEqual(address.url, url)
        XCTAssertTrue(address.atCADC)
    }

    func testNoAddressIsInvented() {
        let address = ArtifactStore.address(of: "noao:c09i_160504_052936_ori.fits.fz", dataLink: [:], endpoints: endpoints)
        XCTAssertNil(address.url)
        XCTAssertFalse(address.atCADC)
    }

    func testCADCHostsAreTold() {
        XCTAssertTrue(endpoints.isCADC(URL(string: "https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/data/pub/x")))
        XCTAssertTrue(endpoints.isCADC(URL(string: "https://ws-uv.canfar.net/arc/files/x")))
        XCTAssertFalse(endpoints.isCADC(URL(string: "https://dr14.sdss.org/sas/x")))
        XCTAssertFalse(endpoints.isCADC(URL(string: "https://evilcanfar.net/x")), "a lookalike is not a subdomain")
        XCTAssertFalse(endpoints.isCADC(nil))
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// What a name or an id may do to an address, and where the token may go.
final class RequestAddressTests: XCTestCase {
    private let endpoints = APIEndpoints()

    func testAnIdStaysOneSegment() {
        XCTAssertEqual(endpoints.sessionURL("abc123"), "https://ws-uv.canfar.net/skaha/v1/session/abc123")
        XCTAssertEqual(endpoints.sessionURL("a/app/b?x#y"), "https://ws-uv.canfar.net/skaha/v1/session/a%2Fapp%2Fb%3Fx%23y")
        XCTAssertEqual(endpoints.desktopAppURL("s", ".."), "https://ws-uv.canfar.net/skaha/v1/session/s/app/%2E%2E")
        XCTAssertEqual(endpoints.storageURL("a/.."), "https://ws-uv.canfar.net/arc/nodes/home/a%2F..?limit=0")
    }

    func testAnArtifactNamesNoOtherFolder() {
        XCTAssertNil(endpoints.dataPubURL(forArtifactURI: "cadc:JCMT/../../x"))
        XCTAssertNil(endpoints.dataPubURL(forArtifactURI: "cadc:///"))
        XCTAssertEqual(endpoints.dataPubURL(forArtifactURI: "cadc:/JCMT/x.fits")?.absoluteString,
                       "https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/data/pub/JCMT/x.fits")
    }

    func testAnExternalWebPagesHostGetsNoToken() {
        let moved = APIEndpoints(skahaBaseURL: "https://skaha.example.org/skaha", externalBaseURL: "https://www.example.com")
        let hosts = NetworkClient.trustedHostSuffixes(from: moved)
        XCTAssertTrue(hosts.contains("skaha.example.org"))
        XCTAssertFalse(hosts.contains("www.example.com"))
        XCTAssertTrue(NetworkClient.defaultCADCHosts.allSatisfy(hosts.contains))
    }
}

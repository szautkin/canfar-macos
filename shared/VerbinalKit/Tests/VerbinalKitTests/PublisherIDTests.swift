// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

final class PublisherIDTests: XCTestCase {

    /// CADC's mirrors of HST and JWST end in `/mirror`, which is no collection: the ID and the metadata
    /// service's URI name the same observation.
    func testAMirrorsCollectionIsTheOneItMirrors() throws {
        for text in ["ivo://cadc.nrc.ca/JWST/mirror?jw01147/jw01147-c1001", "ivo://cadc.nrc.ca/JWST?jw01147/jw01147-c1001",
                     "ivo://cadc.nrc.ca/JWST/MIRROR/?jw01147/jw01147-c1001", "caom:JWST/jw01147/jw01147-c1001"] {
            let id = try XCTUnwrap(PublisherID(text), text)
            XCTAssertEqual([id.collection, id.observationID, id.productID], ["JWST", "jw01147", "jw01147-c1001"], text)
            XCTAssertEqual(CAOM2Observation.observationURI(fromPublisherID: text), "caom:JWST/jw01147", text)
        }
        XCTAssertNil(PublisherID("ivo://cadc.nrc.ca/mirror?jw01147"), "no collection beside it")
    }

    /// Every form but the slash and the bare one is `PublisherID`'s to read; those two are only the URI's.
    func testTheURIAlsoTakesTheSlashAndBareForms() {
        for text in ["ivo://cadc.nrc.ca/CFHT/22803", "ivo://cadc.nrc.ca/CFHT/22803/22803p", "ivo://cadc.nrc.ca/CFHT/22803?",
                     "CFHT?22803", "CFHT?22803/22803p"] {
            XCTAssertNil(PublisherID(text), text)
            XCTAssertEqual(CAOM2Observation.observationURI(fromPublisherID: text), "caom:CFHT/22803", text)
        }
    }
}

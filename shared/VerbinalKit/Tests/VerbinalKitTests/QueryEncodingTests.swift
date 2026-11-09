// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// A "+" in a query value reaches CADC as a "+", not a space (found
/// 2026-11-09: "caom:CFHTMEGAPIPE/G007.194.917+27.997" was answered 400).
final class QueryEncodingTests: XCTestCase {
    func testAPlusIsSentAsItselfAndASpaceAsASpace() throws {
        var components = try XCTUnwrap(URLComponents(string: "https://ws.cadc-ccda.hia-iha.nrc-cnrc.gc.ca/caom2ops/meta"))
        components.setQueryItemsEncodingPlus([
            URLQueryItem(name: "ID", value: "caom:CFHTMEGAPIPE/G007.194.917+27.997"),
            URLQueryItem(name: "QUERY", value: "SELECT ra + 1 FROM t"),
        ])
        let url = try XCTUnwrap(components.url).absoluteString
        XCTAssertTrue(url.contains("ID=caom:CFHTMEGAPIPE/G007.194.917%2B27.997"), url)
        XCTAssertTrue(url.contains("QUERY=SELECT%20ra%20%2B%201%20FROM%20t"), url)
        XCTAssertFalse(url.contains("+"), url)
        // Read back as the service reads it: the value as given.
        XCTAssertEqual(URLComponents(string: url)?.queryItems?.first?.value, "caom:CFHTMEGAPIPE/G007.194.917+27.997")
    }
}

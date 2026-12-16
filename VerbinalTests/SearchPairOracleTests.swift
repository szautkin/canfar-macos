// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import OracleKit
import VerbinalKit
@testable import Verbinal

/// Plan 95 O5 C3: a position Verbinal writes for Search, read by Search.
final class SearchPairOracleTests: XCTestCase {

    static let c3 = OracleLaw(
        "O5 C3",
        "A position written for Search (Copy Details, the viewers' Search Here) is read back by Search as the same "
            + "position, to half a unit of the last digits, with Search's own radius.",
        authority: "Sexagesimal.searchPair: \"A position as the Search box, Simbad, NED and DS9 read it … Exactly two "
            + "tokens — a third would be read as a search radius\"")

    static let positions: Gen<(Double, Double)> = Gen<Double>.double(-360...720, specials: [359.999999, 0, -0.0000001]).flatMap { ra in
        Gen<Double>.double(-90...90, specials: [-0.5, -0.00001, 89.99999, -90]).map { (ra, $0) }
    }

    func testC3APositionWrittenForSearchIsReadBackTheSame() async {
        let cases = [OracleCase<(Double, Double)>("just below the equator, by 24h", (359.9999999, -0.00001))]
        await Oracle.run(Self.c3, in: self, histories: Self.positions, cases: cases, runs: 2000,
                         describe: { "ra \($0.0)°, dec \($0.1)°" }) { position, _ in
            let text = try XCTUnwrap(Sexagesimal.searchPair(ra: position.0, dec: position.1))
            try Self.compare(position, text: text, read: SpatialBuilder.parseCoordinatePair(text))
        }
    }

    static func compare(_ position: (Double, Double), text: String, read: (ra: Double, dec: Double, radius: Double)?) throws {
        guard let read else {
            throw OracleViolation(what: "A position Verbinal wrote that Search cannot read", expected: "a position", observed: text)
        }
        let wrapped = position.0.truncatingRemainder(dividingBy: 360)
        let apart = abs(read.ra - (wrapped < 0 ? wrapped + 360 : wrapped))
        try Oracle.require(min(apart, 360 - apart) <= 0.005 * 15 / 3600 + 1e-12, "The right ascension read back",
                           observed: "\(text) read as \(read.ra)° for \(position.0)°")
        try Oracle.require(abs(read.dec - position.1) <= 0.05 / 3600 + 1e-12, "The declination read back",
                           observed: "\(text) read as \(read.dec)° for \(position.1)°")
        try Oracle.check(read.radius, ADQL.defaultSearchRadius, "Search's own radius")
    }

    func testC3ChecksRejectWrongAnswers() {
        Oracle.calibrate("C3: unread") { try Self.compare((10, 20), text: "x", read: nil) }
        Oracle.calibrate("C3: an hour off") { try Self.compare((10, 20), text: "x", read: (25, 20, ADQL.defaultSearchRadius)) }
        Oracle.calibrate("C3: a third token taken as a radius") { try Self.compare((10, 20), text: "x", read: (10, 20, 0.1)) }
        XCTAssertNil(Oracle.rejection { try Self.compare((10, 20), text: "x", read: (10, 20, ADQL.defaultSearchRadius)) })
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// Sesame at the CfA mirror, as it answered on 2026-11-11 (plan 58 C).
final class SesameTests: XCTestCase {
    static let found = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Sesame xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
     xsi:noNamespaceSchemaLocation="https://vizier.cds.unistra.fr/xml/sesame_4x.xsd">
    <Target option="SNV">
      <name>HD160922</name>
      <!-- Q157110 #1 -->
      <Resolver name="Sc=Simbad (CDS, via client/server)"><!--delay: 145ms [2] -->
        <oid>327524</oid>
        <otype>SB*</otype>
        <jpos>17:36:57.09 +68:45:28.6</jpos>
        <jradeg>264.23789295</jradeg>
        <jdedeg>68.75796709</jdedeg>
        <refPos>2020yCat.1350....0G</refPos>
        <Vel><v>-13.98</v><e>0.02</e><q>A</q><r>2004A&amp;A...424..727P</r></Vel>
        <spType>F4V</spType>
        <oname>* ome Dra</oname>
      </Resolver>
    </Target>
    </Sesame>
    <!--- ====Done (2026-Nov-11,13:58:45z)==== -->
    """

    static let nothing = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Sesame xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
     xsi:noNamespaceSchemaLocation="https://vizier.cds.unistra.fr/xml/sesame_4x.xsd">
    <Target option="SNV">
      <name>NoSuchObjectAnywhere123</name>
      <!-- Q157111 #1 -->
      <INFO> *** NNNothing found *** </INFO>
    </Target>
    </Sesame>
    """

    func testAFoundNameIsPlaced() throws {
        let found = try XCTUnwrap(Sesame.parse(Self.found))
        XCTAssertEqual(found.raDeg, 264.23789295, accuracy: 1e-9)
        XCTAssertEqual(found.decDeg, 68.75796709, accuracy: 1e-9)
        XCTAssertEqual(found.objectType, "SB*")
        XCTAssertEqual(found.resolver, "Simbad")
    }

    func testNothingFoundIsNil() {
        XCTAssertNil(Sesame.parse(Self.nothing))
        XCTAssertNil(Sesame.parse("<html>Bad gateway</html>"))
    }

    func testTheRequestNamesTheTarget() {
        XCTAssertEqual(Sesame.url(base: "https://vizier.cfa.harvard.edu/viz-bin/nph-sesame", name: "HD 160922")?.absoluteString,
                       "https://vizier.cfa.harvard.edu/viz-bin/nph-sesame/-oxp/SNV?HD%20160922")
        XCTAssertEqual(Sesame.url(base: "https://x.org/nph-sesame/", name: "M31&x")?.absoluteString,
                       "https://x.org/nph-sesame/-oxp/SNV?M31%26x", "a name cannot add a parameter")
        XCTAssertNil(Sesame.url(base: "https://x.org/nph-sesame", name: "  "))
    }
}

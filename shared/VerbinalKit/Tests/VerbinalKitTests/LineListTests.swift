// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import VerbinalKit

/// The line lists (plan 55, D7): each vacuum wavelength agrees with the
/// air wavelength astronomers quote (NIST, IAU), through Morton's formula —
/// a typo in either list shows here.
final class LineListTests: XCTestCase {
    /// Air wavelengths (Å) as NIST and the standard tables give them.
    static let air: [String: [Double]] = [
        "[O II]": [3726.03, 3728.82], "[Ne III]": [3868.76], "Hδ": [4101.74], "Hγ": [4340.47],
        "[O III]": [4363.21, 4958.91, 5006.84], "He II": [4685.71], "Hβ": [4861.33], "He I": [5875.62, 10830.33],
        "[O I]": [6300.30, 6363.78], "[N II]": [6548.05, 6583.45], "Hα": [6562.80], "[S II]": [6716.44, 6730.82],
        "Ca II K": [3933.66], "Ca II H": [3968.47], "Mg b": [5167.32, 5172.68, 5183.60],
        "Na D2": [5889.95], "Na D1": [5895.92], "Ca II": [8498.02, 8542.09, 8662.14],
        "Paγ": [10938.09], "Paβ": [12818.08], "Paα": [18751.01], "Brγ": [21655.29],
    ]

    func testEachVacuumWavelengthIsTheQuotedAirOne() {
        var checked = 0
        for list in SpectralLineLists.all {
            for line in list.lines where line.vacuum >= AirVacuum.lowerLimit {
                guard let quoted = Self.air[line.name] else { continue }
                let air = AirVacuum.air(fromVacuum: line.vacuum) * 1e10
                let nearest = quoted.min { abs($0 - air) < abs($1 - air) }!
                XCTAssertEqual(air, nearest, accuracy: air > 10_000 ? 0.1 : 0.05, "\(list.id): \(line.name) \(line.vacuum * 1e10) Å")
                checked += 1
            }
        }
        XCTAssertGreaterThan(checked, 35, "the optical and infrared lines are all checked")
    }

    func testALineIsDrawnWhereARedshiftAndTheSpectrumsAirPutIt() throws {
        let alpha = try XCTUnwrap(SpectralLineLists.nebular.lines.first { $0.name == "Hα" })
        XCTAssertEqual(try XCTUnwrap(alpha.observed(redshift: 0, medium: .vacuum)) * 1e10, 6564.61, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(alpha.observed(redshift: 0, medium: .air)) * 1e10, 6562.80, accuracy: 0.02)
        XCTAssertEqual(try XCTUnwrap(alpha.observed(redshift: 0.1, medium: .unknown)) * 1e10, 6564.61 * 1.1, accuracy: 1e-6,
                       "not said: vacuum")
        XCTAssertNil(alpha.observed(redshift: -1, medium: .vacuum))
        XCTAssertEqual(Set(SpectralLineLists.all.map(\.id)).count, SpectralLineLists.all.count, "ids are their own")
        XCTAssertTrue(SpectralLineLists.all.allSatisfy { !$0.source.isEmpty }, "every list says where it comes from")
    }
}

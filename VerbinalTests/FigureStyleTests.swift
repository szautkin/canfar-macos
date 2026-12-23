// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import VerbinalKit
@testable import Verbinal

/// One figure style for every viewer (plan 56 part C), each viewer's
/// choices kept where they were, and labels kept on a figure.
@MainActor
final class FigureStyleTests: XCTestCase {
    func testEachViewerKeepsItsChoicesWhereTheyWere() throws {
        XCTAssertEqual(FigureStyle.Keys.fits.theme, "fitsExport.theme", "the person's FITS choices are still read")
        XCTAssertEqual(FigureStyle.Keys.cube.transparent, "cubeExport.transparent")
        XCTAssertEqual(FigureStyle.Keys.spec.textColor, "specExport.textColor")

        let defaults = try XCTUnwrap(UserDefaults(suiteName: "figure-style-\(UUID().uuidString)"))
        XCTAssertEqual(FigureStyle.stored(defaults, keys: .fits), FigureStyle(), "nothing chosen: the defaults")
        defaults.set("dark", forKey: "cubeExport.theme")
        defaults.set(true, forKey: "cubeExport.transparent")
        defaults.set("amber", forKey: "cubeExport.textColor")
        let cube = FigureStyle.stored(defaults, keys: .cube)
        XCTAssertEqual(cube.theme, .dark)
        XCTAssertTrue(cube.transparent)
        XCTAssertEqual(cube.textColor, .amber)
        XCTAssertEqual(FigureStyle.stored(defaults, keys: .spec), FigureStyle(), "a viewer's choices are its own")

        var spec = FigureStyle()
        spec.font = .serif
        spec.scale = 1.3
        spec.store(defaults, keys: .spec)
        XCTAssertEqual(FigureStyle.stored(defaults, keys: .spec), spec)
    }

    func testAKeptScaleIsHeldToTheSlidersRange() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "figure-scale-\(UUID().uuidString)"))
        for (kept, read) in [(40.0, 1.5), (0.0, 0.75), (.nan, 1.0), (1.2, 1.2)] {
            defaults.set(kept, forKey: FigureStyle.Keys.fits.scale)
            XCTAssertEqual(FigureStyle.stored(defaults, keys: .fits).scale, read, "\(kept)")
        }
    }

    func testAToolsWordsOverTheStoredChoices() {
        var style = FigureStyle()
        style.marks = false
        let asked = style.overridden(marks: true, annotate: false, dark: true)
        XCTAssertTrue(asked.marks)
        XCTAssertFalse(asked.annotate)
        XCTAssertEqual(asked.theme, .dark)
        XCTAssertEqual(style.overridden(), style, "nothing asked: the person's")
    }

    func testALabelIsKeptOnTheFigure() {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 100)
        let past = MarkGeometry.Label(leader: (CGPoint(x: 150, y: 50), CGPoint(x: 190, y: 50)), at: CGPoint(x: 194, y: 50),
                                      alignment: CGPoint(x: 0, y: 0.5), box: CGRect(x: 194, y: 40, width: 60, height: 20))
        let kept = MarkGeometry.kept(past, inside: bounds)
        XCTAssertEqual(kept.box.maxX, 200, "slid back to the right edge")
        XCTAssertEqual(kept.at.x, 140)
        XCTAssertEqual(kept.leader?.to.x, 136, "its leader follows")
        XCTAssertEqual(kept.leader?.from.x, 150, "from where it was, still")
        let left = MarkGeometry.Label(leader: nil, at: CGPoint(x: -30, y: -5), alignment: .zero,
                                      box: CGRect(x: -30, y: -5, width: 40, height: 10))
        XCTAssertEqual(MarkGeometry.kept(left, inside: bounds).box.origin, .zero)
        let inside = MarkGeometry.Label(leader: nil, at: CGPoint(x: 20, y: 20), alignment: .zero,
                                        box: CGRect(x: 20, y: 20, width: 40, height: 10))
        XCTAssertEqual(MarkGeometry.kept(inside, inside: bounds), inside, "one inside is left where it is")
        let wide = MarkGeometry.Label(leader: nil, at: CGPoint(x: 50, y: 20), alignment: .zero,
                                      box: CGRect(x: 50, y: 20, width: 300, height: 10))
        XCTAssertEqual(MarkGeometry.kept(wide, inside: bounds).box.minX, 0, "wider than the figure: from its left edge")
    }
}

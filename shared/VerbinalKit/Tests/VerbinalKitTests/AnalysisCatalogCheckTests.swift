// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

@testable import VerbinalKit
import XCTest

final class AnalysisCatalogCheckTests: XCTestCase {
    /// What the cautions read by name, and what a suggestion fills, is checked at launch.
    func testWhatADescriptorNamesIsThere() {
        let bad = AnalysisDescriptor(
            id: "spec_bad", version: "1.0.0", title: "Bad", summary: "Names what is not there.", method: "\n",
            area: .spectrum, engine: .canfar(needs: [], runs: .session, calls: "bad"),
            inputs: .init(.image, band: .none, correctsFrames: .init(parameter: "gone", corrects: "x"),
                          reach: .init(rest: 0...1, leastZ: -2, zmax: "flag"), errorsParameter: "gone"),
            parameters: [
                .init("flag", "Flag", .flag(default: false), help: " ", suggested: .bandMarks),
                .init("centres", "Centres", .numbers(unit: .spectral, max: 2), help: "C.", suggested: .bandPeaks(countFrom: "flag")),
            ],
            outputs: [.init("n", " ", .value(.none))], usualSeconds: 1...2, cautions: [.noErrorColumn])
        let problems = AnalysisCatalog.problems(in: [bad])
        for expected in [
            "spec_bad: it has no method",
            "spec_bad: it takes errors from gone, which is not one of its numbers",
            "spec_bad: it reaches up to flag, which is not one of its numbers",
            "spec_bad: its reach is not of real wavelengths",
            "spec_bad: parameter flag has no title or help",
            "spec_bad: parameter flag is of a kind its suggestion cannot fill",
            "spec_bad: parameter centres's suggestion counts by flag, which is not one of its whole numbers",
            "spec_bad: output n has no title",
            "spec_bad: caution noErrorColumn is of spectra: it takes \(SourceKind.image.said.several)",
            "spec_bad: it corrects frames by gone x, which is not one of its choices",
        ] {
            XCTAssertTrue(problems.contains(expected), "missing: \(expected) in \(problems)")
        }
        let perComponent = AnalysisDescriptor(
            id: "spec_wants", version: "1.0.0", title: "Wants", summary: "Takes a value.", method: "none", area: .spectrum,
            engine: .canfar(needs: [], runs: .session, calls: "wants"), inputs: .init(.spectrum, band: .optional),
            parameters: [.init("width", "Width", .number(unit: .none, range: nil, default: nil), help: "A width.",
                               suggested: .fromRun(analysis: "spec_fit_line_profile", value: "fwhm", rule: .onItsProduct), optional: true)],
            outputs: [.init("n", "N", .value(.none))], usualSeconds: 1...2, cautions: [.bandLeftSelected])
        XCTAssertEqual(AnalysisCatalog.problems(in: [SpectrumAnalyses.fitLineProfile, perComponent]), [
            "spec_wants: caution bandLeftSelected is checked of every optional band: do not list it",
            "spec_wants: width is suggested from spec_fit_line_profile's fwhm, which it does not give",
        ])
    }
}

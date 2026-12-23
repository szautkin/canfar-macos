// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
@testable import Verbinal

/// Small spectra, as files and on screen, shared by the Spec Viewer tests.
@MainActor
enum SpecFixtures {
    /// Three points around Hα, σ not said.
    static let threePoints = "wavelength [Angstrom],flux\n6500,1\n6600,2\n6700,1\n"

    /// `threePoints` written as `name` in `folder`.
    static func writeThreePoints(_ name: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(threePoints.utf8).write(to: url)
        return url
    }

    /// 5000–6000 Å in Jy, σ 0.05, a spike of 50 at 5500; elsewhere 1 + 0.001 (i mod 7).
    static func writeSpike(_ name: String, in folder: URL) throws -> URL {
        var text = "wavelength [Angstrom],flux (Jy),err\n"
        for i in 0...1000 { text += "\(5000 + i),\(i == 500 ? 50.0 : 1.0 + 0.001 * Double(i % 7)),0.05\n" }
        let url = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }
}

extension SpecViewerModel {
    /// Waits for the plot, which is prepared off the main actor; fails the test when it never comes.
    func waitForPlot(file: StaticString = #filePath, line: UInt = #line) async throws {
        try await eventually("the plot is prepared", file: file, line: line) { plot != nil }
    }
}

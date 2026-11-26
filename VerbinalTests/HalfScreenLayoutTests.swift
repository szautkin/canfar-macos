// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import SwiftUI
import VerbinalKit
@testable import Verbinal

/// The main window narrows to half a laptop's screen, on every screen (the
/// person, QA 83; plan 85 D5): 720 points, half a 13-inch MacBook Air's 1470
/// less the tiling gaps. Home went to 460 and every other screen stopped at
/// 900. Each screen is laid out at 720, with what a person has open.
@MainActor
final class HalfScreenLayoutTests: XCTestCase {
    private let half = CGSize(width: MainWindowSize.minWidth, height: MainWindowSize.minHeight)

    func testOneLeastWidthForEveryScreenHalfALaptop() {
        XCTAssertEqual(MainWindowSize.minWidth, 720)
        for mode in AppMode.allCases {
            XCTAssertEqual(MainWindowSize.minWidth(mode), 720, "\(mode)")
        }
        XCTAssertLessThanOrEqual(2 * MainWindowSize.minWidth, 1470, "two side by side on a 13-inch MacBook Air")
        XCTAssertEqual(LandingView.columnCount(MainWindowSize.minWidth), 3, "Home: three tiles a line at the least")
    }

    /// Every screen, with a cube, a FITS file and a spectrum open, signed in:
    /// it takes no more than 720 points, its panes fit their room, and no
    /// control reaches past its pane or the window.
    func testEveryScreenFitsHalfALaptop() async throws {
        let state = try await Self.stateWithEverythingOpen()
        for mode in AppMode.allCases {
            state.currentMode = mode
            let taken = NSHostingController(rootView: TermsForTests.agreed(removedAfter: self).environment(state))
                .sizeThatFits(in: half)
            XCTAssertLessThanOrEqual(taken.width, half.width + 0.5, "\(mode): wider than \(Int(half.width)) points")
            LaidOut.window(TermsForTests.agreed(removedAfter: self).environment(state), half, settle: 1.2) { host in
                XCTAssertEqual(LaidOut.splitsWiderThanTheirRoom(host), [], "\(mode)")
                XCTAssertEqual(LaidOut.controlsOutsideTheirPanes(host), [], "\(mode)")
                XCTAssertEqual(LaidOut.controlsOutside(host), [], "\(mode): past the window's edges")
            }
        }
    }

    /// Spec Viewer and Remote Analysis with their three panes: the list, the
    /// plot and the inspector, an analysis chosen.
    func testTheThreePaneScreensFitHalfALaptop() async throws {
        let state = try await Self.stateWithEverythingOpen()
        state.remoteAnalysis.detailPane = .analyses
        state.specViewer.display.band = 640...660
        state.analyses.inspector.chosen = SpectrumAnalyses.fitLineProfile.id
        for mode in [AppMode.specViewer, .remoteAnalysis] {
            state.currentMode = mode
            LaidOut.window(TermsForTests.agreed(removedAfter: self).environment(state), half, settle: 1.2) { host in
                XCTAssertFalse(LaidOut.splitViews(in: host).isEmpty, "\(mode): its panes are there")
                XCTAssertEqual(LaidOut.splitsWiderThanTheirRoom(host), [], "\(mode)")
                XCTAssertEqual(LaidOut.controlsOutsideTheirPanes(host), [], "\(mode)")
            }
        }
    }

    /// Signed in, a cube with a mark, a FITS tab with an image, a spectrum.
    static func stateWithEverythingOpen() async throws -> AppState {
        let state = AppState()
        state.auth.apply(username: "qa-person", userInfo: nil)
        state.storageSync.signedOut()
        await state.cubeViewer.open(url: try FITSTestFixtures.writeCube())
        let target = try XCTUnwrap(state.cubeViewer.markTarget)
        try state.marks.add(Mark(id: "m1", kind: .circle, anchor: .init(space: .data, x: 1, y: 0.5, z: 2),
                                 extent: .square(1), author: .user, createdAt: Date()), to: target)
        let tab = state.fitsTabHost.addTab()
        FITSTestFixtures.loadRamp(into: tab, path: "/tmp/half-screen.fits")
        tab.renderedImage = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)?.makeImage()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("half-\(UUID().uuidString).csv")
        var text = "wavelength [nm],flux (Jy),err\n"
        for i in 0..<2000 { text += "\(600 + Double(i) * 0.05),\(1 + sin(Double(i) / 30)),0.05\n" }
        try Data(text.utf8).write(to: url)
        for viewer in [state.specViewer, state.remoteAnalysis.workspace] {
            await viewer.open(url)
            for _ in 0..<200 where viewer.plot == nil { try await Task.sleep(for: .milliseconds(10)) }
        }
        try? FileManager.default.removeItem(at: url)
        return state
    }
}

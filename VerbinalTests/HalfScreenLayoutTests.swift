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
        expectOlderMacOSControls("controls' frames over one another, a pop-up and Research's scroll view past their room")
        let state = try await stateWithEverythingOpen()
        for mode in AppMode.allCases {
            state.currentMode = mode
            let taken = NSHostingController(rootView: TermsForTests.agreed(removedAfter: self).environment(state))
                .sizeThatFits(in: half)
            XCTAssertLessThanOrEqual(taken.width, half.width + 0.5, "\(mode): wider than \(Int(half.width)) points")
            LaidOut.window(TermsForTests.agreed(removedAfter: self).environment(state), half, settle: 1.2) { host in
                XCTAssertEqual(LaidOut.splitsWiderThanTheirRoom(host), [], "\(mode)")
                XCTAssertEqual(LaidOut.controlsOutsideTheirPanes(host), [], "\(mode)")
                XCTAssertEqual(LaidOut.controlsOutside(host), [], "\(mode): past the window's edges")
                XCTAssertEqual(LaidOut.controlsSqueezed(host), [], "\(mode): narrower than they ask")
                XCTAssertEqual(LaidOut.controlsOverlapping(host), [], "\(mode): over one another")
            }
        }
    }

    /// Research's actions keep their words at 720: they wrap, as Search's
    /// do, and each is as wide as when there is room (the person: "never
    /// squeeze"). On macOS 27.2 all nine were cut to their icons, the
    /// narrowest 27 points, and the row reached 2.5 points past the window.
    /// The same buttons are compared at two widths, so a button that is an
    /// icon by design passes and one cut to its icon does not.
    func testResearchActionsAreAsWideAsWithRoom() async throws {
        let state = try await stateWithEverythingOpen()
        state.currentMode = .research
        let actions: Set = ["research/button/Open in FITS Viewer", "research.openIn", "research/button/Reveal in Finder",
                            "research/button/View on CADC", "research/button/Cut Out…", "research/button/Copy Details",
                            "research.moveTo", "research/button/Remove File…", "research/button/Delete"]
        func widths(_ size: CGSize) async throws -> [String: CGFloat] {
            let shown = try await HostedContentView.elements(state, size: size, settle: .seconds(1.2),
                                                             until: { !$0.isEmpty }, in: self)
            return Dictionary(shown.filter { actions.contains($0.id) }.map { ($0.id, $0.frame.width) },
                              uniquingKeysWith: { first, _ in first })
        }
        let roomy = try await widths(CGSize(width: 1600, height: 900))
        let atHalf = try await widths(half)
        XCTAssertEqual(Set(roomy.keys), actions, "every action is there with room")
        XCTAssertEqual(Set(atHalf.keys), actions, "every action is there at 720")
        let squeezed = atHalf.compactMap { id, width in
            roomy[id].flatMap { width < $0 - 0.5 ? "\(id): \(width) of \($0)" : nil }
        }
        XCTAssertEqual(squeezed.sorted(), [], "narrower at 720 than with room")
    }

    /// Every screen at 720, as an assistant's `list_ui_targets` reads it and
    /// the person sees it (QA 84): no control over another, no word in less
    /// room than it takes. SwiftUI draws its pop-ups, checkboxes and words
    /// itself, where the window's views do not show them.
    func testEveryScreenAsListedFitsHalfALaptop() async throws {
        expectOlderMacOSControls("icon-only menus read as cut words, a filter's name cut")
        let state = try await stateWithEverythingOpen()
        state.specViewer.display.band = 640...660
        for mode in AppMode.allCases {
            state.currentMode = mode
            let shown = try await HostedContentView.elements(state, size: half, settle: .seconds(1.2),
                                                             until: { !$0.isEmpty }, in: self)
            XCTAssertFalse(shown.isEmpty, "\(mode): listed")
            XCTAssertEqual(LaidOut.overlapping(shown), [], "\(mode): over one another")
            XCTAssertEqual(LaidOut.wordsCut(shown), [], "\(mode): words cut")
            if mode == .search {
                // Two a line at 720, each whole; the two below are scrolled to.
                let ids: Set = ["search.observation", "search.spatial", "search.temporal", "search.spectral"]
                let columns = shown.filter { $0.kind == .area && ids.contains($0.id) }
                let first = try XCTUnwrap(columns.first { $0.id == "search.observation" }, "Observation in sight")
                let second = try XCTUnwrap(columns.first { $0.id == "search.spatial" }, "Spatial in sight")
                XCTAssertEqual(first.frame.minY, second.frame.minY, accuracy: 0.5, "on one line")
                for column in columns {
                    XCTAssertGreaterThanOrEqual(column.frame.width, SearchFormView.columnMin - 0.5, "\(column.id): whole")
                }
            }
        }
    }

    /// Research's list of downloads keeps room for a record's name beside its
    /// size and places (QA 84, 84-H-2): at a quarter of 720 it was 180, and a
    /// name with an assistant's badge was cut to nothing.
    func testResearchsListKeepsRoomForANameAtHalfALaptop() async throws {
        let state = try await stateWithEverythingOpen()
        state.currentMode = .research
        try LaidOut.window(TermsForTests.agreed(removedAfter: self).environment(state), half, settle: 1.2) { host in
            let lists = Self.views(NSOutlineView.self, in: host) + Self.views(NSTableView.self, in: host)
            let list = try XCTUnwrap(lists.first, "the downloads are listed")
            let width = list.enclosingScrollView?.frame.width ?? list.frame.width
            XCTAssertGreaterThanOrEqual(width, ResearchPanes.listMin - 1, "the list at 720")
            XCTAssertEqual(ResearchPanes.listWidth(MainWindowSize.minWidth), ResearchPanes.listMin)
            XCTAssertEqual(ResearchPanes.listWidth(1600), 400, "a quarter, where a quarter is more")
        }
    }

    private static func views<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    /// Spec Viewer and Remote Analysis with their three panes: the list, the
    /// plot and the inspector, an analysis chosen.
    func testTheThreePaneScreensFitHalfALaptop() async throws {
        expectOlderMacOSControls("the plot bar's buttons' frames over one another")
        let state = try await stateWithEverythingOpen()
        state.remoteAnalysis.detailPane = .analyses
        state.specViewer.display.band = 640...660
        state.analyses.inspector.chosen = SpectrumAnalyses.fitLineProfile.id
        for mode in [AppMode.specViewer, .remoteAnalysis] {
            state.currentMode = mode
            LaidOut.window(TermsForTests.agreed(removedAfter: self).environment(state), half, settle: 1.2) { host in
                XCTAssertFalse(LaidOut.splitViews(in: host).isEmpty, "\(mode): its panes are there")
                XCTAssertEqual(LaidOut.splitsWiderThanTheirRoom(host), [], "\(mode)")
                XCTAssertEqual(LaidOut.controlsOutsideTheirPanes(host), [], "\(mode)")
                XCTAssertEqual(LaidOut.controlsSqueezed(host), [], "\(mode): narrower than they ask")
                XCTAssertEqual(LaidOut.controlsOverlapping(host), [], "\(mode): over one another")
            }
        }
    }

    /// Signed in, a cube with a mark, a FITS tab with an image, a spectrum,
    /// and downloads in Research: one an assistant kept, with its files'
    /// sizes, chosen.
    func stateWithEverythingOpen() async throws -> AppState {
        let state = AppState()
        state.auth.apply(username: "qa-person", userInfo: nil)
        state.storageSync.signedOut()
        let store = state.researchModel.observationStore
        for (index, target) in ["M5", "NGC 6543 with a longer name", "Betelgeuse"].enumerated() {
            var record = DownloadedObservation(
                publisherID: "ivo://cadc.nrc.ca/HST?half-\(index)-\(UUID().uuidString.prefix(6))", collection: "HST",
                observationID: "half-\(index)", targetName: target, instrument: "WFC3", filter: "F814W",
                ra: "", dec: "", startDate: "", calLevel: "2", localPath: "")
            record.files = (0...index).map {
                KeptFile(name: "half-\(index)-\($0).fits", localPath: "/tmp/half-\(index)-\($0).fits", bookmarkData: nil,
                         size: 1_234_567_890, downloadedAt: Date())
            }
            if index == 0 {
                record.agentAttribution = AgentAttribution(proposalID: UUID(), originFingerprint: "abc123", originLabel: "qa/1",
                                                           appliedAt: Date(), summary: "kept for QA")
            }
            let kept = store.save(record)
            addTeardownBlock { @MainActor in store.remove(kept) }
            if index == 0 { state.researchModel.selectedObservation = kept }
        }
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

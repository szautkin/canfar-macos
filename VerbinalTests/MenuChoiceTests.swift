// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
import VerbinalKit
@testable import Verbinal

/// A menu's choice is ticked as the system ticks one. A checkmark drawn as
/// the item's image is not shown in a Mac menu: Spec Viewer's unit, Smooth
/// and Lines menus ticked nothing (seen 2026-11-14, macOS 27), while the
/// Wavelengths picker in the same menu showed its ✓. Read as an assistant
/// reads an open menu.
@MainActor
final class MenuChoiceTests: XCTestCase {
    func testSpecViewersMenusTickWhatIsChosen() async throws {
        try await AXReadable.require()
        let x = Array(stride(from: 219.45, through: 219.68, by: 0.001))
        let segment = try XCTUnwrap(Spectrum1D.Segment.make(spectral: x, flux: x.map { _ in 1 }))
        let spectrum = try XCTUnwrap(Spectrum1D(spectralUnit: .gigahertz, fluxUnit: .jansky, segments: [segment],
                                                provenance: .init(reader: "test", hdu: nil, detail: "")))
        let model = SpecViewerModel(identity: { $0.path })
        model.add(spectrum, id: "s", name: "s", from: URL(fileURLWithPath: "/tmp/menus.fits"))
        model.setSmoothing(.hanning)

        // High on the screen, so each menu drops down whole: an item out of sight is not read.
        let top = (NSScreen.main?.visibleFrame.maxY ?? 900) - 200
        let window = NSWindow(contentRect: NSRect(x: 120, y: top, width: 900, height: 160), styleMask: [.titled, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // Spec Viewer's ids, as its screen sets them (plan 69: the chart says its screen's).
        let host = NSHostingView(rootView: SpecPlotToolbar(model: model).frame(width: 900, height: 160)
            .environment(\.controlIDPrefix, "spec").uiWindowPlace(.main))
        host.sizingOptions = [.minSize]
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { ShownWindow.close(window) }
        let source = AXElementSource(screenName: { _, _, _ in "specViewer" })
        await source.ready()
        _ = try await ShownWindow.settled(window, by: source, "the two menus") { all in
            ["spec.smooth", "spec.spectralUnit"].allSatisfy { id in all.contains { $0.id == id } }
        }

        let smooth = try await items(of: "spec.smooth", source)
        XCTAssertEqual(smooth.filter { $0.checked == true }.map(\.name), ["Hanning, ¼ ½ ¼"], "\(smooth.map(\.name)) \(lastRead ?? "")")
        let units = try await items(of: "spec.spectralUnit", source)
        XCTAssertEqual(units.filter { $0.checked == true }.map(\.name), ["GHz — as the file"], "\(units.map(\.name)) \(lastRead ?? "")")
    }

    /// The last menu read's note when it was slow: why items may be missing.
    private var lastRead: String?

    /// The items of a menu opened as `open_ui` opens it, then closed again.
    private func items(of id: String, _ source: AXElementSource) async throws -> [UIElement] {
        let menu = try XCTUnwrap(source.snapshot().elements.first { $0.id == id }, id)
        let opened = await source.open(menu)
        XCTAssertTrue(opened, id)
        var items: [UIElement] = []
        var failure: Error?
        do {
            var last: [String] = []
            try await eventually("\(id)'s items, read the same twice") {
                let snapshot = source.snapshot()
                items = snapshot.elements.filter { $0.kind == .menuItem }
                lastRead = snapshot.slowRead
                let now = items.map { "\($0.name ?? "") \($0.checked == true)" }
                defer { last = now }
                return !now.isEmpty && now == last
            }
        } catch {
            failure = error
        }
        // Closed whatever happened: an open menu would hold up what follows.
        if let open = source.snapshot().elements.first(where: { $0.id == id }) { _ = await source.close(open) }
        if let failure { throw failure }
        try await eventually("\(id) to close") { !source.snapshot().elements.contains { $0.kind == .menuItem } }
        return items
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// The banner an assistant's calls raise, as `list_ui_targets` reads it: what
/// it says is a text, its button dismisses it. It was one button named "AI
/// agent used get_saved_query" (plan 74 track A), then a group no listing
/// showed (handout 75, 75-FIX-3).
@MainActor
final class AgentBannerOnScreenTests: XCTestCase {
    func testTheBannerIsReadAsATextAndADismissButton() async throws {
        try await AXReadable.require()
        let live = AgentLiveActivity(enabledOverride: true)
        live.record(originLabel: "t", toolName: "get_saved_query")
        XCTAssertNotNil(live.banner)

        let window = NSWindow(contentRect: NSRect(x: 140, y: 220, width: 700, height: 300), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: AgentActivitySnackbar(live: live)
            .frame(width: 700, height: 300).uiWindowPlace(.main))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        let source = AXElementSource(screenName: { _, _, _ in "landing" })
        await source.ready()
        try await Task.sleep(for: .milliseconds(500))

        let snapshot = source.snapshot()
        let ref = try XCTUnwrap(snapshot.windows.first { $0.number == window.windowNumber }, "the window is listed")
        let elements = snapshot.elements(in: ref.index)
        let said = elements.map { "\($0.kind) \($0.name ?? "—")" }
        XCTAssertTrue(elements.contains { $0.kind == .text && $0.name == "AI agent used get_saved_query" }, "\(said)")
        XCTAssertTrue(elements.contains { $0.kind == .button && $0.name == "Dismiss agent activity" }, "\(said)")
        XCTAssertFalse(elements.contains { $0.kind == .button && ($0.name ?? "").hasPrefix("AI agent used") }, "\(said)")
    }
}

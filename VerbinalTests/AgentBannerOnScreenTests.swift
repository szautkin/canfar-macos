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
        // Longer than any read takes: it must not leave while it is looked for.
        let live = AgentLiveActivity(enabledOverride: true, lingerSeconds: 600)
        defer { live.dismiss() }
        live.record(originLabel: "t", toolName: "get_saved_query")
        XCTAssertNotNil(live.banner)

        let window = ShownWindow.open(AgentActivitySnackbar(live: live).frame(width: 700, height: 300).uiWindowPlace(.main),
                                      size: CGSize(width: 700, height: 300))
        defer { ShownWindow.close(window) }
        let source = AXElementSource(screenName: { _, _, _ in "landing" })
        await source.ready()
        var elements: [UIElement] = []
        var said: [String] { elements.map { "\($0.kind) \($0.name ?? "—")" } }
        try await eventually("the banner's words and its button: \(said)") {
            let snapshot = source.snapshot()
            guard let ref = snapshot.windows.first(where: { $0.number == window.windowNumber }) else { return false }
            elements = snapshot.elements(in: ref.index)
            return elements.contains { $0.kind == .text && $0.name == "AI agent used get_saved_query" }
                && elements.contains { $0.kind == .button && $0.name == "Dismiss agent activity" }
        }
        XCTAssertFalse(elements.contains { $0.kind == .button && ($0.name ?? "").hasPrefix("AI agent used") }, "\(said)")
    }
}

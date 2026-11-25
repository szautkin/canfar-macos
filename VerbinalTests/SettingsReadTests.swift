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

/// Settings read as list_ui_targets reads it, right after open_settings
/// changed its section. Live, 2026-11-21: open_settings mcpClients, then
/// list_ui_targets 34 ms later, and the app died of a stack overflow inside
/// AXUIElementCopyMultipleAttributeValues — SwiftUI's AccessibilityNode
/// asking its platform element for a label whose override asks the node
/// again. This test crashed its host the same way (74-A-3 was the same screen).
@MainActor
final class SettingsReadTests: XCTestCase {

    private func shown<V: View>(_ view: V, width: CGFloat = 720, height: CGFloat = 620) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 160, y: 160, width: width, height: height),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)
        return window
    }

    func testEverySectionReadsRightAfterItIsChosen() async throws {
        try await AXReadable.require()
        let state = AppState()
        state.settingsSection = .general
        let window = shown(SettingsView().environment(state).uiWindowPlace(.settings))
        defer { window.close() }
        let source = AXElementSource(screenName: { _, _, _ in "settings" })
        await source.ready()
        for round in 0..<3 {
            for section in SettingsSection.allCases {
                state.settingsSection = section
                // As open_settings answers and list_ui_targets follows: no turn of the run loop between.
                let at = source.snapshot()
                XCTAssertFalse(at.windows.isEmpty, "round \(round), \(section): no window read")
                try await Task.sleep(for: .milliseconds(30))
                let after = source.snapshot()
                XCTAssertFalse(after.elements.isEmpty, "round \(round), \(section): nothing read")
            }
        }
    }

    /// The other places a selectable text sits beside something labelled:
    /// the registry check's results (a Label), Remote Compute's banner.
    func testASelectableTextBesideALabelledIconReads() async throws {
        try await AXReadable.require()
        let window = shown(Form {
            Label {
                Text("Couldn't reach the registry: offline").textSelection(.enabled)
            } icon: {
                Image(systemName: "wifi.exclamationmark").accessibilityLabel("Network error")
            }
            HStack {
                Text("The session failed").textSelection(.enabled)
                Button {} label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Dismiss"))
            }
        }.formStyle(.grouped).uiWindowPlace(.settings))
        defer { window.close() }
        let source = AXElementSource(screenName: { _, _, _ in "settings" })
        await source.ready()
        let names = source.snapshot().elements.compactMap(\.name)
        XCTAssertTrue(names.contains { $0.contains("Couldn't reach the registry") }, "\(names)")
        XCTAssertTrue(names.contains { $0.contains("The session failed") }, "\(names)")
    }

    /// Diagnostics said "3 active" beside the bar's "2 assistants" (QA 82):
    /// each count now says what it counts.
    func testDiagnosticsSaysWhatEachCountIs() {
        XCTAssertEqual(SettingsDiagnostics.connected(bridges: 3, assistants: 2), "Bridges connected: 3, assistants: 2")
        XCTAssertEqual(SettingsDiagnostics.tools(284), "Tools registered: 284")
        XCTAssertTrue(SettingsDiagnostics.connectedHelp.contains("Connected Assistants"))
    }

    /// The prompt and recipes on MCP Clients: selectable, and read whole by
    /// an assistant (plan 52 D4).
    func testTheAssistantPromptIsReadWhole() async throws {
        try await AXReadable.require()
        let window = shown(Form { AssistantPromptView(executable: "/Applications/Verbinal.app/Contents/MacOS/Verbinal") }
            .formStyle(.grouped).uiWindowPlace(.settings))
        defer { window.close() }
        let source = AXElementSource(screenName: { _, _, _ in "settings" })
        await source.ready()
        let snapshot = source.snapshot()
        let prompt = AssistantRecipes.prompt(executable: "/Applications/Verbinal.app/Contents/MacOS/Verbinal")
        XCTAssertTrue(snapshot.elements.contains { ($0.name ?? "").contains(String(prompt.prefix(40))) },
                      "the prompt is read")
    }
}

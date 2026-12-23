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

    private static let size = CGSize(width: 720, height: 620)

    func testEverySectionReadsRightAfterItIsChosen() async throws {
        try await AXReadable.require()
        let state = AppState()
        state.settingsSection = .general
        let window = ShownWindow.open(SettingsView().environment(state).uiWindowPlace(.settings), size: Self.size)
        defer { ShownWindow.close(window) }
        let source = AXElementSource(screenName: { _, _, _ in "settings" })
        await source.ready()
        var shown: [SettingsSection: Set<String>] = [:]
        for round in 0..<3 {
            for section in SettingsSection.allCases {
                state.settingsSection = section
                // As open_settings answers and list_ui_targets follows: no turn of the run loop between.
                let at = source.snapshot()
                XCTAssertFalse(at.windows.isEmpty, "round \(round), \(section): no window read")
                // The section is up once what is read is its own: the same in
                // every round, and not what another section showed.
                var read: Set<String> = []
                try await eventually("round \(round), \(section): its own content") {
                    let now = Set(source.snapshot().elements.filter(\.stable).map(\.id))
                    let settled = !now.isEmpty && now == read
                    read = now
                    return settled && (shown[section].map { $0 == now } ?? !shown.values.contains(now))
                }
                shown[section] = read
            }
        }
    }

    /// The other places a selectable text sits beside something labelled:
    /// the registry check's results (a Label), Remote Compute's banner.
    func testASelectableTextBesideALabelledIconReads() async throws {
        try await AXReadable.require()
        let window = ShownWindow.open(Form {
            Label {
                Text("Couldn't reach the registry: offline").textSelection(.enabled)
            } icon: {
                Image(systemName: "wifi.exclamationmark").accessibilityLabel("Network error")
            }
            HStack {
                Text("The session failed").textSelection(.enabled)
                Button {} label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Dismiss"))
            }
        }.formStyle(.grouped).uiWindowPlace(.settings), size: Self.size)
        defer { ShownWindow.close(window) }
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
        let window = ShownWindow.open(Form { AssistantPromptView(executable: "/Applications/Verbinal.app/Contents/MacOS/Verbinal") }
            .formStyle(.grouped).uiWindowPlace(.settings), size: Self.size)
        defer { ShownWindow.close(window) }
        let source = AXElementSource(screenName: { _, _, _ in "settings" })
        await source.ready()
        let snapshot = source.snapshot()
        let prompt = AssistantRecipes.prompt(executable: "/Applications/Verbinal.app/Contents/MacOS/Verbinal")
        // A target's name is cut at its limit; the text it is on is whole.
        let shown = try XCTUnwrap(snapshot.elements.first { $0.name == UIElementRules.clean(prompt) },
                                  "\(snapshot.elements.compactMap(\.name))")
        let text = try XCTUnwrap(source.element(shown.handle))
        XCTAssertEqual(AXElementSource.value(text, kAXValueAttribute) as? String, prompt)
    }
}

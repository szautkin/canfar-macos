// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// On screen (plan 40 step 2): the activity list shows how far a task has
/// got, and Pause or Resume on one that can wait.
@MainActor
final class ActivityOnScreenTests: XCTestCase {
    func testTheListShowsTheCountAndPauseThenResume() async throws {
        try await AXReadable.require()
        let registry = TaskRegistry()
        let sync = registry.begin(.storage, "Syncing with your storage", by: .app,
                                  pausing: .init(pause: { _ in }, resume: { _ in }))
        defer { sync.succeed() }
        sync.stage("Image package lists")
        sync.count(120, of: 288)

        let window = ShownWindow.open(ActivityList(registry: registry).uiWindowPlace(.main),
                                      size: CGSize(width: 460, height: 300))
        defer { ShownWindow.close(window) }
        let source = AXElementSource(screenName: { _, _, _ in "activity" })
        await source.ready()

        /// Waits for the list to say all of `words`: it redraws each second.
        func waitForList(_ button: String, _ words: String) async throws {
            var shown: [String] = []
            try await eventually("\(button) and \"\(words)\": \(shown)") {
                shown = ShownWindow.names(in: window, by: source) ?? []
                return shown.contains(button) && shown.contains { $0.contains(words) }
            }
        }
        try await waitForList("Pause", "Image package lists, 120 of 288")

        XCTAssertNil(registry.pause(sync.id, by: .person))
        try await waitForList("Resume", "Paused by you")
    }
}

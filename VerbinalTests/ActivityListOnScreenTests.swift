// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// Plan 44, live (the person: "we need connect mcp tools to show this items
/// and read them"): the Activity list, opened from the bar, is read like any
/// other presentation — each task and its Retry — so an assistant reads it
/// and points at it.
@MainActor
final class ActivityListOnScreenTests: XCTestCase {
    /// The person, 2026-11-28: the list's popover cut its one row off at the
    /// bottom: a scroll view has no height of its own, and the popover took
    /// the list's. The list is as tall as its rows, up to `rowsMax`, then scrolls.
    func testTheListIsAsTallAsItsRowsUpToItsMost() async throws {
        func height(tasks count: Int) async throws -> CGFloat {
            let registry = TaskRegistry()
            // Held, so each stays running with its Pause.
            let running = (0..<count).map { index in
                let task = registry.begin(.storage, "Syncing with your storage \(index)", by: .app,
                                          pausing: .init(pause: { _ in }, resume: { _ in }))
                task.stage("Image package lists, 120 of 288")
                return task
            }
            defer { running.forEach { $0.succeed() } }
            let host = NSHostingView(rootView: ActivityList(registry: registry))
            let window = NSWindow(contentRect: NSRect(x: 120, y: 200, width: 420, height: 600), styleMask: [.titled],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.makeKeyAndOrderFront(nil)
            defer { ShownWindow.close(window) }
            // The height once it has stayed the same for a few looks.
            var height: CGFloat = 0, same = 0
            try await eventually("the list's height to settle: \(height)") {
                host.layoutSubtreeIfNeeded()
                let now = host.fittingSize.height
                same = now == height && now > 0 ? same + 1 : 0
                height = now
                return same >= 4
            }
            return height
        }
        let one = try await height(tasks: 1)
        let three = try await height(tasks: 3)
        let many = try await height(tasks: 40)
        XCTAssertGreaterThan(three, one + 40, "each row adds its height: one \(one), three \(three)")
        XCTAssertGreaterThan(many, three)
        XCTAssertLessThanOrEqual(many, ActivityList.rowsMax + 80, "then it scrolls: \(many)")
    }

    func testTheActivityListAndItsRetryAreRead() async throws {
        try await AXReadable.require()
        let registry = TaskRegistry()
        let failed = registry.begin(.storage, "Syncing with your storage", by: .app)
        failed.offerRetry(byAssistant: true) { _ in }
        failed.fail("Could not connect to the server. Verbinal tries again in 2 min.")

        let window = ShownWindow.open(VStack { Spacer(); ActivityBar(registry: registry) }
            .frame(width: 700, height: 500).uiWindowPlace(.main), size: CGSize(width: 700, height: 500))
        defer { ShownWindow.close(window) }
        let source = AXElementSource(screenName: { _, _, _ in "landing" })
        await source.ready()
        var found: UIElement?
        try await eventually("the bar to be read") {
            found = source.snapshot().elements.first { $0.id == "activity.bar" }
            return found != nil
        }
        let bar = try XCTUnwrap(found, "the bar")
        let opened = await source.open(bar)
        XCTAssertTrue(opened, "the list opens from the bar")

        var names: [String] = []
        try await eventually("its Retry, and why it failed: \(names)") {
            names = source.snapshot().elements.compactMap(\.name)
            return names.contains("Retry") && names.contains { $0.contains("tries again in 2 min") }
        }
    }
}

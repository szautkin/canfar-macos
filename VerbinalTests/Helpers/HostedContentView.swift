// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// The app's window content, shown for real, to see what it offers.
@MainActor
enum HostedContentView {
    /// The hand-tagged ids `ContentView` shows for `state`, read as an
    /// assistant reads them — once `id` is among them, or after five seconds
    /// without it. The Terms stand accepted, for `test`.
    static func pointTargets(_ state: AppState, waitingFor id: String, in test: XCTestCase) async throws -> Set<String> {
        let shown = try await elements(state, until: { $0.contains { $0.stable && $0.id == id } }, in: test)
        return Set(shown.filter(\.stable).map(\.id))
    }

    /// Everything `ContentView` shows for `state`, as `list_ui_targets` reads
    /// it — once `enough` says so, or after five seconds.
    /// `size` is the window's; `settle` waits out a screen's transition before the first read;
    /// `includeScrolled` adds what is scrolled out of sight, as the tool's own flag does;
    /// `locale`, the language the views write in (plan 95 U1).
    static func elements(_ state: AppState, size: CGSize = CGSize(width: 1200, height: 800), settle: Duration = .zero,
                         includeScrolled: Bool = false, locale: Locale? = nil,
                         until enough: ([UIElement]) -> Bool, in test: XCTestCase) async throws -> [UIElement] {
        try await AXReadable.require()
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = TermsForTests.agreed(removedAfter: test).uiWindowPlace(.main).environment(state)
        if let locale {
            window.contentView = NSHostingView(rootView: root.environment(\.locale, locale))
        } else {
            window.contentView = NSHostingView(rootView: root)
        }
        window.orderFrontRegardless()
        defer { window.close() }
        let source = AXElementSource(screenName: { state.screenName(of: $0, parentScreen: $1, title: $2) })
        await source.ready()
        if settle > .zero { try await Task.sleep(for: settle) }
        var shown: [UIElement] = []
        for _ in 0..<25 {
            let snapshot = source.snapshot()
            let mine = snapshot.windows.first { $0.number == window.windowNumber }
            shown = mine.map { window in
                snapshot.elements(in: window.index) + (includeScrolled ? snapshot.outOfSight.filter { $0.window == window.index } : [])
            } ?? []
            if enough(shown) { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        return shown
    }
}

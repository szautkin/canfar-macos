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
    static func pointTargets(_ state: AppState, waitingFor id: String, includeScrolled: Bool = false,
                             in test: XCTestCase) async throws -> Set<String> {
        let shown = try await elements(state, includeScrolled: includeScrolled,
                                       until: { $0.contains { $0.stable && $0.id == id } }, in: test)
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
        try await shown(state, size: size, settle: settle, includeScrolled: includeScrolled, locale: locale,
                        until: enough, in: test).elements
    }

    /// What `elements` reads, and the size the window's content had then.
    struct Shown {
        let elements: [UIElement]
        let contentSize: CGSize
    }

    /// `elements`, in a window as the app's own: resizable, held to its
    /// content's least size and no more (a `WindowGroup`'s `contentMinSize`),
    /// with the app's least window. An `NSHostingView` left as it comes sizes
    /// its window to the content's ideal size: the Portal, a `GeometryReader`,
    /// was read in a window 149 points tall for 600 asked (plan 95 U1 listed).
    /// `arriving`: the screen the person goes to once the window shows the one
    /// `state` is on, as a person does, with the screen's animation. The
    /// window is made at a size the screen holds (`LaidOut.held`).
    static func shown(_ state: AppState, size: CGSize = CGSize(width: 1200, height: 800), settle: Duration = .zero,
                      includeScrolled: Bool = false, locale: Locale? = nil, arriving: AppMode? = nil,
                      until enough: ([UIElement]) -> Bool, in test: XCTestCase) async throws -> Shown {
        try await AXReadable.require()
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: LaidOut.held(size)),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = TermsForTests.agreed(removedAfter: test).uiWindowPlace(.main).environment(state).mainWindowMinimum()
        func hosting<V: View>(_ view: V) -> NSView {
            let host = NSHostingView(rootView: view)
            host.sizingOptions = [.minSize]
            return host
        }
        if let locale {
            window.contentView = hosting(root.environment(\.locale, locale))
        } else {
            window.contentView = hosting(root)
        }
        window.orderFrontRegardless()
        // A closed window kept drawing `state`: the next screen it was moved to
        // ran its height away in a window no one read (plan 95 U1 listed).
        defer { window.contentView = nil; window.close() }
        let source = AXElementSource(screenName: { state.screenName(of: $0, parentScreen: $1, title: $2) })
        await source.ready()
        if settle > .zero { try await Task.sleep(for: settle) }
        if let arriving {
            state.navigateTo(arriving)
            try await Task.sleep(for: max(settle, .seconds(1)))
        }
        var shown: [UIElement] = []
        var satisfied = false
        for _ in 0..<25 {
            let snapshot = source.snapshot()
            let mine = snapshot.windows.first { $0.number == window.windowNumber }
            shown = mine.map { window in
                snapshot.elements(in: window.index) + (includeScrolled ? snapshot.outOfSight.filter { $0.window == window.index } : [])
            } ?? []
            satisfied = enough(shown)
            if satisfied { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        if !satisfied {
            XCTFail("what was waited for did not show in five seconds; \(shown.count) elements read")
        }
        return Shown(elements: shown, contentSize: window.contentLayoutRect.size)
    }
}

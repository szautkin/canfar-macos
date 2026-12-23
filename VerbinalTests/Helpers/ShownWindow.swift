// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
@testable import Verbinal

/// A view shown in a window as the app's own, to be read as an assistant reads it.
@MainActor
enum ShownWindow {
    /// Resizable, held to its content's least size and within the screen. `close` ends it.
    static func open(_ view: some View, size: CGSize) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: CGPoint(x: 120, y: 120), size: LaidOut.held(size)),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view)
        host.sizingOptions = [.minSize]
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        return window
    }

    static func close(_ window: NSWindow) {
        window.contentView = nil
        window.close()
    }

    /// The window's elements now; nil while the window is not listed.
    static func names(in window: NSWindow, by source: AXElementSource) -> [String]? {
        let snapshot = source.snapshot()
        return snapshot.windows.first { $0.number == window.windowNumber }
            .map { snapshot.elements(in: $0.index).compactMap(\.name) }
    }

    /// The window's elements once it is listed and two reads running say the
    /// same: SwiftUI builds its tree over several run-loop turns. A read cut
    /// at its time may have none.
    static func settled(_ window: NSWindow, by source: AXElementSource) async throws -> (UISnapshot, [UIElement]) {
        var last: [String]?
        var read: (UISnapshot, [UIElement])?
        try await waitUntil("the window to be read the same twice") {
            let snapshot = source.snapshot()
            guard let ref = snapshot.windows.first(where: { $0.number == window.windowNumber }) else { return false }
            let elements = snapshot.elements(in: ref.index)
            let now = elements.map { "\($0.id) \($0.name ?? "") \($0.frame)" }
            defer { last = now }
            guard now == last, !elements.isEmpty || snapshot.slowRead != nil else { return false }
            read = (snapshot, elements)
            return true
        }
        guard let read else { throw WaitedTooLong(description: "the window was not read") }
        return read
    }
}

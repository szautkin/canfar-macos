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
        let size = LaidOut.held(size)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(origin: .zero, size: size)
        // A little in from the corner, where the window has the room.
        let origin = CGPoint(x: screen.minX + min(120, max(0, screen.width - size.width)),
                             y: screen.minY + min(120, max(0, screen.height - size.height)))
        let window = NSWindow(contentRect: NSRect(origin: origin, size: size),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view)
        host.sizingOptions = [.minSize]
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        return window
    }

    /// The content goes with the window: a closed one kept drawing its state.
    static func close(_ window: NSWindow) {
        window.contentView = nil
        window.close()
    }

    /// The names of the window's elements now; nil while the window is not listed.
    static func names(in window: NSWindow, by source: AXElementSource) -> [String]? {
        let snapshot = source.snapshot()
        return snapshot.windows.first { $0.number == window.windowNumber }
            .map { snapshot.elements(in: $0.index).compactMap(\.name) }
    }

    /// The window's elements once they satisfy `enough` and two reads running say the
    /// same: SwiftUI builds its tree over several run-loop turns. A read cut
    /// at its time may have none.
    static func settled(_ window: NSWindow, by source: AXElementSource, _ what: String = "the window to be read",
                        until enough: ([UIElement]) -> Bool = { _ in true }) async throws -> (UISnapshot, [UIElement]) {
        var last: [String]?
        var read = (source.snapshot(), [UIElement]())
        try await eventually("\(what), the same twice") {
            let snapshot = source.snapshot()
            guard let ref = snapshot.windows.first(where: { $0.number == window.windowNumber }) else { return false }
            let elements = snapshot.elements(in: ref.index)
            read = (snapshot, elements)
            let now = elements.map { "\($0.id) \($0.name ?? "") \($0.enabled) \($0.frame)" }
            defer { last = now }
            return now == last && (!elements.isEmpty || snapshot.slowRead != nil) && enough(elements)
        }
        return read
    }
}

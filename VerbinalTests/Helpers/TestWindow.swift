// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
@testable import Verbinal

/// A view in a window as the app's own, for the tests that read it: resizable,
/// held to its content's least size, within the screen.
@MainActor
enum TestWindow {
    static func show(_ view: some View, _ size: CGSize) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: CGPoint(x: 40, y: 40), size: LaidOut.held(size)),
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
}

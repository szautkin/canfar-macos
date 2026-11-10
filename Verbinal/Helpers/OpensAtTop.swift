// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import AppKit
import SwiftUI

/// Opens a form at its top, nothing in it focused. A window focuses the
/// first view that takes focus — a form's first text editor, when toggles
/// and pop-ups above it do not — and scrolls to it: Settings ▸ AI Agent
/// opened on Session Instructions, "Allow external AI agents" out of sight
/// above (found 2026-11-10; `defaultFocus` did not stop it). Put behind the
/// form's first row: it takes that first focus, and scrolls it into view.
struct OpensAtTop: NSViewRepresentable {
    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {}

    final class Anchor: NSView {
        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            // After the window and SwiftUI have focused what they would.
            RunLoop.main.perform { [weak self] in
                guard let self, let window = self.window else { return }
                window.makeFirstResponder(self)
                self.scrollToVisible(self.bounds)
            }
        }
    }
}
#endif

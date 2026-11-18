// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

#if os(macOS)
import AppKit

/// The main window's least size, by the screen on show (the person,
/// 2026-11-18): the landing's tiles flow four, three, then two to a line, so
/// its window narrows to two tiles' width; every other screen needs 900
/// points, and leaving the landing widens a narrower window to that.
enum MainWindowSize {
    static let minWidth: CGFloat = 900
    static let minHeight: CGFloat = 600

    /// The least width for `mode`: the landing's two tiles side by side, or every other screen's.
    static func minWidth(_ mode: AppMode) -> CGFloat { mode == .landing ? LandingView.narrowestWidth : minWidth }
}

private struct MainWindowMinimum: ViewModifier {
    let appState: AppState
    /// The window this root is in; a reference, so finding it is no change of state.
    @State private var found = FoundWindow()

    func body(content: Content) -> some View {
        content
            .frame(minWidth: MainWindowSize.minWidth(appState.currentMode), minHeight: MainWindowSize.minHeight)
            .background(WindowProbe(found: found).frame(width: 0, height: 0).accessibilityHidden(true))
            .onChange(of: appState.currentMode) { _, mode in widen(to: MainWindowSize.minWidth(mode)) }
    }

    /// A window narrower than `width` — left narrow on the landing — as wide as the screen now shown needs,
    /// about its centre.
    private func widen(to width: CGFloat) {
        guard let window = found.window else { return }
        let content = window.contentRect(forFrameRect: window.frame)
        guard content.width < width else { return }
        var wider = content
        wider.origin.x -= (width - content.width) / 2
        wider.size.width = width
        window.setFrame(window.frameRect(forContentRect: wider), display: true, animate: true)
    }
}

@MainActor
private final class FoundWindow {
    weak var window: NSWindow?
}

private struct WindowProbe: NSViewRepresentable {
    let found: FoundWindow

    final class Probe: NSView {
        var found: FoundWindow?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            found?.window = window
        }
    }

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.found = found
        return probe
    }

    func updateNSView(_ probe: Probe, context: Context) { probe.found = found }
}

extension View {
    /// The main window's least size, by the screen `appState` shows; leaving the landing widens a narrow window.
    func mainWindowMinimum(_ appState: AppState) -> some View { modifier(MainWindowMinimum(appState: appState)) }
}
#endif

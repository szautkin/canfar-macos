// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import AppKit
import SwiftUI

/// Settings opens on the main window's display (QA 83, 83-H-4). SwiftUI's
/// Settings window reopens where it last closed: on another display, when
/// it was moved there once.
enum SettingsPlacement {
    /// Where Settings goes as it opens: centred on the main window, inside
    /// that window's screen. Nil when it is on that screen already, or no
    /// main window shows. `screens` are the screens' visible frames.
    static func frame(for settings: NSRect, mainWindow: NSRect?, screens: [NSRect]) -> NSRect? {
        guard let main = mainWindow, let home = screen(of: main, in: screens),
              screen(of: settings, in: screens) != home else { return nil }
        var frame = settings
        frame.origin.x = min(max(main.midX - frame.width / 2, home.minX), max(home.minX, home.maxX - frame.width))
        frame.origin.y = min(max(main.midY - frame.height / 2, home.minY), max(home.minY, home.maxY - frame.height))
        return frame
    }

    /// The screen holding most of `frame`; nil when it is on none.
    static func screen(of frame: NSRect, in screens: [NSRect]) -> NSRect? {
        let best = screens.max { area($0.intersection(frame)) < area($1.intersection(frame)) }
        return best.flatMap { area($0.intersection(frame)) > 0 ? $0 : nil }
    }

    private static func area(_ rect: NSRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }
}

/// Watches the Settings window come on screen — opened, or opened again —
/// and places it then; where the person moves it while it is open stays.
private struct SettingsPlacementReader: NSViewRepresentable {
    final class Probe: NSView {
        private var observer: NSObjectProtocol?
        private var shown = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            shown = false
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.visibilityChanged() }
            }
            visibilityChanged()
        }

        private func visibilityChanged() {
            guard let window else { return }
            let visible = window.isVisible
            defer { shown = visible }
            guard visible, !shown,
                  let frame = SettingsPlacement.frame(for: window.frame,
                                                      mainWindow: UIWindowPlaces.shared.windows(.main).first?.frame,
                                                      screens: NSScreen.screens.map(\.visibleFrame)) else { return }
            window.setFrame(frame, display: true)
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ probe: Probe, context: Context) {}
}

extension View {
    /// For the Settings window's root: it opens on the main window's display.
    func opensOnTheMainWindowsDisplay() -> some View {
        background(SettingsPlacementReader().frame(width: 0, height: 0).accessibilityHidden(true))
    }
}
#endif

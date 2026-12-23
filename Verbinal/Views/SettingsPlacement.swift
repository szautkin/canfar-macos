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
/// it was moved there once. Moved only once it showed, it flashed there
/// first: it is placed while nobody sees it — its kept frame forgotten at
/// launch and as it closes, and a hidden one moved with the main window.
enum SettingsPlacement {
    /// The name AppKit keeps SwiftUI's Settings window frame under.
    static let autosaveName = "com_apple_SwiftUI_Settings_window"

    /// Forgets where Settings last was: a new one opens where AppKit puts a
    /// new window, on the screen of the window in front.
    static func forgetSavedFrame(_ name: String = autosaveName) {
        NSWindow.removeFrame(usingName: name)
    }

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

/// Places the Settings window by the main window: as it is made, while it
/// is hidden and the main window changes screen, as it closes — and, if
/// it still comes on screen elsewhere, at once. Where the person moves it
/// while it is open stays.
private struct SettingsPlacementReader: NSViewRepresentable {
    final class Probe: NSView {
        private var observers: [NSObjectProtocol] = []
        private var shown = false

        deinit {
            // A window released with its views may never move them out of it.
            observers.forEach(NotificationCenter.default.removeObserver)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            shown = false
            guard let window else { return }
            let center = NotificationCenter.default
            observers.append(center.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.visibilityChanged() }
            })
            observers.append(center.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                // Once it has gone: placed unseen for the next time, its frame not kept.
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.closed() } }
            })
            observers.append(center.addObserver(
                forName: NSWindow.didChangeScreenNotification, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let moved = note.object as? NSWindow, UIWindowPlaces.shared.place(of: moved) == .main else { return }
                    self?.placeWhileHidden()
                }
            })
            if !window.isVisible { place(window) }
            visibilityChanged()
        }

        private func visibilityChanged() {
            guard let window else { return }
            let visible = window.isVisible
            defer { shown = visible }
            guard visible, !shown, let frame = Self.frame(for: window) else { return }
            window.alphaValue = 0
            window.setFrame(frame, display: false)
            DispatchQueue.main.async { window.alphaValue = 1 }
        }

        private func placeWhileHidden() {
            guard let window, !window.isVisible else { return }
            place(window)
        }

        private func closed() {
            guard let window, !window.isVisible else { return }
            // An occluded window may close without saying so: the next opening is looked at afresh.
            shown = false
            place(window)
            SettingsPlacement.forgetSavedFrame(window.frameAutosaveName.isEmpty ? SettingsPlacement.autosaveName
                                                                                 : window.frameAutosaveName)
        }

        private func place(_ window: NSWindow) {
            if let frame = Self.frame(for: window) { window.setFrame(frame, display: false) }
        }

        private static func frame(for window: NSWindow) -> NSRect? {
            SettingsPlacement.frame(for: window.frame, mainWindow: UIWindowPlaces.shared.windows(.main).first?.frame,
                                    screens: NSScreen.screens.map(\.visibleFrame))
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

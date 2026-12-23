// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import AppKit

/// The app's windows go with its main window. Settings is a window of its
/// own, and closing the main window does not quit the app — so without
/// this, Settings, the hints over it, or a session request would stay on
/// screen with nothing behind them. When the last main window closes, the
/// app's other windows are closed with it.
@MainActor
final class AppWindows {
    /// The main window's scene, as `openWindow` names it.
    static let mainID = "main"

    /// Opens a new main window: SwiftUI's `openWindow`, handed over by the
    /// main window when it shows — AppKit's reopen makes none (handout 31).
    var openMain: (@MainActor () -> Void)?
    /// Opens Settings: SwiftUI's `openSettings`, handed over the same way.
    var openSettings: (@MainActor () -> Void)?

    private let places: UIWindowPlaces
    private var observer: NSObjectProtocol?

    init(places: UIWindowPlaces? = nil, lastMainWindowClosed: @escaping @MainActor (_ closing: NSWindow) -> Void) {
        let places = places ?? .shared
        self.places = places
        observer = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil,
                                                          queue: .main) { [places] note in
            MainActor.assumeIsolated {
                guard let closing = note.object as? NSWindow, places.place(of: closing) == .main,
                      // A minimized main window is still open.
                      !NSApp.windows.contains(where: {
                          $0 !== closing && ($0.isVisible || $0.isMiniaturized) && places.place(of: $0) == .main
                      }) else { return }
                lastMainWindowClosed(closing)
            }
        }
    }

    /// Brings the main window back for an assistant's open_ui (plan 30 T2):
    /// the app unhidden, a minimized window restored, a closed one opened
    /// again as a click on the Dock icon opens it. One on another desktop
    /// stays there.
    func showMain() {
        if NSApp.isHidden { NSApp.unhide(nil) }
        let mains = NSApp.windows.filter { places.place(of: $0) == .main }
        if let window = mains.first(where: \.isVisible) {
            window.orderFrontRegardless()
        } else if let window = mains.first(where: \.isMiniaturized) {
            window.deminiaturize(nil)
        } else if let openMain {
            openMain()
        } else {
            _ = NSApp.delegate?.applicationShouldHandleReopen?(NSApp, hasVisibleWindows: false)
        }
    }

    /// For `open_settings` with the main window closed: the view that hears the request is in that
    /// window, so it is brought back — Settings does not show without it — and Settings opened by
    /// the action it handed over.
    func openSettingsIfMainClosed() {
        let shows = NSApp.windows.contains { places.place(of: $0) == .main && ($0.isVisible || $0.isMiniaturized) }
        guard !shows else { return }
        showMain()
        openSettings?()
    }

    /// From Settings, to what the main window shows: Settings closes and the
    /// main window comes forward. About ▸ Features… opened its sheet over
    /// Settings — a sheet on a sheet (QA 83; plan 84 D7).
    func leaveSettings() {
        for window in places.windows(.settings) { window.close() }
        showMain()
        places.windows(.main).first?.makeKeyAndOrderFront(nil)
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }
}
#endif

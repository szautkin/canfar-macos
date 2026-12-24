// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI

/// Whether the keys go to the main window: not to Settings, a dialog or a
/// panel. The menu names what ⌘W would close by it.
@Observable
@MainActor
final class FrontWindow {
    private(set) var isMain = true
    @ObservationIgnored private let places: UIWindowPlaces
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init(places: UIWindowPlaces? = nil) {
        self.places = places ?? .shared
        for name in [NSWindow.didBecomeKeyNotification, UIWindowPlaces.didPlace] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated { self?.look(at: window) }
            })
        }
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    private func look(at window: NSWindow?) {
        guard let window, window.isKeyWindow else { return }
        let now = places.place(of: window) == .main
        if now != isMain { isMain = now }
    }
}

/// File ▸ New Tab, Close Tab and Close Window; Window ▸ Show Previous File
/// and Show Next File: the same in every viewer (plan 99).
struct OpenFilesCommands: Commands {
    let appState: AppState
    let frontWindow: FrontWindow
    /// Behind the Terms, no file is reached.
    let isEnabled: Bool

    private var files: (any OpenFilesList)? { isEnabled && frontWindow.isMain ? appState.openFiles : nil }

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("New Tab") { files?.newTabAction?() }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(files?.newTabAction == nil)
        }
        CommandGroup(replacing: .saveItem) { CloseItems(files: files) }
        CommandGroup(after: .windowSize) {
            Divider()
            Button("Show Previous File") { files?.showNeighbour(-1) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
                .disabled(files?.hasOthers != true)
            Button("Show Next File") { files?.showNeighbour(1) }
                .keyboardShortcut(.tab, modifiers: .control)
                .disabled(files?.hasOthers != true)
        }
    }
}

/// ⌘W closes the file in front, and the window when there is none.
struct CloseItems: View {
    let files: (any OpenFilesList)?

    var body: some View {
        if let title = files?.closeTitle {
            Button(title) { Self.close(files, in: NSApp.keyWindow) }
                .keyboardShortcut("w", modifiers: .command)
            Button("Close Window") { Self.closeWindow() }
                .keyboardShortcut("w", modifiers: [.command, .shift])
        } else {
            Button("Close") { Self.closeWindow() }
                .keyboardShortcut("w", modifiers: .command)
        }
        // macOS's own, which goes with the Close these replace.
        Button("Close All") { Self.closeAllWindows() }
            .keyboardShortcut("w", modifiers: [.command, .option])
    }

    /// The file goes only when the keys are the main window's; else the
    /// window they are in: a tab never goes from behind a dialog.
    static func close(_ files: (any OpenFilesList)?, in window: NSWindow?, orWindow: () -> Void = Self.closeWindow) {
        guard let files, files.closeTitle != nil, let window, UIWindowPlaces.shared.place(of: window) == .main else {
            return orWindow()
        }
        files.closeFront()
    }

    /// As macOS's own Close does: whichever window takes it.
    static func closeWindow() {
        NSApp.sendAction(#selector(NSWindow.performClose(_:)), to: nil, from: nil)
    }

    static func closeAllWindows() {
        for window in NSApp.windows where window.isVisible && window.styleMask.contains(.closable) { window.performClose(nil) }
    }
}

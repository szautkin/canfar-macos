// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin
//
// Held by plan 96's oracle O6 (AppSourcesTests), with plan 97 tier 3: read docs/oracles.md before changing it.

import AppKit

/// Tells when Verbinal's windows come into the person's sight or go out of it (plan 97 tier 3): hidden,
/// minimized, on another desktop, closed, or back. AppKit says so by notifications, not by state the
/// app observes, so the watch looks again at each, and tells only a move. The first look is no news, as
/// the surface's.
@MainActor
final class WindowWatch {
    typealias State = AppHappening.WindowState

    /// What AppKit says when a window, or the app, may have moved in or out of sight.
    static let appNotifications: [Notification.Name] = [
        NSApplication.didHideNotification, NSApplication.didUnhideNotification,
        NSApplication.didBecomeActiveNotification,
        NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
        NSWindow.willCloseNotification, NSWindow.didBecomeKeyNotification,
        NSWindow.didChangeOcclusionStateNotification,
    ]
    /// The desktop changed: a window there is in sight, or out of it.
    static let workspaceNotifications: [Notification.Name] = [NSWorkspace.activeSpaceDidChangeNotification]

    /// Where the windows are now; nil before there is an app to have any.
    private let read: () -> State?
    private let tell: (State) -> Void
    /// Where the windows were at the last look.
    private(set) var told: State?
    private var observers: [Observation] = []
    /// The look coming, one for a burst of notifications.
    private var pendingLook: Task<Void, Never>?

    /// One notification heard, until it is let go of — with its watch, at the latest.
    private final class Observation {
        private let center: NotificationCenter
        private let token: NSObjectProtocol

        init(_ center: NotificationCenter, _ token: NSObjectProtocol) {
            self.center = center
            self.token = token
        }

        deinit {
            center.removeObserver(token)
        }
    }

    init(read: @escaping () -> State?, tell: @escaping (State) -> Void) {
        self.read = read
        self.tell = tell
    }

    func start(center: NotificationCenter = .default,
               workspace: NotificationCenter = NSWorkspace.shared.notificationCenter) {
        stop()
        told = read()
        for (from, names) in [(center, Self.appNotifications), (workspace, Self.workspaceNotifications)] {
            for name in names {
                let token = from.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.lookSoon() }
                }
                observers.append(Observation(from, token))
            }
        }
    }

    func stop() {
        observers = []
        pendingLook?.cancel()
        pendingLook = nil
    }

    /// A window about to close still shows: look once AppKit is done with it.
    private func lookSoon() {
        guard pendingLook == nil else { return }
        pendingLook = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            self?.pendingLook = nil
            self?.look()
        }
    }

    /// Tells where the windows are, when they moved since the last look: the first is no news.
    func look() {
        guard let now = read(), now != told else { return }
        let first = told == nil
        told = now
        if !first { tell(now) }
    }
}

extension AXElementSource {
    /// Verbinal's own windows, the hints' overlay aside.
    static var ownWindows: [NSWindow] {
        NSApp.windows.filter { PointableID.Window(identifier: $0.identifier?.rawValue) != .hints }
    }

    /// Whether a window of Verbinal's shows here: not hidden, minimized or
    /// on another desktop — what `navigate_to` tells too (plan 30 N4).
    static var anyShowing: Bool { windowState == .shown }

    /// Where Verbinal's windows are, as the person sees them: what
    /// `window.changed` tells (plan 97 tier 3). Nil before the app is there:
    /// SwiftUI on macOS 14 and 15 makes the app's state first, and `NSApp`
    /// read then ended the app at launch.
    static var windowState: AppHappening.WindowState? {
        guard let app = NSApp else { return nil }
        return .of(hidden: app.isHidden, ownWindows.map {
            .init(visible: $0.isVisible, minimized: $0.isMiniaturized, here: $0.isOnActiveSpace)
        })
    }
}

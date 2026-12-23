// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import UserNotifications
import os

#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - Cross-Platform Colors

extension Color {
    static var cardBackground: Color {
        #if os(macOS)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color(uiColor: .secondarySystemGroupedBackground)
        #endif
    }

    static var platformSeparator: Color {
        #if os(macOS)
        Color(nsColor: .separatorColor)
        #else
        Color(uiColor: .separator)
        #endif
    }

    /// The window's own background: what a readout box over a plot is filled with.
    static var windowBackground: Color {
        #if os(macOS)
        Color(nsColor: .windowBackgroundColor)
        #else
        Color(uiColor: .systemBackground)
        #endif
    }

    static var textFieldBackground: Color {
        #if os(macOS)
        Color(nsColor: .textBackgroundColor)
        #else
        Color(uiColor: .systemBackground)
        #endif
    }
}

// MARK: - Clipboard

enum PlatformClipboard {
    /// Puts `string` on the clipboard. False when the clipboard refused it,
    /// so a copy is never claimed that did not happen.
    @discardableResult
    static func copy(_ string: String) -> Bool {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(string, forType: .string)
        #else
        UIPasteboard.general.string = string
        return UIPasteboard.general.string == string
        #endif
    }
}

// MARK: - App Badge

enum PlatformBadge {
    @MainActor
    static func set(_ count: Int) {
        #if os(macOS)
        NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
        #else
        UNUserNotificationCenter.current().setBadgeCount(count) { error in
            if let error {
                Logger(subsystem: "com.codebg.Verbinal", category: "Badge")
                    .error("Badge not set: \(error.localizedDescription, privacy: .public)")
            }
        }
        #endif
    }

    @MainActor
    static func clear() {
        set(0)
    }
}

// MARK: - Sheet Sizing

extension View {
    /// Applies a fixed frame on macOS (where sheets need explicit sizing).
    /// On iOS, sheets size naturally — this is a no-op.
    func sheetFrame(
        width: CGFloat? = nil,
        minWidth: CGFloat? = nil,
        minHeight: CGFloat? = nil
    ) -> some View {
        #if os(macOS)
        self.frame(
            minWidth: minWidth ?? width,
            idealWidth: width,
            minHeight: minHeight
        )
        #else
        self
        #endif
    }

    /// macOS: run `action` on Escape (⎋) — the sheet keyboard-dismissal
    /// contract. iOS: no-op (`onExitCommand` doesn't exist there, and
    /// sheets are swipe-dismissable natively).
    @ViewBuilder
    func onEscape(_ action: @escaping () -> Void) -> some View {
        #if os(macOS)
        self.onExitCommand(perform: action)
        #else
        self
        #endif
    }

    /// macOS has a compact list-style `.checkbox` ToggleStyle; iOS only
    /// ships the heavyweight switch. Use the platform default on iOS —
    /// callers were written for the macOS look, so the iOS branch is the
    /// "least surprise" fallback rather than a styled equivalent.
    @ViewBuilder
    func platformCheckboxToggle() -> some View {
        #if os(macOS)
        self.toggleStyle(.checkbox)
        #else
        self
        #endif
    }

    /// macOS has `.buttonStyle(.link)` (underlined accent text); iOS has
    /// no equivalent built-in. Use `.plain` + accent tint on iOS so the
    /// callout reads as a link without underline.
    @ViewBuilder
    func platformLinkButton() -> some View {
        #if os(macOS)
        self.buttonStyle(.link)
        #else
        self.buttonStyle(.plain).foregroundStyle(Color.accentColor)
        #endif
    }
}

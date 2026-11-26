// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI

/// A view laid out in a real window, and what AppKit made of it: the split
/// views, and the controls that reach past their room. Sizes SwiftUI reports
/// miss an HSplitView's overflow; the window's views show it.
@MainActor
enum LaidOut {
    /// `view` in a window of `size`, laid out; `body` reads it before it closes. `settle` waits out a
    /// screen's transition first: a pane read while it scales in is cut at both edges.
    static func window<V: View>(_ view: V, _ size: CGSize, settle: TimeInterval = 0,
                                _ body: (NSView) throws -> Void) rethrows {
        let host = NSHostingView(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.close() }
        spin(0.6 + settle)
        host.layoutSubtreeIfNeeded()
        try body(host)
    }

    static func spin(_ seconds: TimeInterval) {
        let until = Date().addingTimeInterval(seconds)
        while Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }

    static func splitViews(in view: NSView) -> [NSSplitView] {
        (view as? NSSplitView).map { [$0] } ?? view.subviews.flatMap(splitViews)
    }

    /// The controls that reach past `host`'s edges — the segmented pickers,
    /// sliders, steppers and buttons AppKit draws: content that will not shrink
    /// to its pane is centred and cut at both edges. What a scroll view holds
    /// is held to its content's width, which scrolls when wider than the
    /// scroll view (Search's data train); the scroll view itself, to its
    /// room. Its scroll bars are its own, placed by AppKit: not looked at.
    static func controlsOutside(_ host: NSView) -> [String] {
        var found: [String] = []
        func check(_ view: NSView, _ what: String, in room: NSRect) {
            let frame = view.convert(view.bounds, to: host)
            // A point and a half for a control that fills its pane exactly,
            // settling after a screen's transition; a spill is tens.
            if frame.minX < room.minX - 1.5 || frame.maxX > room.maxX + 1.5 {
                found.append("\(what) from \(frame.minX) to \(frame.maxX) of \(room.minX)…\(room.maxX)")
            }
        }
        func walk(_ view: NSView, in room: NSRect) {
            guard !view.isHiddenOrHasHiddenAncestor else { return }
            if let scroll = view as? NSScrollView, let document = scroll.documentView {
                check(scroll.contentView, "a scroll view", in: room)
                walk(document, in: document.convert(document.bounds, to: host))
                return
            }
            if view is NSControl { check(view, "\(type(of: view))", in: room) }
            view.subviews.forEach { walk($0, in: room) }
        }
        walk(host, in: host.bounds)
        return found
    }

    /// The controls in each split view's panes that reach past their pane.
    static func controlsOutsideTheirPanes(_ host: NSView) -> [String] {
        var found: [String] = []
        for split in splitViews(in: host) {
            for (index, pane) in split.arrangedSubviews.enumerated() {
                found += controlsOutside(pane).map { "pane \(index): \($0)" }
            }
        }
        return found
    }

    /// The split views wider than their room: panes whose least widths add up
    /// to more than the window gives them.
    static func splitsWiderThanTheirRoom(_ host: NSView) -> [String] {
        splitViews(in: host).compactMap { split in
            let room = split.superview?.bounds.width ?? 0
            return split.frame.width > room + 0.5 ? "a split view \(Int(split.frame.width)) wide in \(Int(room))" : nil
        }
    }
}

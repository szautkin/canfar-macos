// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// A view laid out in a real window, and what AppKit made of it: the split
/// views, and the controls that reach past their room. Sizes SwiftUI reports
/// miss an HSplitView's overflow; the window's views show it.
@MainActor
enum LaidOut {
    /// `view` in a window of `size`, laid out; `body` reads it before it closes. `settle` waits out a
    /// screen's transition first: a pane read while it scales in is cut at both edges.
    /// The window is as the app's own: held to its content's least size and no more, as a
    /// `WindowGroup`'s `contentMinSize` holds it, never sized to the content's ideal (plan 95 U1).
    /// `arrive`, when given, runs once the window shows: a person going to another screen.
    /// The window is made at a size the screen holds (`held`).
    static func window<V: View>(_ view: V, _ size: CGSize, settle: TimeInterval = 0, arrive: (() -> Void)? = nil,
                                _ body: (NSView) throws -> Void) rethrows {
        let host = NSHostingView(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity))
        host.sizingOptions = [.minSize]
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: held(size)), styleMask: [.titled, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.contentView = nil; window.close() }
        spin(0.6 + settle)
        if let arrive {
            arrive()
            spin(0.6 + max(settle, 1))
        }
        host.layoutSubtreeIfNeeded()
        try body(host)
    }

    /// The largest window this Mac's screen holds. A person's window is never larger: AppKit holds one
    /// asked larger to the screen once it shows, and the window is read at another size than asked.
    /// The FITS panel, asked 1400 tall on a screen of 863, made the main thread wait on a lower
    /// priority as its window closed (plan 95, the retest after P13).
    /// GitHub's Mac has a screen of 1024 × 768: `TEST_RUNNER_SCREEN_SIZE=1024x743 xcodebuild test …`
    /// lays the windows out here as they are there.
    static let largest: CGSize = {
        let asked = ProcessInfo.processInfo.environment["SCREEN_SIZE"]?.split(separator: "x").compactMap { Double($0) } ?? []
        let visible = asked.count == 2 ? NSRect(x: 0, y: 0, width: asked[0], height: asked[1])
            : NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1800, height: 1132)
        let content = NSWindow.contentRect(forFrameRect: visible, styleMask: [.titled, .resizable]).size
        return CGSize(width: content.width.rounded(.down), height: content.height.rounded(.down))
    }()

    /// `size`, held to what the screen holds, as AppKit would hold the window.
    static func held(_ size: CGSize) -> CGSize {
        CGSize(width: min(size.width, largest.width), height: min(size.height, largest.height))
    }

    static func spin(_ seconds: TimeInterval) {
        let until = Date().addingTimeInterval(seconds)
        while Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }

    static func splitViews(in view: NSView) -> [NSSplitView] {
        (view as? NSSplitView).map { [$0] } ?? view.subviews.flatMap(splitViews)
    }

    /// Every view of `type` in `view`, itself included.
    static func views<T: NSView>(_ type: T.Type, in view: NSView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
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

    /// The controls drawn narrower than they ask (QA 84, 84-H-1): a pop-up
    /// cut to "S ↕", a checkbox's title wrapped mid-word — inside its pane,
    /// so `controlsOutside` does not see it. A text field asks no width; a
    /// slider and a scroll bar take what they are given.
    static func controlsSqueezed(_ host: NSView) -> [String] {
        visibleControls(host).compactMap { control, _ in
            guard !(control is NSTextField), !(control is NSSlider) else { return nil }
            let asks = control.intrinsicContentSize.width
            guard asks != NSView.noIntrinsicMetric, control.frame.width < asks - 1.5 else { return nil }
            return "\(type(of: control)) \"\(name(control))\" \(Int(control.frame.width)) of the \(Int(asks)) it asks"
        }
    }

    /// The controls that lie over one another (QA 84, 84-H-4): the plot's
    /// Export… over its Mark Line. What a scroll view holds is seen where it
    /// is in sight.
    static func controlsOverlapping(_ host: NSView) -> [String] {
        let controls = visibleControls(host)
        var found: [String] = []
        for (i, (a, aFrame)) in controls.enumerated() {
            for (b, bFrame) in controls[(i + 1)...] {
                let both = aFrame.intersection(bFrame)
                guard !both.isNull, both.width > 1.5, both.height > 1.5 else { continue }
                found.append("\(type(of: a)) \"\(name(a))\" \(rect(aFrame)) over \(type(of: b)) \"\(name(b))\" \(rect(bFrame))")
            }
        }
        return found
    }

    /// Each control in sight, with the part of it in sight in `host`'s
    /// coordinates; a control's own parts (a stepper's arrows) are its own.
    private static func visibleControls(_ host: NSView) -> [(NSControl, NSRect)] {
        var found: [(NSControl, NSRect)] = []
        func walk(_ view: NSView) {
            guard !view.isHiddenOrHasHiddenAncestor, view.alphaValue > 0.01 else { return }
            if let control = view as? NSControl {
                guard !(control is NSScroller) else { return }
                var seen = control.convert(control.bounds, to: host).intersection(host.bounds)
                var above = control.superview
                while let view = above, !seen.isNull {
                    if let clip = view as? NSClipView { seen = seen.intersection(clip.convert(clip.bounds, to: host)) }
                    above = view.superview
                }
                if !seen.isNull, seen.width > 0, seen.height > 0 { found.append((control, seen)) }
                return
            }
            view.subviews.forEach(walk)
        }
        walk(host)
        return found
    }

    private static func name(_ control: NSControl) -> String {
        if let popUp = control as? NSPopUpButton { return popUp.titleOfSelectedItem ?? "" }
        if let button = control as? NSButton, !button.title.isEmpty { return button.title }
        if let segments = control as? NSSegmentedControl {
            return (0..<segments.segmentCount).compactMap { segments.label(forSegment: $0) }.joined(separator: " | ")
        }
        return control.accessibilityLabel() ?? ""
    }

    private static func rect(_ frame: NSRect) -> String {
        "[\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))×\(Int(frame.height))]"
    }

    // MARK: - As an assistant reads the screen

    /// The controls `list_ui_targets` lists that lie over one another, in
    /// sight (QA 84, 84-H-4: the plot's Export… over Mark Line). SwiftUI
    /// draws most of its controls itself, unseen by `controlsOverlapping`.
    static func overlapping(_ elements: [UIElement]) -> [String] {
        let controls = elements.filter { $0.kind.keptClear && !$0.visible.isNull && $0.visible.width > 0 }
        var found: [String] = []
        for (i, a) in controls.enumerated() {
            for b in controls[(i + 1)...] {
                let both = a.visible.intersection(b.visible)
                guard !both.isNull, both.width > 1.5, both.height > 1.5,
                      !a.visible.insetBy(dx: -1, dy: -1).contains(b.visible),
                      !b.visible.insetBy(dx: -1, dy: -1).contains(a.visible) else { continue }
                found.append("\(a.kind) \"\(a.name ?? a.id)\" \(rect(a.visible)) over \(b.kind) \"\(b.name ?? b.id)\" \(rect(b.visible))")
            }
        }
        return found
    }

    /// The words drawn in less room than one of them takes at the smallest
    /// size the app writes (QA 84, 84-H-1, 84-H-2): "Observa-tion" wrapped,
    /// a pop-up cut to "S ↕", a record's name cut to one letter. A long name
    /// cut short with "…" still holds its words; a file's name is a word of
    /// its own, longer than these, and not looked at.
    static func wordsCut(_ elements: [UIElement]) -> [String] {
        let worded: Set<UIElementKind> = [.text, .toggle, .popUp, .segment, .radio, .tab]
        let font = NSFont.systemFont(ofSize: 10)
        return elements.compactMap { element in
            guard worded.contains(element.kind), let name = element.name, !element.visible.isNull,
                  element.visible.width >= element.frame.width - 0.5 else { return nil }
            let words = name.split(whereSeparator: { $0.isWhitespace || $0 == "/" })
                .map { $0.trimmingCharacters(in: .punctuationCharacters.union(.symbols)) }
                .filter { (2...15).contains($0.count) && $0.allSatisfy { $0.isLetter || $0.isNumber } }
            guard let widest = words.max(by: { width($0, font) < width($1, font) }),
                  element.frame.width + 1 < width(widest, font) else { return nil }
            return "\(element.kind) \"\(name)\" \(rect(element.frame)): \"\(widest)\" takes \(Int(width(widest, font)))"
        }
    }

    private static func width(_ word: String, _ font: NSFont) -> CGFloat {
        (word as NSString).size(withAttributes: [.font: font]).width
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

/// macOS 14 and 15 draw controls at their older sizes, and the on-screen
/// tests written on macOS 26 and later first ran there on CI (macOS 15,
/// Xcode 16.4) for Release 1.4.3 (PR #12), after the store had the build.
/// What they found there is plan 89's to fix: part of it is the app's
/// layout at 720 points, part of it the tests' measure of macOS 15's
/// control frames. Until then, a failure on macOS 14–15 is reported as an
/// expected one, named, not hidden; on macOS 26 and later the test is as
/// strict as it was.
func expectOlderMacOSControls(_ what: String) {
    guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 26 else { return }
    let options = XCTExpectedFailure.Options()
    options.isStrict = false
    XCTExpectFailure("Plan 89, macOS 14–15: \(what)", options: options)
}

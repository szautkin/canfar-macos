// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import AppKit
@preconcurrency import ApplicationServices

/// Acting on an element of the last snapshot: bringing it into view,
/// selecting it, opening and closing it (plan 27).
extension AXElementSource {
    /// Scrolls each scroll area round an element of the last snapshot —
    /// innermost first — until the element is in sight in it, and answers
    /// its accessibility object, to find again in the next snapshot.
    /// SwiftUI's controls do not take the accessibility action for this, so
    /// the scroll view behind each area is asked directly, as AppKit asks it;
    /// when that does not bring it in, the area is paged towards it, as
    /// VoiceOver pages, a page at a time.
    func scrollIntoView(_ element: UIElement) async -> AXUIElement? {
        guard let target = self.element(element.handle) else { return nil }
        for clip in element.clips.reversed() {
            guard let area = self.element(clip) else { continue }
            if let areaFrame = Self.readFrame(area), let targetFrame = Self.readFrame(target),
               !Self.shows(targetFrame, in: areaFrame), let scrollView = Self.scrollView(at: areaFrame) {
                Self.reveal(targetFrame, in: scrollView)
                try? await Task.sleep(for: .milliseconds(80))
            }
            var last: CGRect?
            for _ in 0..<Self.maxPages {
                // A call given up on scrolls the person's screen no further.
                guard !Task.isCancelled else { return target }
                guard let areaFrame = Self.readFrame(area), let targetFrame = Self.readFrame(target),
                      !Self.shows(targetFrame, in: areaFrame), targetFrame != last else { break }
                last = targetFrame
                let page = Self.page(towards: targetFrame, in: areaFrame)
                guard AXUIElementPerformAction(area, page as CFString) == .success else { break }
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
        return target
    }

    /// Selects a list's row or item of the last snapshot, as a click selects
    /// it: a row by its selected state — confirmed, since a list without a
    /// selection keeps none — an item by its own action, which for an item
    /// is its selection (`pointableItem(select:)`). Nothing else: a button is
    /// never pressed by this. Answers whether it is selected.
    func select(_ element: UIElement) async -> Bool {
        guard let target = self.element(element.handle) else { return false }
        switch element.kind {
        case .row:
            var settable: DarwinBoolean = false
            guard AXUIElementIsAttributeSettable(target, kAXSelectedAttribute as CFString, &settable) == .success,
                  settable.boolValue,
                  AXUIElementSetAttributeValue(target, kAXSelectedAttribute as CFString, kCFBooleanTrue) == .success
            else { return false }
            try? await Task.sleep(for: .milliseconds(120))
            return (Self.value(target, kAXSelectedAttribute) as? Bool) == true
        case .item:
            var names: CFArray?
            guard AXUIElementCopyActionNames(target, &names) == .success,
                  (names as? [String])?.contains(kAXPressAction) == true else { return false }
            return AXUIElementPerformAction(target, kAXPressAction as CFString) == .success
        case .tab, .segment, .radio:
            // Selecting one is what the person's click does: view state, the
            // others of its group let go (plan 30 T5).
            guard AXUIElementPerformAction(target, kAXPressAction as CFString) == .success else { return false }
            try? await Task.sleep(for: .milliseconds(150))
            if let value = Self.value(target, kAXValueAttribute) as? NSNumber { return value.intValue == 1 }
            return (Self.value(target, kAXSelectedAttribute) as? Bool) ?? true
        default:
            return false
        }
    }

    /// Opens a closed section or menu of the last snapshot, as a click opens
    /// it (plan 27 C). A section is confirmed open. A menu opens after this
    /// returns: an open menu holds the app until the person chooses from it
    /// or presses Esc, and the answer must not wait on them. Answers whether
    /// it is open, or opening.
    func open(_ element: UIElement) async -> Bool {
        // macOS ignores a press on a disabled control: nothing would open.
        guard let target = self.element(element.handle), element.closed, element.enabled else { return false }
        switch element.kind {
        case .disclosure:
            guard AXUIElementPerformAction(target, kAXPressAction as CFString) == .success else { return false }
            try? await Task.sleep(for: .milliseconds(150))
            return Self.expanded(target) == true
        case .popUp, .menuButton, .menu:
            Self.afterAnswering(target, kAXPressAction)
            return true
        default:
            // A control that opens a sheet or popover — or a system file
            // panel, which holds the app until the person answers it (plan 30 T2).
            guard element.presents != nil else { return false }
            Self.afterAnswering(target, kAXPressAction)
            return true
        }
    }

    /// Acts on it once the answer is on its way. What it opens — a menu, a
    /// system file panel — may hold the app until the person answers it;
    /// done from the run loop, not from the main queue, it leaves the main
    /// queue free while it waits, so the tools still answer.
    private static func afterAnswering(_ target: AXUIElement, _ action: String) {
        RunLoop.main.perform {
            let answer = AXUIElementPerformAction(target, action as CFString)
            if answer != .success { logger.notice("\(action, privacy: .public) answered \(answer.rawValue)") }
        }
    }

    /// Closes an open section, or an open menu, as the person would.
    func close(_ element: UIElement) async -> Bool {
        guard let target = self.element(element.handle), !element.closed else { return false }
        switch element.kind {
        case .disclosure:
            guard AXUIElementPerformAction(target, kAXPressAction as CFString) == .success else { return false }
            try? await Task.sleep(for: .milliseconds(150))
            return Self.expanded(target) == false
        case .popUp, .menuButton, .menu:
            let menus = ((Self.value(target, kAXChildrenAttribute) as? [AXUIElement]) ?? [])
                .filter { (Self.value($0, kAXRoleAttribute) as? String) == "AXMenu" }
            // A pop-up's panel (`SearchablePicker`) closes as it opened.
            if menus.isEmpty { return AXUIElementPerformAction(target, kAXPressAction as CFString) == .success }
            return menus.contains { AXUIElementPerformAction($0, kAXCancelAction as CFString) == .success }
        default:
            return false
        }
    }

    /// Whether a disclosure is open: by `AXExpanded`, or by its 0-or-1 state.
    private static func expanded(_ element: AXUIElement) -> Bool? {
        if let expanded = value(element, kAXExpandedAttribute) as? Bool { return expanded }
        return (value(element, kAXValueAttribute) as? NSNumber).map { $0.intValue != 0 }
    }

    /// Pages tried, at most, in one scroll area.
    static let maxPages = 30

    /// Whether `frame` shows in `area`: wholly, or — along a side on which it
    /// is the larger — in part.
    static func shows(_ frame: CGRect, in area: CGRect) -> Bool {
        showsDown(frame, in: area) && showsAcross(frame, in: area)
    }

    private static func showsDown(_ frame: CGRect, in area: CGRect) -> Bool {
        frame.height < area.height
            ? frame.minY >= area.minY - 1 && frame.maxY <= area.maxY + 1
            : frame.minY < area.maxY && frame.maxY > area.minY
    }

    private static func showsAcross(_ frame: CGRect, in area: CGRect) -> Bool {
        frame.width < area.width
            ? frame.minX >= area.minX - 1 && frame.maxX <= area.maxX + 1
            : frame.minX < area.maxX && frame.maxX > area.minX
    }

    /// The accessibility action that pages `area` towards `frame`: down or up
    /// first, then across.
    static func page(towards frame: CGRect, in area: CGRect) -> String {
        if !showsDown(frame, in: area) { return frame.minY < area.minY ? "AXScrollUpByPage" : "AXScrollDownByPage" }
        return frame.minX < area.minX ? "AXScrollLeftByPage" : "AXScrollRightByPage"
    }

    private static func readFrame(_ element: AXUIElement) -> CGRect? {
        let frame = frame(of: element)
        return frame.width > 0 || frame.height > 0 ? frame : nil
    }

    /// The scroll view behind a scroll area whose frame on screen is `frame`
    /// (accessibility coordinates, top-left origin): the one that overlaps
    /// it most. Not the same frame: a form under a toolbar scrolls beneath
    /// it, and its area starts below.
    private static func scrollView(at frame: CGRect) -> NSScrollView? {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        func onScreen(_ view: NSView) -> CGRect? {
            guard let window = view.window else { return nil }
            let cocoa = window.convertToScreen(view.convert(view.bounds, to: nil))
            return CGRect(x: cocoa.minX, y: top - cocoa.maxY, width: cocoa.width, height: cocoa.height)
        }
        func scrollViews(in view: NSView) -> [NSScrollView] {
            ((view as? NSScrollView).map { [$0] } ?? []) + view.subviews.flatMap(scrollViews)
        }
        func overlap(_ a: CGRect) -> CGFloat {
            let common = a.intersection(frame)
            guard !common.isNull else { return 0 }
            let shared = common.width * common.height
            return shared / (a.width * a.height + frame.width * frame.height - shared)
        }
        let all = NSApp.windows.filter(\.isVisible).compactMap(\.contentView).flatMap(scrollViews)
        let scored = all.compactMap { view in onScreen(view).map { (view: view, score: overlap($0)) } }
        return scored.filter { $0.score > 0.5 }.max { $0.score < $1.score }?.view
    }

    /// Scrolls `scrollView` so `rect` (accessibility coordinates) shows,
    /// with a little room round it.
    private static func reveal(_ rect: CGRect, in scrollView: NSScrollView) {
        guard let window = scrollView.window, let document = scrollView.documentView else { return }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let cocoa = CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
        let inDocument = document.convert(window.convertFromScreen(cocoa), from: nil)
        document.scrollToVisible(inDocument.insetBy(dx: -8, dy: -8))
    }
}
#endif

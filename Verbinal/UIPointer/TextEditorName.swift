// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

#if os(macOS)
import AppKit

/// Names the text view behind a SwiftUI `TextEditor`. On macOS, SwiftUI
/// keeps a `TextEditor`'s accessibility label and identifier off the
/// `NSTextView` it draws with, so VoiceOver says only "text entry area" and
/// an assistant has nothing to call it by (plan 27). The probe sits behind
/// the editor, the same size, and names the text view whose scroll view
/// covers it.
private struct TextViewNamer: NSViewRepresentable {
    let label: String
    let identifier: String?

    final class Probe: NSView {
        var label = ""
        var pointableID: String?
        private weak var named: NSTextView?
        /// The identifier given to `named`, to take back when the editor has none.
        private var given: String?
        private var pending = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            nameSoon()
        }

        override func layout() {
            super.layout()
            nameSoon()
        }

        /// Once for however many layouts ask in one turn of the run loop.
        func nameSoon() {
            guard !pending else { return }
            pending = true
            DispatchQueue.main.async { [weak self] in
                self?.pending = false
                self?.name()
            }
        }

        private func name() {
            guard let root = window?.contentView else { return }
            let mine = convert(bounds, to: nil)
            guard mine.width > 0, mine.height > 0 else { return }
            let kept = named.flatMap { $0.window === window && Self.covers($0, mine) ? $0 : nil }
            var all: [NSTextView] = []
            if kept == nil { Self.collect(root, into: &all) }
            let textView = kept ?? all.map { (view: $0, shared: Self.overlap($0, mine)) }.max { $0.shared < $1.shared }?.view
            guard let textView, Self.covers(textView, mine) else { return }
            named = textView
            if textView.accessibilityLabel() != label { textView.setAccessibilityLabel(label) }
            if let pointableID {
                if textView.accessibilityIdentifier() != pointableID { textView.setAccessibilityIdentifier(pointableID) }
            } else if let given, textView.accessibilityIdentifier() == given {
                textView.setAccessibilityIdentifier("")
            }
            given = pointableID
        }

        private static func collect(_ view: NSView, into found: inout [NSTextView]) {
            guard !view.isHidden else { return }
            if let textView = view as? NSTextView { return found.append(textView) }
            for subview in view.subviews { collect(subview, into: &found) }
        }

        /// The text view's scroll view, in its window.
        private static func shownFrame(_ textView: NSTextView) -> CGRect {
            let shown = textView.enclosingScrollView ?? textView
            return shown.convert(shown.bounds, to: nil)
        }

        /// How much of the probe the text view's scroll view covers.
        private static func overlap(_ textView: NSTextView, _ frame: CGRect) -> CGFloat {
            let common = shownFrame(textView).intersection(frame)
            return common.isNull ? 0 : common.width * common.height
        }

        /// Most of the probe, and most of the text view: the editor itself,
        /// not a neighbour that touches it.
        private static func covers(_ textView: NSTextView, _ frame: CGRect) -> Bool {
            let its = shownFrame(textView)
            let common = overlap(textView, frame)
            return common > 0.6 * frame.width * frame.height && common > 0.6 * its.width * its.height
        }
    }

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        update(probe)
        return probe
    }

    func updateNSView(_ probe: Probe, context: Context) {
        update(probe)
        probe.nameSoon()
    }

    private func update(_ probe: Probe) {
        probe.label = label
        probe.pointableID = identifier
    }
}
#endif

extension View {
    /// Names a `TextEditor` for VoiceOver and for an assistant — `label` is
    /// the caption a person reads for it, `pointable` its hand-tagged id.
    /// Put it straight after the `TextEditor`, before padding, so the two
    /// are the same size.
    func textEditorName(_ label: String, pointable: String? = nil) -> some View {
        #if os(macOS)
        background(TextViewNamer(label: label, identifier: pointable.map { PointableID.encode($0) })
            .accessibilityHidden(true))
        #else
        accessibilityLabel(Text(label))
            .accessibilityIdentifier(pointable.map { PointableID.encode($0) } ?? "")
        #endif
    }
}

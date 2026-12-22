// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

#if os(macOS)
import AppKit

extension PythonHighlighter {
    static let editorFont = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)

    /// Give `text` the editor's font and the colours of its Python tokens.
    static func highlight(_ text: NSMutableAttributedString) {
        let fullRange = NSRange(location: 0, length: text.length)
        text.addAttribute(.font, value: editorFont, range: fullRange)
        text.addAttribute(.foregroundColor, value: NSColor.labelColor, range: fullRange)
        for token in tokens(in: text.string) where NSMaxRange(token.range) <= fullRange.length {
            text.addAttribute(.foregroundColor, value: token.kind.color, range: token.range)
        }
    }
}

/// NSTextView wrapper with Python syntax highlighting.
struct PythonTextEditor: NSViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        guard let tv = scrollView.documentView as? NSTextView else { return scrollView }

        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.isRichText = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.textContainerInset = NSSize(width: 4, height: 2)
        tv.font = PythonHighlighter.editorFont
        tv.backgroundColor = .clear

        tv.delegate = context.coordinator
        tv.string = text
        context.coordinator.applyHighlighting(to: tv)

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = scrollView.documentView as? NSTextView else { return }
        if tv.string != text {
            let selection = tv.selectedRanges
            tv.string = text
            context.coordinator.applyHighlighting(to: tv)
            tv.selectedRanges = Self.clamped(selection, to: (text as NSString).length)
        }
    }

    /// A selection made in longer text, cut to what is there now.
    static func clamped(_ ranges: [NSValue], to length: Int) -> [NSValue] {
        ranges.map { value in
            let range = value.rangeValue
            let location = min(range.location, length)
            return NSValue(range: NSRange(location: location, length: min(range.length, length - location)))
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        /// Above this, highlighting waits for a pause in typing.
        private static let debounceLength = 5_000

        var parent: PythonTextEditor
        private var isHighlighting = false
        private var deferred: DispatchWorkItem?

        init(_ parent: PythonTextEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView, !isHighlighting else { return }
            parent.text = tv.string
            deferred?.cancel()
            if (tv.string as NSString).length <= Self.debounceLength {
                applyHighlighting(to: tv)
            } else {
                let work = DispatchWorkItem { [weak self, weak tv] in
                    if let tv { self?.applyHighlighting(to: tv) }
                }
                deferred = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
            }
        }

        func applyHighlighting(to tv: NSTextView) {
            // Changing attributes under an input method's composition breaks it.
            guard let storage = tv.textStorage, !isHighlighting, !tv.hasMarkedText() else { return }
            isHighlighting = true
            defer { isHighlighting = false }

            storage.beginEditing()
            PythonHighlighter.highlight(storage)
            storage.endEditing()
        }
    }
}
#endif

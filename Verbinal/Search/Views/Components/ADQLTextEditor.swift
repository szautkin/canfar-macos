// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

#if os(macOS)
/// A plain-text editor that disables smart quotes, smart dashes, autocorrect,
/// and spell checking — suitable for editing ADQL/SQL code. Underlines the
/// checker's problems and selects one on request.
struct ADQLTextEditor: NSViewRepresentable {
    @Binding var text: String
    /// Character ranges to underline in red.
    var problems: [Range<Int>] = []
    /// Set to select and reveal that range; cleared once done.
    var select: Binding<Range<Int>?> = .constant(nil)

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        // Named for VoiceOver and for an assistant (plan 27).
        textView.setAccessibilityLabel(String(localized: "ADQL query"))

        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false

        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.isRichText = false
        textView.usesFindBar = true
        textView.textContainerInset = NSSize(width: 4, height: 4)

        textView.delegate = context.coordinator
        textView.string = text

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text {
            Self.replace(with: text, in: textView)
        }
        // Underlined again only when the text or the problems changed.
        let marked = context.coordinator.underlined
        if marked?.text != textView.string || marked?.problems != problems, let layout = textView.layoutManager {
            context.coordinator.underlined = (textView.string, problems)
            let whole = NSRange(location: 0, length: (textView.string as NSString).length)
            layout.removeTemporaryAttribute(.underlineStyle, forCharacterRange: whole)
            layout.removeTemporaryAttribute(.underlineColor, forCharacterRange: whole)
            for range in problems.compactMap({ Self.nsRange($0, in: textView.string) }) {
                layout.addTemporaryAttributes(
                    [.underlineStyle: NSUnderlineStyle.thick.rawValue, .underlineColor: NSColor.systemRed],
                    forCharacterRange: range)
            }
        }
        if let wanted = select.wrappedValue {
            if let range = Self.nsRange(wanted, in: textView.string) {
                textView.window?.makeFirstResponder(textView)
                textView.setSelectedRange(range)
                textView.scrollRangeToVisible(range)
            }
            // Cleared even when the text no longer reaches it, or it would be asked again.
            DispatchQueue.main.async { select.wrappedValue = nil }
        }
    }

    /// The text replaced from outside, the selection kept within it: a range
    /// past the end raises.
    static func replace(with text: String, in textView: NSTextView) {
        let selection = textView.selectedRange()
        textView.string = text
        let length = (textView.string as NSString).length
        let location = min(selection.location, length)
        textView.setSelectedRange(NSRange(location: location, length: min(selection.length, length - location)))
    }

    /// Character offsets as the UTF-16 range AppKit uses.
    static func nsRange(_ range: Range<Int>, in text: String) -> NSRange? {
        guard range.lowerBound >= 0,
              let lower = text.index(text.startIndex, offsetBy: range.lowerBound, limitedBy: text.endIndex),
              let upper = text.index(text.startIndex, offsetBy: range.upperBound, limitedBy: text.endIndex)
        else { return nil }
        return NSRange(lower..<upper, in: text)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ADQLTextEditor
        var underlined: (text: String, problems: [Range<Int>])?

        init(_ parent: ADQLTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
        }
    }
}
#else
/// iOS fallback — standard TextEditor with autocorrect disabled. Problems
/// are listed under it rather than underlined.
struct ADQLTextEditor: View {
    @Binding var text: String
    var problems: [Range<Int>] = []
    var select: Binding<Range<Int>?> = .constant(nil)

    var body: some View {
        TextEditor(text: $text)
            .font(.system(.caption, design: .monospaced))
            .scrollContentBackground(.hidden)
            .disableAutocorrection(true)
            .accessibilityLabel(Text("ADQL query"))
    }
}
#endif

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// Remote Compute's code box keeps quotes as typed: `print("Hello")` ran as
/// `print(“Hello”)`, a syntax error on the session.
@MainActor
final class CodeEditorOnScreenTests: XCTestCase {
    private final class Box { var code = "" }

    private let typed = #"print("Hello", 'world') -- done"#

    /// Types `text`, then runs the Mac's text checking over it, as it does
    /// while a person types: smart quotes and dashes, text replacement. A
    /// test host's key presses alone never reach it. The spell checker is
    /// reached first without waiting on it: the first check made waiting,
    /// from the main thread, waited on the checker's own lower-priority
    /// thread, and the run warned of the priority inversion.
    private func type(_ text: String, into textView: NSTextView) async throws {
        // Bounded: a checker that never answers must not hold the run.
        let answered = Locked(false)
        NSSpellChecker.shared.requestChecking(of: text, range: NSRange(location: 0, length: (text as NSString).length),
                                              types: textView.enabledTextCheckingTypes, options: nil,
                                              inSpellDocumentWithTag: textView.spellCheckerDocumentTag) { _, _, _, _ in
            answered.set(true)
        }
        try await eventually("the spell checker answers") { answered.value }
        textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        textView.checkTextInDocument(nil)
    }

    func testQuotesAndDashesStayAsTyped() async throws {
        let box = Box()
        let code = Binding(get: { box.code }, set: { box.code = $0 })
        let host = NSHostingView(rootView: CodeEditor(text: code, label: "Code to run", pointable: "compute.snippet"))
        host.sizingOptions = [.minSize]
        let window = show(host, width: 460, height: 240)
        window.layoutIfNeeded()

        let textView = try XCTUnwrap(Self.textView(in: try XCTUnwrap(window.contentView)))
        XCTAssertEqual(textView.accessibilityLabel(), "Code to run")
        XCTAssertEqual(textView.accessibilityIdentifier(), PointableID.encode("compute.snippet"))
        window.makeFirstResponder(textView)
        try await type(typed, into: textView)
        XCTAssertEqual(textView.string, typed)
        XCTAssertEqual(box.code, typed, "what is typed is what runs")
    }

    /// The test types the way a person does: a text view with smart quotes
    /// on curls them.
    func testATextViewWithSmartQuotesCurlsThem() async throws {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        textView.isAutomaticQuoteSubstitutionEnabled = true
        textView.isAutomaticDashSubstitutionEnabled = true
        let window = show(textView, width: 400, height: 200)
        window.makeFirstResponder(textView)
        try await type(typed, into: textView)
        XCTAssertNotEqual(textView.string, typed)
        XCTAssertTrue(textView.string.contains("“"), textView.string)
    }

    /// Fix Characters goes in as one edit: ⌘Z brings the pasted code back.
    func testTextSetFromOutsideIsOneUndo() throws {
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        textView.allowsUndo = true
        let window = show(textView, width: 400, height: 200)
        window.makeFirstResponder(textView)
        // One undo group each, as the paste and the click are two events.
        let undo = try XCTUnwrap(textView.undoManager)
        undo.groupsByEvent = false
        let pasted = "print(“Hello world”)"
        undo.beginUndoGrouping()
        textView.insertText(pasted, replacementRange: NSRange(location: NSNotFound, length: 0))
        undo.endUndoGrouping()

        undo.beginUndoGrouping()
        CodeEditor.replaceAll(in: textView, with: PastedCode.fixed(pasted))
        undo.endUndoGrouping()
        XCTAssertEqual(textView.string, #"print("Hello world")"#)
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 20, length: 0), "the caret stays inside the text")
        undo.undo()
        XCTAssertEqual(textView.string, pasted)
    }

    /// `view` in a window on screen, closed when the test ends.
    private func show(_ view: NSView, width: CGFloat, height: CGFloat) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 140, y: 140, width: width, height: height),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        addTeardownBlock { @MainActor in
            window.contentView = nil
            window.close()
        }
        return window
    }

    private static func textView(in view: NSView) -> NSTextView? {
        if let textView = view as? NSTextView { return textView }
        return view.subviews.lazy.compactMap(textView).first
    }
}

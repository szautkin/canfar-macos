// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// The login's password field shows and hides what was typed: hidden, it is
/// a secure field; shown, the same text in plain view.
@MainActor
final class PasswordFieldTests: XCTestCase {

    private struct Host: View {
        @State var password = "s3cret"
        @FocusState var focus: Int?
        let revealed: Bool
        var body: some View {
            PasswordField("Password", text: $password, focus: $focus, field: 1, revealed: revealed)
                .frame(width: 260)
        }
    }

    /// The field hosted in a window; `body` reads the window's text fields.
    private func hosted(revealed: Bool, _ body: (NSWindow, () -> [NSTextField]) async throws -> Void) async throws {
        let window = NSWindow(contentRect: NSRect(x: 120, y: 120, width: 300, height: 60),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: Host(revealed: revealed))
        host.sizingOptions = [.minSize]
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { ShownWindow.close(window) }
        func all(_ view: NSView) -> [NSTextField] {
            if let field = view as? NSTextField { return [field] }
            return view.subviews.flatMap(all)
        }
        let fields = { window.contentView.map(all)?.filter(\.isEditable) ?? [] }
        try await eventually("the field") { !fields().isEmpty }
        try await body(window, fields)
    }

    /// The editable text fields AppKit draws for the field.
    private func fields(revealed: Bool) async throws -> [NSTextField] {
        var shown: [NSTextField] = []
        try await hosted(revealed: revealed) { _, fields in shown = fields() }
        return shown
    }

    /// The eye, clicked: the field swaps for its twin and keeps what was typed.
    func testTheEyeShowsAndHidesWhatWasTyped() async throws {
        try await AXReadable.require()   // a click needs an unlocked screen
        try await hosted(revealed: false) { window, fields in
            // The button ends the 260-point row, centred in the window.
            let eye = NSPoint(x: 271, y: 30)
            @MainActor func click() throws {
                let events = try [NSEvent.EventType.leftMouseDown, .leftMouseUp].map { type in
                    try XCTUnwrap(NSEvent.mouseEvent(
                        with: type, location: eye, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                }
                // The release queued first: a button tracking the mouse finds it.
                NSApp.postEvent(events[1], atStart: false)
                window.sendEvent(events[0])
            }
            try click()
            try await eventually("the plain field") { fields().first.map { !($0 is NSSecureTextField) } ?? false }
            XCTAssertEqual(fields().map(\.stringValue), ["s3cret"])
            try click()
            try await eventually("the secure field again") { fields().first is NSSecureTextField }
            XCTAssertEqual(fields().map(\.stringValue), ["s3cret"])
        }
    }

    func testHiddenItIsASecureField() async throws {
        let shown = try await fields(revealed: false)
        XCTAssertEqual(shown.count, 1)
        XCTAssertTrue(shown.first is NSSecureTextField, "\(shown)")
        XCTAssertEqual(shown.first?.stringValue, "s3cret")
    }

    func testShownItIsThePlainText() async throws {
        let shown = try await fields(revealed: true)
        XCTAssertEqual(shown.count, 1)
        XCTAssertFalse(shown.first is NSSecureTextField, "\(shown)")
        XCTAssertEqual(shown.first?.stringValue, "s3cret")
    }
}

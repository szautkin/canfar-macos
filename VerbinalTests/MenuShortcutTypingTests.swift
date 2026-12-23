// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import AppKit
import Carbon
@testable import Verbinal

/// Help ▸ Verbinal Help (⌘?) only beeped for the person (QA 83, 83-H-6).
/// Typed as a keyboard types it — the key and the ⇧ this Mac's layout needs
/// for "?" — and sent the way the app receives a key, it reaches Verbinal
/// Help: what beeped is still to be seen. (Asking the menu directly matches
/// nothing; the app's own key path allows for the ⇧.)
@MainActor
final class MenuShortcutTypingTests: XCTestCase {

    /// The pressed item, its action swapped in for the test.
    private final class Probe: NSObject {
        var pressed: [String] = []
        @objc func press(_ sender: NSMenuItem) { pressed.append(sender.title) }
    }

    /// The main menu's `title`, once the scene has built it with `item`.
    private func menu(_ title: String, holding item: String) async throws -> NSMenu {
        func built() -> NSMenu? {
            let menu = NSApp.mainMenu?.items.first { $0.title == title }?.submenu
            return menu?.items.contains { $0.title == item } == true ? menu : nil
        }
        try await eventually("\(title) ▸ \(item)") { built() != nil }
        return try XCTUnwrap(built())
    }

    func testHelpIsReachedByTheKeysThatTypeCommandQuestionMark() async throws {
        try await AXReadable.require()   // a key window, on an unlocked screen
        let help = try await menu("Help", holding: "Verbinal Help")
        let item = try XCTUnwrap(help.items.first { $0.title == "Verbinal Help" })
        XCTAssertEqual(item.keyEquivalent, "?")
        XCTAssertEqual(item.keyEquivalentModifierMask, .command, "shown as ⌘?")
        let key = try XCTUnwrap(KeyTyping.key(typing: "?"), "this layout types “?”")

        let probe = Probe()
        let (target, action) = (item.target, item.action)
        item.target = probe
        item.action = #selector(Probe.press(_:))
        defer { item.target = target; item.action = action }
        let window = NSWindow(contentRect: NSRect(x: 120, y: 120, width: 320, height: 200), styleMask: [.titled, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        defer { ShownWindow.close(window) }
        NSApp.activate(ignoringOtherApps: true)
        let end = ContinuousClock.now + .seconds(5)
        while !NSApp.isActive, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(25)) }
        // macOS may keep another app in front while the person works in it.
        guard NSApp.isActive else { throw XCTSkip("the test host could not come to the front") }

        let cg = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: key.code, keyDown: true))
        cg.flags = key.shift ? [.maskCommand, .maskShift] : .maskCommand
        let typed = try XCTUnwrap(NSEvent(cgEvent: cg))
        XCTAssertEqual(typed.charactersIgnoringModifiers, "?")
        let event = try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: typed.modifierFlags, timestamp: typed.timestamp,
            windowNumber: window.windowNumber, context: nil, characters: typed.characters ?? "",
            charactersIgnoringModifiers: typed.charactersIgnoringModifiers ?? "", isARepeat: false, keyCode: key.code))
        NSApp.sendEvent(event)
        try await eventually("the menu item to be pressed") { !probe.pressed.isEmpty }
        XCTAssertEqual(probe.pressed, ["Verbinal Help"], "⌘? as typed reaches it")
    }

    /// Plan 84 D3: ⌘8 is Remote Analysis's — Go's numbers are screens, and
    /// Image Discovery is a sheet in Portal.
    func testCommandEightIsRemoteAnalysis() async throws {
        let go = try await menu("Go", holding: "Remote Analysis")
        let analysis = try XCTUnwrap(go.items.first { $0.title == "Remote Analysis" })
        XCTAssertEqual(analysis.keyEquivalent, "8")
        XCTAssertEqual(analysis.keyEquivalentModifierMask, .command)
        let discovery = try XCTUnwrap(go.items.first { $0.title == "Image Discovery…" })
        XCTAssertEqual(discovery.keyEquivalent, "", "a sheet, reached from Portal and this menu")
    }

    /// The manual, in the language Verbinal shows (the person: not GitHub).
    func testHelpIsTheManualInVerbinalsLanguage() {
        XCTAssertEqual(AppLinks.help(language: "fr").absoluteString, "https://docs.verbinal.com/fr/00-contents/")
        XCTAssertEqual(AppLinks.help(language: "fr-CA").absoluteString, "https://docs.verbinal.com/fr/00-contents/")
        XCTAssertEqual(AppLinks.help(language: "en").absoluteString, "https://docs.verbinal.com/en/00-contents/")
        XCTAssertEqual(AppLinks.help(language: nil).absoluteString, "https://docs.verbinal.com/en/00-contents/")
    }
}

/// The key and ⇧ that type a character on this Mac's keyboard layout.
enum KeyTyping {
    struct Key { let code: CGKeyCode; let shift: Bool }

    static func key(typing character: String) -> Key? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        for shift in [false, true] {
            for code in CGKeyCode(0)..<CGKeyCode(128) where typed(layout, code, shift: shift) == character {
                return Key(code: code, shift: shift)
            }
        }
        return nil
    }

    private static func typed(_ layout: UnsafePointer<UCKeyboardLayout>, _ code: CGKeyCode, shift: Bool) -> String {
        var dead: UInt32 = 0
        var length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let modifiers = shift ? UInt32(shiftKey >> 8) & 0xFF : 0
        UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), modifiers, UInt32(LMGetKbdType()),
                       OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &length, &chars)
        return String(utf16CodeUnits: chars, count: length)
    }
}

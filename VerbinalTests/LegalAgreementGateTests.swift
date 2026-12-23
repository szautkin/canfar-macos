// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import ApplicationServices
import SwiftUI
import XCTest
@testable import Verbinal

/// The Terms of Use gate itself, shown for real over the app with the Terms
/// not yet accepted (2026-11-11, the person: only the service was tested).
/// Its contract: Accept waits for the agree toggle; Accept lifts the gate and
/// keeps the version; nothing else leaves it but Quit; and the terms scroll
/// inside it, with the agree row and Accept in sight, in the smallest window
/// Verbinal opens and a common one.
@MainActor
final class LegalAgreementGateTests: XCTestCase {
    private let doc = LegalText.document(for: Locale(identifier: "en"))
    private let sizes = [CGSize(width: 900, height: 420), CGSize(width: 1162, height: 878)]

    func testAcceptWaitsForTheToggleThenLiftsTheGateAndKeepsTheVersion() async throws {
        try await AXReadable.require()
        let (legal, defaults) = TermsForTests.service(accepted: false, removedAfter: self)
        let gate = try await Shown(legal, store: defaults, size: sizes[1], doc: doc)
        defer { gate.close() }

        let accept = try XCTUnwrap(gate.read().control(doc.agreeButton), "the gate shows Accept")
        XCTAssertFalse(accept.enabled, "Accept waits for the agree toggle")

        XCTAssertTrue(gate.press(doc.agreeToggle, role: kAXCheckBoxRole), "the agree toggle is there to press")
        let agreed = try await gate.until { $0.control(self.doc.agreeButton)?.enabled == true }
        XCTAssertEqual(agreed?.control(doc.agreeButton)?.enabled, true, "agreed, Accept can be pressed")
        XCTAssertFalse(legal.hasAcceptedCurrent, "agreeing alone accepts nothing")

        XCTAssertTrue(gate.press(doc.agreeButton, role: kAXButtonRole), "Accept is there to press")
        let lifted = try await gate.until { $0.control(self.doc.agreeButton) == nil }
        XCTAssertNotNil(lifted, "the gate is gone once accepted")
        XCTAssertTrue(legal.hasAcceptedCurrent)
        XCTAssertEqual(defaults.integer(forKey: "legal.acceptedTermsVersion"), LegalAgreementService.currentVersion,
                       "the version accepted is kept")
        XCTAssertTrue(LegalAgreementService(defaults: defaults).hasAcceptedCurrent, "the next launch does not ask again")
    }

    func testOnlyAcceptOrQuitLeavesTheGateAndTheAppBeneathCannotBeReached() async throws {
        try await AXReadable.require()
        let (legal, defaults) = TermsForTests.service(accepted: false, removedAfter: self)
        let gate = try await Shown(legal, store: defaults, size: sizes[1], doc: doc)
        defer { gate.close() }
        let read = gate.read()
        for name in [doc.agreeToggle, doc.quitButton, doc.agreeButton] {
            XCTAssertNotNil(read.control(name), "the gate shows \(name)")
        }
        let others = read.controls.filter { control in
            ![doc.agreeToggle, doc.quitButton, doc.agreeButton].contains { Shown.Read.names(control, $0) }
        }
        XCTAssertEqual(others.map(\.id), [], "nothing of the app beneath the gate can be reached")
        let controls = read.controls
        for leave in ["Close", "Done", "Cancel", "Back", "Go back"] {
            XCTAssertNil(controls.first { $0.name == leave }, "no way out but Accept or Quit: \(leave)")
        }
    }

    func testTheTermsScrollInsideWithTheAgreeRowAndAcceptInSight() async throws {
        try await AXReadable.require()
        for size in sizes {
            let (legal, defaults) = TermsForTests.service(accepted: false, removedAfter: self)
            let gate = try await Shown(legal, store: defaults, size: size, doc: doc)
            let read = gate.read()
            gate.close()
            let place = "\(Int(size.width)) × \(Int(size.height))"
            for name in [doc.agreeToggle, doc.quitButton, doc.agreeButton] {
                let control = try XCTUnwrap(read.control(name), "\(place): \(name) is shown")
                XCTAssertEqual(control.visible.size, control.frame.size, "\(place): \(name) is cut off or scrolled away: \(control.frame)")
                XCTAssertLessThanOrEqual(control.frame.maxY, size.height, "\(place): \(name) is below the window")
            }
            let last = try XCTUnwrap(doc.sections.last?.heading)
            XCTAssertTrue(read.outOfSight.contains { $0.name == last }, "\(place): the terms scroll inside the gate, their end out of sight")
        }
    }

    /// The same, without the accessibility service, as a screen locked or a
    /// runner without one leaves it: offered the window, the gate takes no
    /// more than it. (Its ideal height, `fittingSize`, is its 760-point cap
    /// whatever the window: not what it takes.)
    func testTheGateFitsTheSmallestWindow() {
        for size in sizes {
            let (legal, _) = TermsForTests.service(accepted: false, removedAfter: self)
            let gate = LegalAgreementGate(service: legal).environment(\.locale, Locale(identifier: "en"))
            let taken = NSHostingController(rootView: gate).sizeThatFits(in: size)
            XCTAssertLessThanOrEqual(taken.height, size.height, "\(Int(size.width)) × \(Int(size.height)): taller than the window")
            XCTAssertLessThanOrEqual(taken.width, size.width, "\(Int(size.width)) × \(Int(size.height)): wider than the window")
        }
    }
}

/// `ContentView` with the gate up, in a real window of its own, read as an
/// assistant reads it, and pressed as a click would — which the app's own
/// pointer never does: only these tests press.
@MainActor
private final class Shown {
    let window: NSWindow
    let title = "Terms gate \(UUID().uuidString)"
    let source: AXElementSource

    init(_ legal: LegalAgreementService, store: UserDefaults, size: CGSize, doc: LegalText.Document) async throws {
        let state = AppState()
        window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: size.width, height: size.height), styleMask: [.titled],
                          backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        // The Welcome card seen, so that what Accept leaves is the app, not the card.
        store.set(WelcomePreferences.currentVersion, forKey: WelcomePreferences.seenVersionKey)
        window.contentView = NSHostingView(rootView: ContentView(legal: legal).defaultAppStorage(store).uiWindowPlace(.main)
            .environment(state).environment(\.locale, Locale(identifier: "en")))
        window.orderFrontRegardless()
        source = AXElementSource(screenName: { state.screenName(of: $0, parentScreen: $1, title: $2) })
        do {
            await source.ready()
            // Up, and no longer changing: what the app beneath would offer has had time to show.
            var last: [String]?
            try await eventually("the gate's controls, read the same twice") {
                let read = self.read()
                let now = read.controls.map { "\($0.id) \($0.frame)" }
                defer { last = now }
                return now == last && [doc.agreeToggle, doc.quitButton, doc.agreeButton].allSatisfy { read.control($0) != nil }
            }
        } catch {
            close()
            throw error
        }
    }

    func close() {
        window.contentView = nil
        window.close()
    }

    /// What this window shows.
    func read() -> Read {
        let snapshot = source.snapshot()
        guard let mine = snapshot.windows.first(where: { $0.number == window.windowNumber }) else {
            return Read(controls: [], outOfSight: [])
        }
        return Read(controls: snapshot.elements(in: mine.index).filter(\.kind.isControl), outOfSight: snapshot.outOfSight(in: mine.index))
    }

    /// The window read again until `holds`, for three seconds at most.
    func until(_ holds: @escaping (Read) -> Bool) async throws -> Read? {
        for _ in 0..<30 {
            let now = read()
            if holds(now) { return now }
            try await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    /// Presses the control of `role` named `name` in this window.
    func press(_ name: String, role: String) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement],
              let mine = windows.first(where: { Self.string($0, kAXTitleAttribute) == title }),
              let target = Self.find(in: mine, role: role, name: name) else { return false }
        return AXUIElementPerformAction(target, kAXPressAction as CFString) == .success
    }

    private static func find(in element: AXUIElement, role: String, name: String, depth: Int = 0) -> AXUIElement? {
        if string(element, kAXRoleAttribute) == role,
           [kAXTitleAttribute, kAXDescriptionAttribute].contains(where: { string(element, $0) == name }) { return element }
        var value: CFTypeRef?
        guard depth < 40, AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success,
              let children = value as? [AXUIElement] else { return nil }
        for child in children {
            if let found = find(in: child, role: role, name: name, depth: depth + 1) { return found }
        }
        return nil
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    struct Read {
        let controls: [UIElement]
        let outOfSight: [UIElement]

        func control(_ name: String) -> UIElement? { controls.first { Self.names($0, name) } }

        /// Whether `element` is named `name`: a long name is read cut short,
        /// ending in "…", as an assistant reads it.
        static func names(_ element: UIElement, _ name: String) -> Bool {
            guard let said = element.name else { return false }
            return said == name || (said.hasSuffix("…") && name.hasPrefix(said.dropLast()))
        }
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// Plan 27 A: the app reads its own windows through the accessibility API —
/// every control, by what it says, and never what is typed.
@MainActor
final class AXElementSourceTests: XCTestCase {

    private struct Sample: View {
        @State private var on = true
        @State private var typed = "typed-secret-words"
        @State private var open = false
        @State private var code = "print(1)"
        var body: some View {
            VStack(alignment: .leading) {
                Button("Run Search") {}
                Button { } label: { Image(systemName: "trash") }.help("Delete the file")
                Toggle("Auto-apply", isOn: $on)
                HStack { Text("Target"); TextField("", text: $typed) }
                SecureField("Password", text: $typed)
                DisclosureGroup("Advanced", isExpanded: $open) { Button("Inside") {} }
                Button("Tagged") {}.pointable("sample.tagged")
                List { ForEach(0..<40) { Text("Row \($0)") } }.frame(height: 100)
                TextEditor(text: $code)
                    .textEditorName("Code to run", pointable: "sample.code")
                    .frame(height: 60)
            }
            .padding()
            .uiWindowPlace(.main)
        }
    }

    private var window: NSWindow?

    override func tearDown() async throws {
        window.map(ShownWindow.close)
        window = nil
    }

    /// A long list beside what else shows — the Image Content Discovery
    /// sheet's two thousand filters beside its images.
    private struct LongListBeside: View {
        var body: some View {
            HStack {
                List { ForEach(0..<3_000) { Toggle("Package \($0)", isOn: .constant(false)) } }
                    .frame(width: 200)
                VStack {
                    Text("Images")
                    Button("Use This Image") {}
                }
            }
            .uiWindowPlace(.main)
        }
    }

    /// The sample, on screen and read.
    private func show() async throws -> (UISnapshot, [UIElement]) {
        try await show(Sample())
    }

    private func show(_ root: some View, maxNodes: Int = AXElementSource.maxNodes,
                      readTime: Duration = AXElementSource.readTime) async throws -> (UISnapshot, [UIElement]) {
        try await AXReadable.require()
        let window = ShownWindow.open(root, size: CGSize(width: 480, height: 520))
        self.window = window
        let source = AXElementSource(maxNodes: maxNodes, readTime: readTime,
                                     screenName: { kind, _, _ in kind == .main ? "sample" : "other" })
        // SwiftUI builds its tree on the first ask, a run-loop turn or more later.
        await source.ready()
        return try await ShownWindow.settled(window, by: source)
    }

    func testEveryControlIsATargetByWhatItSays() async throws {
        let (snapshot, elements) = try await show()
        let ref = try XCTUnwrap(snapshot.windows.first { $0.number == window?.windowNumber })
        XCTAssertEqual(ref.kind, .main)
        XCTAssertEqual(ref.screen, "sample")
        func named(_ name: String) -> UIElement? { elements.first { $0.name == name } }
        XCTAssertEqual(named("Run Search")?.kind, .button)
        XCTAssertEqual(named("Trash")?.help, "Delete the file", "an icon is called by its symbol, with its tooltip")
        XCTAssertEqual(named("Auto-apply")?.kind, .toggle)
        XCTAssertEqual(elements.filter { $0.name == "Target" }.map(\.kind), [.text, .textField],
                       "a field called by the caption before it")
        XCTAssertEqual(named("Password")?.kind, .secureField)
        XCTAssertEqual(named("Advanced")?.closed, true)
        XCTAssertNil(named("Inside"), "nothing behind a closed section")
        XCTAssertEqual(named("Tagged")?.id, "sample.tagged")
        XCTAssertEqual(named("Tagged")?.stable, true)
        XCTAssertEqual(named("Code to run")?.id, "sample.code", "a TextEditor named past SwiftUI, on its text view")
        XCTAssertFalse(elements.contains { $0.name?.contains("typed-secret-words") == true }, "what is typed is never read")
        XCTAssertFalse(elements.contains { $0.kind == .button && $0.name == nil && $0.frame.width <= 16 },
                       "no window widgets")
    }

    func testRowsOutOfSightAreNotListedAndEverythingIsInItsWindow() async throws {
        let (_, elements) = try await show()
        let rows = elements.filter { $0.kind == .row }
        XCTAssertFalse(rows.isEmpty)
        XCTAssertLessThan(rows.count, 10, "100 pt of a 40-row list")
        let bounds = CGRect(origin: .zero, size: window?.frame.size ?? .zero)
        for element in elements {
            XCTAssertTrue(bounds.contains(element.visible.insetBy(dx: 1, dy: 1)), "\(element.id) at \(element.visible)")
        }
    }

    /// What is in sight is read first: a list's rows out of sight never use
    /// up the read before what shows beside it.
    func testALongListOutOfSightNeverHidesWhatIsInSight() async throws {
        let (snapshot, elements) = try await show(LongListBeside(), maxNodes: 400)
        XCTAssertNotNil(elements.first { $0.name == "Use This Image" }, "beside the list")
        XCTAssertNotNil(elements.first { $0.name == "Package 0" }, "the list's rows in sight")
        XCTAssertFalse(snapshot.outOfSight.isEmpty, "rows out of sight with what was left")
    }

    /// A read stops at its time and says so: with no bound, one read held
    /// every tool for over four minutes (QA 76 A, after navigate_to Storage).
    /// A read in time says nothing of it.
    func testAReadStopsAtItsTimeAndSaysSo() async throws {
        // Time no machine runs out of. A read that took over `slowRead` still
        // says how long, which is not a read that stopped.
        let (whole, elements) = try await show(LongListBeside(), maxNodes: 400, readTime: .seconds(120))
        if let said = whole.slowRead { XCTAssertTrue(said.hasPrefix("Reading the screen took "), said) }
        XCTAssertNotNil(elements.first { $0.name == "Use This Image" })
        window.map(ShownWindow.close)

        let (stopped, few) = try await show(LongListBeside(), readTime: .zero)
        let words = try XCTUnwrap(stopped.slowRead)
        XCTAssertTrue(words.hasPrefix("Reading the screen stopped at its limit of 0 s, after "), words)
        XCTAssertTrue(words.contains("so some targets may be missing"), words)
        XCTAssertNil(few.first { $0.name == "Use This Image" }, "nothing past the limit")
    }

    func testASlowReadNamesItsSlowestElement() {
        XCTAssertEqual(UISnapshot.slowRead(seconds: 3.04, stoppedAt: 3, elements: 812,
                                           slowest: (what: #"AXGroup "storage.list""#, seconds: 1.0, screen: "storage")),
                       #"Reading the screen stopped at its limit of 3 s, after 812 elements, so some targets may be missing; the slowest element to answer, at 1.0 s, was AXGroup "storage.list" on storage."#)
        XCTAssertEqual(UISnapshot.slowRead(seconds: 1.42, stoppedAt: nil, elements: 3_000, slowest: nil),
                       "Reading the screen took 1.4 s, over 3000 elements.")
    }

    /// A sheet's own sheet — Image Content Discovery over the launch form —
    /// is read too, in front of the sheet it hangs from.
    func testASheetOnASheetIsReadInFront() async throws {
        _ = try await show()
        let main = try XCTUnwrap(window)
        func sheet(_ title: String) -> NSWindow {
            let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
                                 styleMask: [.titled], backing: .buffered, defer: false)
            sheet.isReleasedWhenClosed = false
            sheet.contentView = NSHostingView(rootView: Button(title) {}.padding())
            return sheet
        }
        let first = sheet("First Sheet"), second = sheet("Second Sheet")
        // Gone at once, not sliding away under the next test.
        main.beginSheet(first, completionHandler: nil)
        defer {
            main.endSheet(first)
            first.orderOut(nil)
        }
        try await eventually("the first sheet to show") { first.isVisible }
        first.beginSheet(second, completionHandler: nil)
        defer {
            first.endSheet(second)
            second.orderOut(nil)
        }
        try await eventually("the second sheet to show") { second.isVisible }
        let source = AXElementSource(screenName: { kind, parent, _ in kind == .sheet ? "\(parent ?? "window").sheet" : "sample" })
        await source.ready()
        var snapshot = source.snapshot()
        try await eventually("both sheets to be read, the second in front") {
            snapshot = source.snapshot()
            guard let front = snapshot.windows.first, front.number == second.windowNumber else { return false }
            return snapshot.elements(in: front.index).contains { $0.name == "Second Sheet" }
        }
        let front = try XCTUnwrap(snapshot.windows.first)
        XCTAssertEqual(front.screen, "sample.sheet.sheet")
        XCTAssertEqual(snapshot.windows.dropFirst().first?.number, first.windowNumber)
    }

    /// No window read says why: the service not answering (a locked
    /// screen), or no Verbinal window showing (hidden, minimized, another
    /// desktop). Some read, nothing to say.
    func testAReadOfNothingSaysWhy() {
        XCTAssertEqual(UISnapshot.problem(windowsRead: 0, unanswered: true, anyUp: true, anyShowing: true), UISnapshot.unreadable)
        XCTAssertEqual(UISnapshot.problem(windowsRead: 0, unanswered: false, anyUp: true, anyShowing: false), UISnapshot.notShowing)
        XCTAssertEqual(UISnapshot.problem(windowsRead: 0, unanswered: false, anyUp: false, anyShowing: false), UISnapshot.notShowing)
        XCTAssertNil(UISnapshot.problem(windowsRead: 2, unanswered: false, anyUp: true, anyShowing: false))
    }

    /// The person's own window — where they allow a session — is never read.
    func testTheApprovalWindowIsNeverATarget() async throws {
        let approval = NSWindow(contentRect: NSRect(x: 700, y: 120, width: 300, height: 200),
                                styleMask: [.titled], backing: .buffered, defer: false)
        approval.isReleasedWhenClosed = false
        approval.identifier = NSUserInterfaceItemIdentifier(PointableID.Window.sessionApproval.identifier)
        approval.contentView = NSHostingView(rootView: Button("Allow") {}.padding())
        approval.makeKeyAndOrderFront(nil)
        defer { approval.close() }
        let (snapshot, _) = try await show()
        XCTAssertFalse(snapshot.windows.contains { $0.number == approval.windowNumber })
        XCTAssertFalse(snapshot.elements.contains { $0.name == "Allow" })
    }
}

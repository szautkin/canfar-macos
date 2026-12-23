// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import XCTest
@testable import Verbinal

/// Plan 30 T: every sheet, popover, confirmation and alert is known while it
/// is shown, so an assistant can close it by its name; those that need
/// nothing chosen first open by their name.
@MainActor
final class PresentationsTests: XCTestCase {

    /// Shown before a test: the app's own, left as they are.
    private var shownBefore: Set<UUID> = []

    override func setUp() async throws {
        shownBefore = Set(UIPresentations.shared.shown.map(\.id))
    }

    /// What a test left shown does not stand in front of the next one.
    override func tearDown() async throws {
        for left in UIPresentations.shared.shown where !shownBefore.contains(left.id) {
            UIPresentations.shared.close(left)
            UIPresentations.shared.end(left.id)
        }
    }

    /// The guardrail: a presentation without its `.uiPresented` could not be
    /// closed by an assistant — "anything in the app", the person said.
    func testEveryPresentationIsRegistered() throws {
        let presenting = try NSRegularExpression(pattern: #"^\s*\.(sheet|popover|confirmationDialog|alert)\("#, options: .anchorsMatchLines)
        let registering = try NSRegularExpression(pattern: #"^\s*\.uiPresented\("#, options: .anchorsMatchLines)
        // A system file panel runs through UIPresentations' own runModal (plan 30 T2).
        let panels = try NSRegularExpression(pattern: #"\.runModal\(\)"#)
        var missing: [String] = []
        for (file, text) in try appSources() where file.lastPathComponent != "UIPresentations.swift" {
            let range = NSRange(text.startIndex..., in: text)
            let shown = presenting.numberOfMatches(in: text, range: range)
            let named = registering.numberOfMatches(in: text, range: range)
            if shown > named { missing.append("\(file.lastPathComponent): \(shown) presented, \(named) registered") }
            if panels.numberOfMatches(in: text, range: range) > 0 {
                missing.append("\(file.lastPathComponent): a panel run on its own, not through UIPresentations.runModal")
            }
        }
        XCTAssertTrue(missing.isEmpty, "\n" + missing.joined(separator: "\n"))
    }

    /// Plan 30 T2: every sheet, popover and file panel an assistant cannot
    /// open by its name has a control marked as what opens it — or a reason
    /// it has none, which stays true.
    func testEverySheetPopoverAndPanelHasAWayToOpen() throws {
        let texts = try appSources().map(\.text)
        let all = texts.joined(separator: "\n")
        let named = try NSRegularExpression(pattern: #"\.uiPresented\("([^"]+)", \.(?:sheet|popover)|runModal\(panel, "([^"]+)"\)"#)
        let names = Set(named.matches(in: all, range: NSRange(all.startIndex..., in: all)).compactMap { match in
            [1, 2].lazy.compactMap { Range(match.range(at: $0), in: all).map { String(all[$0]) } }.first
        })
        XCTAssertGreaterThan(names.count, 30, "the presentations are found")
        AppState().registerOpenablePresentations()
        let byName = Set(UIPresentations.shared.openable.map(\.name))
        let exempt: [String: String] = [
            "Observation Detail": "a result's row opens it; so does open_observation_detail",
            "Open As": "the app asks, when a file opens as an image or as a cube",
            "Preview": "shows while the pointer is over a thumbnail",
            "Job Events and Logs": "from a job's right-click menu; get_headless_job_logs and _events read the same",
            "Launch Progress": "follows a launch",
            "Relaunch Progress": "follows a relaunch",
            "Session Action": "follows a session's action",
            "Re-grant Access": "the app asks, when a saved file must be allowed again",
            "Save Figure": "a choice in an export sheet's Save menu, the person's; export_fits_figure and export_cube_figure write figures",
            "Save Results": "a choice in the Export menu, the person's; export_search_results writes them",
            "Export Session Logs": "a choice in the Export menu, the person's; export_session_log writes them",
            "Export Marks": "from a mark's right-click menu",
        ]
        let missing = names.filter { name in
            !byName.contains(name) && exempt[name] == nil
                && !all.contains(".opens(\"\(name)\")") && !all.contains("opens: \"\(name)\")")
        }
        XCTAssertEqual(missing.sorted(), [], "mark the control that opens each with .opens(name)")
        XCTAssertEqual(Set(exempt.keys).subtracting(names).sorted(), [], "an exemption names one that is there")
    }

    /// A view has one accessibility identifier: a hand tag set on the same
    /// control as `.opens` replaces its mark. A tagged opener says both with
    /// `pointable(_:opens:)` — the QA pass found Columns' mark lost so.
    func testAnOpenerWithAHandTagSaysBothAtOnce() throws {
        var clashes: [String] = []
        for (file, text) in try appSources() {
            let lines = text.components(separatedBy: "\n")
            for (index, line) in lines.enumerated() where line.contains(".opens(\"") {
                if Self.modifierChain(around: index, in: lines).contains(where: { $0.contains(".pointable(\"") }) {
                    clashes.append("\(file.lastPathComponent):\(index + 1)")
                }
            }
        }
        XCTAssertEqual(clashes, [], "use pointable(_:opens:) on a hand-tagged opener")
    }

    /// The lines of the modifier chain a line is in: up and down, the
    /// modifiers of the same view, with the closures they open.
    private static func modifierChain(around index: Int, in lines: [String]) -> [String] {
        func count(_ line: String, _ c: Character) -> Int { line.filter { $0 == c }.count }
        var chain = [lines[index]]
        var depth = 0
        var down = index + 1
        while down < lines.count {
            let line = lines[down], trimmed = line.trimmingCharacters(in: .whitespaces)
            guard depth > 0 || trimmed.hasPrefix(".") else { break }
            chain.append(line)
            depth += count(line, "{") - count(line, "}")
            down += 1
        }
        depth = 0
        var up = index - 1
        while up >= 0 {
            let line = lines[up], trimmed = line.trimmingCharacters(in: .whitespaces)
            guard depth > 0 || trimmed.hasPrefix(".") || trimmed.hasPrefix("}") else { break }
            chain.append(line)
            depth += count(line, "}") - count(line, "{")
            up -= 1
        }
        return chain
    }

    /// The app's own sources, iOS's own views aside.
    private func appSources() throws -> [(file: URL, text: String)] {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Verbinal")
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
            // iOS has no MCP server: its views (Verbinal/iOS, plan 47) are no assistant's to close.
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" && !$0.path.contains("/Verbinal/iOS/") } ?? []
        XCTAssertGreaterThan(files.count, 100, "the app's sources are found")
        return try files.map { ($0, try String(contentsOf: $0, encoding: .utf8)) }
    }

    func testAShownOneIsClosedByItsNameOrAsTheFrontOne() throws {
        let presentations = UIPresentations()
        var open = (first: true, second: true)
        let first = presentations.begin("Batch Jobs", .sheet) { open.first = false }
        _ = presentations.begin("Stop and Delete the Job?", .confirmation) { open.second = false }
        XCTAssertEqual(presentations.shown(named: "front")?.name, "Stop and Delete the Job?")
        XCTAssertEqual(presentations.shown(named: "batch jobs")?.kind, .sheet, "any case")
        XCTAssertEqual(presentations.shown(named: "Stop and")?.kind, .confirmation, "what it begins with")
        XCTAssertTrue(presentations.close(try XCTUnwrap(presentations.shown(named: "Batch Jobs"))))
        XCTAssertFalse(open.first)
        XCTAssertTrue(open.second, "only that one")
        presentations.end(first)
        XCTAssertEqual(presentations.shown.map(\.name), ["Stop and Delete the Job?"])
        XCTAssertNil(presentations.shown(named: "nothing like it"))
    }

    /// A sheet, shown, is listed by its name; closed through the registry, its
    /// own binding is cleared, and it is gone from the list.
    func testASheetRegistersWhileShown() async throws {
        final class Flag: ObservableObject { @Published var on = false }
        struct Host: View {
            @ObservedObject var flag: Flag
            var body: some View {
                Color.clear.frame(width: 300, height: 200)
                    .uiPresented("Test Sheet", .sheet, isPresented: $flag.on)
                    .sheet(isPresented: $flag.on) { Text("Inside").padding() }
            }
        }
        let flag = Flag()
        let window = NSWindow(contentRect: NSRect(x: 260, y: 260, width: 300, height: 200), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Host(flag: flag))
        window.makeKeyAndOrderFront(nil)
        defer { window.contentView = nil; window.close() }
        XCTAssertNil(UIPresentations.shared.shown(named: "Test Sheet"))
        flag.on = true
        try await eventually("the sheet is known") { UIPresentations.shared.shown(named: "Test Sheet") != nil }
        let shown = try XCTUnwrap(UIPresentations.shared.shown(named: "Test Sheet"))
        UIPresentations.shared.close(shown)
        XCTAssertFalse(flag.on, "closed as the person's Esc would")
        try await eventually("the sheet is gone") { UIPresentations.shared.shown(named: "Test Sheet") == nil }
        XCTAssertNil(UIPresentations.shared.shown(named: "Test Sheet"))
    }

    final class Seen: @unchecked Sendable { var shown: String? }

    /// A system file panel is known while it is up and closes as its Cancel
    /// would — and, run from async code, the tools still answer meanwhile
    /// (plan 30 T2).
    func testAFilePanelIsKnownAndClosedAsCancel() async throws {
        // A system panel never comes up while the screen is locked: skipped then, as the AX tests are
        // (it failed after 61 s on a locked screen, 2026-12-15).
        try await AXReadable.require()
        let seen = Seen()
        let closing = Task { @MainActor in
            // Within the rescue timer's 8 s.
            try? await eventually("the panel is known", within: .seconds(6)) {
                UIPresentations.shared.shown(named: "Test Save") != nil
            }
            let shown = UIPresentations.shared.shown(named: "Test Save")
            seen.shown = shown.map { "\($0.name) \($0.kind.rawValue)" }
            if let shown { UIPresentations.shared.close(shown) }
        }
        // Were the main actor held, nothing would close it: this does, and the test fails.
        let rescue = Timer(timeInterval: 8, repeats: false) { _ in MainActor.assumeIsolated { NSApp.abortModal() } }
        RunLoop.main.add(rescue, forMode: .common)
        defer { rescue.invalidate() }
        let response = await UIPresentations.shared.runModal(NSSavePanel(), "Test Save")
        await closing.value
        XCTAssertEqual(seen.shown, "Test Save filePanel", "listed while up, and the main actor free")
        XCTAssertEqual(response, .cancel)
        XCTAssertNil(UIPresentations.shared.shown(named: "Test Save"))
    }

    /// open_ui presses the control that opens a sheet — by the sheet's name
    /// — and close_ui closes it (plan 30 T2).
    func testOpenUIPressesWhatOpensASheet() async throws {
        try await AXReadable.require()
        struct Openers: View {
            @State private var notes = false
            var body: some View {
                VStack(spacing: 20) {
                    Button("Notes…") { notes = true }.opens("Test Notes")
                }
                .frame(width: 400, height: 300)
                .uiWindowPlace(.main)
                .uiPresented("Test Notes", .sheet, isPresented: $notes)
                .sheet(isPresented: $notes) { Text("Inside the notes").padding().frame(width: 220, height: 120) }
            }
        }
        let state = AppState()
        let window = NSWindow(contentRect: NSRect(x: 280, y: 280, width: 400, height: 300), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Openers())
        window.orderFrontRegardless()
        defer { window.contentView = nil; window.close() }
        await state.uiHintPresenter.ready()
        try await eventually("the opener is on screen") {
            state.uiHintPresenter.snapshot().elements.contains { $0.presents == "Test Notes" }
        }
        let opener = try XCTUnwrap(state.uiHintPresenter.snapshot().elements.first { $0.presents == "Test Notes" })
        XCTAssertTrue(opener.closed)

        let opened = await state.setUIOpen(.init(target: "Test Notes"), open: true)
        XCTAssertTrue(opened.done, "\(opened)")
        XCTAssertEqual(opened.id, "presented:Test Notes")
        XCTAssertNotNil(UIPresentations.shared.shown(named: "Test Notes"))
        let again = await state.setUIOpen(.init(target: "Test Notes"), open: true)
        XCTAssertEqual(again.message, "Test Notes was already open")
        let closed = await state.setUIOpen(.init(target: "Test Notes"), open: false)
        XCTAssertTrue(closed.done)
        try await eventually("the notes sheet is gone") { UIPresentations.shared.shown(named: "Test Notes") == nil }
        XCTAssertNil(UIPresentations.shared.shown(named: "Test Notes"))
    }

    /// Batch Jobs has no monitor before sign-in: it answered done and showed nothing.
    func testWhatCannotOpenNowSaysSo() async {
        let state = AppState()
        state.registerOpenablePresentations()
        let opened = await state.setUIOpen(.init(target: "Batch Jobs"), open: true)
        XCTAssertFalse(opened.done)
        XCTAssertEqual(opened.message, "Batch Jobs needs the person signed in to CANFAR")
    }

    func testACancelledCallOpensNothing() async {
        let state = AppState()
        state.registerOpenablePresentations()
        let call = Task { @MainActor in await state.setUIOpen(.init(target: "About Verbinal"), open: true) }
        call.cancel()
        let opened = await call.value
        XCTAssertFalse(opened.done)
        XCTAssertNil(state.activeSheet)
    }

    /// A hint placed by a control's words is cleared by them, whatever its id.
    func testAHintIsClearedByWhatItsElementSays() {
        let state = AppState()
        _ = state.uiHints.show([UIHint(id: "search.runButton", set: "", style: .ring, title: nil, text: nil, number: nil,
                                       frame: .zero, kind: .button, screen: "search", window: 1, label: "Search")],
                               numbered: false, dim: false, seconds: nil, replace: true)
        XCTAssertEqual(state.clearUIHints(.init(targets: ["Search"])).cleared, 1)
    }

    func testTheToolsOpenAndCloseByName() async {
        // A window shows, as the person's would: nothing opens in sight without one.
        let window = NSWindow(contentRect: NSRect(x: 300, y: 300, width: 200, height: 100), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        defer { window.close() }
        let state = AppState()
        state.registerOpenablePresentations()
        let opened = await state.setUIOpen(.init(target: "About Verbinal"), open: true)
        XCTAssertTrue(opened.done)
        XCTAssertEqual(state.activeSheet, .about)
        XCTAssertTrue(UIPresentations.shared.openable.map(\.name).contains("Batch Jobs"))

        // No view shows this state's sheet: known as the view would say it.
        let shown = UIPresentations.shared.begin("About Verbinal", .sheet) { state.activeSheet = nil }
        defer { UIPresentations.shared.end(shown) }
        let closed = await state.setUIOpen(.init(target: "About Verbinal"), open: false)
        XCTAssertTrue(closed.done)
        XCTAssertNil(state.activeSheet, "closed by its name")
    }

    /// Plan 36 2.13 (QA P4-3): open_ui("Launch Session") answered done with
    /// the Pending sheet's insides. With another in front, it says so instead.
    func testASheetDoesNotOpenOverAnother() async {
        let window = NSWindow(contentRect: NSRect(x: 300, y: 300, width: 200, height: 100), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        defer { window.close() }
        let state = AppState()
        state.registerOpenablePresentations()
        let pending = UIPresentations.shared.begin("Pending Changes", .sheet) {}
        defer { UIPresentations.shared.end(pending) }
        let opened = await state.setUIOpen(.init(target: "Launch Session"), open: true)
        XCTAssertFalse(opened.done)
        XCTAssertFalse(state.launchFormPresented, "nothing was asked to open")
        XCTAssertTrue(opened.message?.hasPrefix("Pending Changes is open in front") == true, opened.message ?? "")
    }
}

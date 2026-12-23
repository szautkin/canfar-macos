// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import os
import VerbinalKit
import SwiftUI
import XCTest
@testable import Verbinal

/// Plan 27 L, the guardrail: every screen, every Settings section and every
/// app-wide sheet, shown for real and read as an assistant reads it. Every
/// control must have a name — what VoiceOver says, and what an assistant
/// calls it by — every hand tag must be on one element only, and every
/// target must be inside its window.
@MainActor
final class EveryScreenNamedTests: XCTestCase {

    private struct Problem: CustomStringConvertible {
        let place: String
        let what: String
        var description: String { "\(place): \(what)" }
    }

    /// Hand tags each place must show, by its stable id.
    private static let expected: [String: [String]] = [
        "landing": ["home.search", "home.portal", "home.fitsViewer", "home.remoteAnalysis", "home.specViewer", "home.addons",
                    "agent.pending", "activity.bar"],
        "search": ["search.tabs", "search.observation", "search.spatial", "search.target", "search.temporal",
                   "search.spectral", "search.dataTrain", "search.run", "search.reset"],
        "search.results": ["results.export", "results.columns", "results.rowsPerPage", "results.header", "results.filters"],
        "search.adql": ["adql.generate", "adql.execute"],
        "settings.agent": ["settings.agent", "settings.agent.allowExternal", "settings.agent.sessionIdle",
                           "settings.agent.sessionLogs"],
        "portal.launchForm": ["portal.launch"],
        // Its actions in its own bar, not a native toolbar's (2026-10-15).
        "workflows": ["workflows.new"],
    ]

    private func read(_ state: AppState, place: String, _ root: some View,
                      settle: Duration = .milliseconds(700)) async throws -> [Problem] {
        try await AXReadable.require()
        let shownBefore = Set(UIPresentations.shared.shown.map(\.id))
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 1200, height: 800),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: root
            .environment(state))
        window.orderFrontRegardless()
        defer { window.close() }
        let opened = { UIPresentations.shared.shown.filter { !shownBefore.contains($0.id) } }
        // Closed below as a person would; this also closes them when that is not reached.
        defer { opened().forEach { UIPresentations.shared.close($0) } }
        let source = AXElementSource(screenName: { state.screenName(of: $0, parentScreen: $1, title: $2) })
        await source.ready()
        try await Task.sleep(for: settle)
        // A screen that loads first is read once its hand tags show (at most
        // ten seconds): waiting on the model instead raced the redraw — the
        // launch form's choices had loaded, its Launch button not yet drawn.
        let wanted = Self.expected[place] ?? []
        var snapshot = source.snapshot()
        let loading = Date().addingTimeInterval(10)
        while !Set(wanted).isSubset(of: Self.handTags(snapshot)), Date() < loading {
            try await Task.sleep(for: .milliseconds(100))
            snapshot = source.snapshot()
        }
        let shownAtSnapshot = UIPresentations.shared.shown.map(\.name)
        // Closes the sheets this screen opened, as Esc would: closing the
        // window leaves them listed as shown, and the next test would find
        // "About Verbinal was already open".
        opened().forEach { UIPresentations.shared.close($0) }
        let closing = Date().addingTimeInterval(2)
        while !opened().isEmpty, Date() < closing { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(opened().map(\.name), [], "\(place) closed what it opened")
        let mine = snapshot.windows.filter { $0.number == window.windowNumber || $0.kind == .sheet }
        // The screen locked while it read (the service stops vending at the shield): skipped, as at the
        // start, not failed for a reason that is not the code's (a full run, 2026-12-17).
        if mine.isEmpty { try await AXReadable.require() }
        XCTAssertFalse(mine.isEmpty, "\(place) is listed")
        var problems: [Problem] = []
        for ref in mine {
            let elements = snapshot.elements(in: ref.index)
            let bounds = CGRect(origin: .zero, size: ref.frame.size).insetBy(dx: -1, dy: -1)
            for element in elements where element.kind.isControl && element.name == nil {
                let at = element.visible.integral
                problems.append(Problem(place: "\(place) [\(ref.screen)]",
                                        what: "unnamed \(element.kind.rawValue) at (\(Int(at.minX)), \(Int(at.minY)), \(Int(at.width))×\(Int(at.height)))"))
            }
            // Scrolled away inside a form taller than its window: named all the same.
            for element in snapshot.outOfSight(in: ref.index) where element.kind.isControl && element.name == nil {
                problems.append(Problem(place: "\(place) [\(ref.screen)]", what: "unnamed \(element.kind.rawValue), scrolled away"))
            }
            for element in elements where !bounds.contains(element.visible) {
                problems.append(Problem(place: "\(place) [\(ref.screen)]", what: "\(element.id) outside its window"))
            }
        }
        problems += snapshot.duplicateIDs.map { Problem(place: place, what: "hand tag \($0) on more than one element") }
        let stable = Self.handTags(snapshot)
        // What was in sight instead, to say why a hand tag is missing.
        let seen = mine.map { "\($0.kind.rawValue) \($0.screen) \(Int($0.frame.height)) tall, "
            + "\(snapshot.elements(in: $0.index).count) elements" }
        problems += (Self.expected[place] ?? []).filter { !stable.contains($0) }
            .map { Problem(place: place, what: "hand tag \($0) not found; windows: \(seen); shown: \(shownAtSnapshot)") }
        return problems
    }

    /// The hand tags on the screen, in sight or scrolled away inside it, as
    /// `list_ui_targets` with `includeScrolled` lists them: a form taller
    /// than its window has them all the same (Settings ▸ AI Agent, 1747
    /// points in an 884-point window — failing every run until 2026-11-10).
    private static func handTags(_ snapshot: UISnapshot) -> Set<String> {
        Set((snapshot.elements + snapshot.outOfSight).filter(\.stable).map(\.id))
    }

    /// The launch form's images and sizes as this user's cache holds them,
    /// fresh, so the form reads them from disk.
    private func seedLaunchChoices(for username: String) throws {
        let persistence = DiskPersistence<PortalImageCache>(subdirectory: "Verbinal", fileName: "portal_image_cache.json",
                                                            logger: Logger(subsystem: "tests", category: "launch"))
        let sizes = ResourceOptions(default: 2, options: [1, 2, 4])
        XCTAssertTrue(persistence.write(PortalImageCache(
            username: username,
            images: [RawImage(id: "images.canfar.net/skaha/astroml:latest", types: ["notebook"])],
            context: SessionContext(cores: sizes, memoryGB: sizes, gpus: nil),
            repositories: ["images.canfar.net"], fetchedAt: Date())))
        addTeardownBlock { persistence.delete() }
    }

    private func signedIn() -> AppState {
        let state = AppState()
        state.auth.apply(username: "qa-person", userInfo: nil)
        return state
    }

    // MARK: - The screens

    func testEveryScreenHasNamesForEveryControl() async throws {
        var problems: [Problem] = []
        for mode in AppMode.allCases {
            let state = mode.requiresAuthentication ? signedIn() : AppState()
            state.currentMode = mode
            problems += try await read(state, place: mode.key, TermsForTests.agreed(removedAfter: self).uiWindowPlace(.main))
        }
        for tab in SearchFormModel.SearchTab.allCases where tab != .search {
            let state = AppState()
            state.currentMode = .search
            if tab == .results {
                state.searchModel.resultsModel.loadResults(
                    headers: ["Collection", "Target Name", "Instrument", "Filter"],
                    rows: [["HST", "M31", "ACS/WFC", "F814W"], ["CFHT", "M33", "MegaPrime", "r"]],
                    query: "SELECT 1", maxRec: 10)
            }
            state.searchModel.selectedTab = tab
            problems += try await read(state, place: "search.\(tab.rawValue)", TermsForTests.agreed(removedAfter: self).uiWindowPlace(.main))
        }
        // The launch form, a sheet of the Portal's own, with its choices seeded:
        // none are asked of CANFAR.
        try seedLaunchChoices(for: "qa-person")
        let launching = signedIn()
        launching.currentMode = .portal
        launching.launchFormPresented = true
        problems += try await read(launching, place: "portal.launchForm", TermsForTests.agreed(removedAfter: self).uiWindowPlace(.main))
        XCTAssertTrue(problems.isEmpty, "\n" + problems.map(\.description).joined(separator: "\n"))
    }

    func testEverySettingsSectionHasNamesForEveryControl() async throws {
        var problems: [Problem] = []
        for section in SettingsSection.allCases {
            let state = AppState()
            state.settingsSection = section
            problems += try await read(state, place: "settings.\(section.rawValue)", SettingsView().uiWindowPlace(.settings))
        }
        XCTAssertTrue(problems.isEmpty, "\n" + problems.map(\.description).joined(separator: "\n"))
    }

    func testEveryAppWideSheetHasNamesForEveryControl() async throws {
        var problems: [Problem] = []
        for sheet in AppState.ActiveSheet.allCases {
            let state = AppState()
            state.activeSheet = sheet
            problems += try await read(state, place: "sheet.\(sheet.rawValue)", TermsForTests.agreed(removedAfter: self).uiWindowPlace(.main))
        }
        XCTAssertTrue(problems.isEmpty, "\n" + problems.map(\.description).joined(separator: "\n"))
    }

    /// Reading Search — the screen with the most on it — stays quick: a
    /// listing runs on the main thread while the assistant waits.
    func testReadingTheBusiestScreenIsQuick() async throws {
        try await AXReadable.require()
        let state = AppState()
        state.currentMode = .search
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 1200, height: 800),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: TermsForTests.agreed(removedAfter: self).uiWindowPlace(.main)
            .environment(state))
        window.orderFrontRegardless()
        defer { window.close() }
        let source = AXElementSource(screenName: { state.screenName(of: $0, parentScreen: $1, title: $2) })
        await source.ready()
        try await Task.sleep(for: .milliseconds(700))
        // The fastest of five: a busy machine only ever adds time, so the best
        // run is the listing's own cost. It is 40 ms on an Apple-silicon Mac
        // and 160 ms on GitHub's macOS runner (Oct 2026); 250 ms catches a
        // listing 1.6 times slower on CI and 6 times slower on a Mac.
        let clock = ContinuousClock()
        let took = (0..<5).map { _ in clock.measure { _ = source.snapshot() } }.min() ?? .zero
        XCTAssertLessThan(took, .milliseconds(250), "a snapshot of Search took \(took) at best")
    }
}

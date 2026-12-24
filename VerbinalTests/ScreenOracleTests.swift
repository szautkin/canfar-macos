// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import SwiftUI
import OracleKit
@testable import Verbinal

/// Plan 95 tier 4: the screens' laws. U1's window half reads the window's
/// own views and runs anywhere; what reads the accessibility tree (U1's
/// listed half, U2 on screen, U3) skips while the screen is locked.
@MainActor
final class ScreenOracleTests: XCTestCase {

    // MARK: - The laws

    static let u1 = OracleLaw(
        "U1",
        "On every screen, at every window size from the least, in English and French, with long names: no control "
            + "reaches past its pane or the window, none is narrower than it asks, none covers another, and no split's "
            + "panes ask for more than their room.",
        authority: "Plan 95 U1, \"Nothing leaves its window or covers another control\"; the window narrows to half a "
            + "laptop on every screen (the person, QA 83; plan 85 D5)",
        limits: ["The window's own views: AppKit's controls (segmented pickers, pop-ups, fields, tables) and splits. "
                    + "On macOS 26 and later SwiftUI draws buttons, sliders and toggles itself: they are U1 listed's.",
                 "French is the views' words (SwiftUI's locale); words a model makes stay in the host's language.",
                 "A project's name is not generated: a project needs the person's storage.",
                 "macOS 14–15's controls are plan 89's.",
                 "Window sizes this Mac's screen holds: a window is never larger than its screen, and one asked larger is held to it."])

    static let u1Listed = OracleLaw(
        "U1 listed",
        "On every screen, at every window size from the least, in English and French, with long names, as "
            + "list_ui_targets reads it: no control over another, and no word in less room than it takes.",
        authority: "Plan 95 U1; QA 84 (84-H-1, 84-H-2): words wrapped, a pop-up cut to \"S ↕\"",
        limits: ["Needs the accessibility service: skips while the screen is locked.", "The same limits as U1 otherwise."])

    static let u2 = OracleLaw(
        "U2",
        "Home's tiles flow as a wrapping flex box: for a width, as many full-size tiles with their gutters as fit, five "
            + "at most and two at the least; every line full but the last; the order kept; and, where two fit, no line "
            + "wider than the width.",
        authority: "The person: \"flow full-size items 4→3→2 a line; never squeeze\" (2026-11-18); five at full width "
            + "(QA 83, plan 84 D4)",
        limits: ["The arithmetic (LandingView.columnCount and lines); U2 on screen sees the tiles drawn."])

    static let u2OnScreen = OracleLaw(
        "U2 on screen",
        "Home at a window width shows its tiles in lines of the count U2 gives, each at its full size, inside the "
            + "window; and on every screen a button keeps its words: narrower than with room only while still as wide as "
            + "its words.",
        authority: "The person: \"never squeeze\"; plan 95 U2, found 2026-12-14: Research's actions cut to their icons "
            + "at 720",
        limits: ["Needs the accessibility service: skips while the screen is locked.",
                 "A button's words are measured at the system font's size, 13 points.",
                 "Window sizes this Mac's screen holds: a window is never larger than its screen, and one asked larger is held to it."])

    static let u3 = OracleLaw(
        "U3",
        "After navigate_to, every target list_ui_targets names is there: on the screen navigated to, inside the "
            + "window, with room to be seen, and named by an id no other target has.",
        authority: "Plan 95 U3, \"What an assistant can name is there\" (agent↔UI parity); point_at_ui: \"A name "
            + "matching none — or two equally — points at nothing\"",
        limits: ["Needs the accessibility service: skips while the screen is locked.",
                 "What is in sight; what is scrolled away is brought into view by the hint itself.",
                 "Window sizes this Mac's screen holds: a window is never larger than its screen, and one asked larger is held to it."])

    // MARK: - The histories

    struct Screen: CustomStringConvertible {
        let mode: AppMode
        let size: CGSize
        let french: Bool
        let long: Bool
        /// The screen the window showed first, when the person went from it to `mode`.
        var from: AppMode? = nil
        var locale: Locale { Locale(identifier: french ? "fr_CA" : "en_CA") }
        var description: String {
            "\(mode.key) at \(Int(size.width))×\(Int(size.height)), \(french ? "French" : "English")"
                + (long ? ", long names" : "") + (from.map { ", gone to from \($0.key)" } ?? "")
        }
    }

    static let least = CGSize(width: MainWindowSize.minWidth, height: MainWindowSize.minHeight)

    /// The largest window this Mac's screen holds. A person's window is never larger: one asked larger
    /// is held to the screen, and is read at another size than its history's (plan 95 U1 listed).
    static var largest: CGSize { LaidOut.largest }

    static let screens: Gen<Screen> = Gen<AppMode>.element(of: AppMode.allCases).flatMap { mode in
        Gen<Double>.double(Double(least.width)...Double(min(1800, largest.width)), specials: [900, 1280, 1470]).flatMap { width in
            Gen<Double>.double(Double(least.height)...Double(min(1100, largest.height))).flatMap { height in
                Gen<Bool>.bool.flatMap { french in
                    Gen<Bool>.bool.flatMap { long in
                        arrivals.map {
                            Screen(mode: mode, size: CGSize(width: width.rounded(), height: height.rounded()),
                                   french: french, long: long, from: $0)
                        }
                    }
                }
            }
        }
    }

    /// Opened on the screen, or gone to from another, as a person does, in its animation.
    static let arrivals: Gen<AppMode?> = Gen<Bool>.bool.flatMap { gone in
        gone ? Gen<AppMode>.element(of: AppMode.allCases).map { Optional($0) } : Gen<AppMode?>.constant(nil)
    }

    static let screenCases = [
        OracleCase("Research at the least, in French, long names",
                   Screen(mode: .research, size: least, french: true, long: true)),
        OracleCase("Spec Viewer at the least, in French", Screen(mode: .specViewer, size: least, french: true, long: false)),
        // Found 2026-12-16 by U1 listed: going to the Portal ran the window's height away.
        OracleCase("The Portal, gone to from Research", Screen(mode: .portal, size: LaidOut.held(CGSize(width: 1200, height: 800)),
                                                               french: false, long: false, from: .research)),
    ]

    /// Both states, built once: what a person has open, with plain and long names.
    private func states() async throws -> (plain: AppState, long: AppState) {
        (try await EverythingOpen.state(in: self), try await EverythingOpen.state(in: self, longNames: true))
    }

    /// `screen` as `list_ui_targets` reads it, in a window as the app's own, and the size the window had
    /// then: opened on the screen, or gone to from another once the window shows.
    private func read(_ screen: Screen, _ states: (plain: AppState, long: AppState)) async throws -> HostedContentView.Shown {
        let state = screen.long ? states.long : states.plain
        state.navigateTo(screen.from ?? screen.mode)
        let read = try await HostedContentView.shown(state, size: screen.size, settle: .seconds(1.2), locale: screen.locale,
                                                     arriving: screen.from.map { _ in screen.mode },
                                                     until: { !$0.isEmpty }, in: self)
        try Self.keptItsSize(read.contentSize, screen)
        return read
    }

    /// The window is the size the history asked: one that changes its own size is read at another, and
    /// the person's window does not stay as they left it (plan 95 U1 listed, 2026-12-16).
    static func keptItsSize(_ size: CGSize, _ screen: Screen) throws {
        try Oracle.require(size == screen.size, "The window keeps the size it was given",
                           observed: "\(Int(size.width))×\(Int(size.height))")
    }

    // MARK: - U1, the window's views

    func testU1NothingLeavesItsPaneOrCoversAnother() async throws {
        expectOlderMacOSControls("controls' frames over one another, a pop-up and Research's scroll view past their room")
        let states = try await states()
        await Oracle.run(Self.u1, in: self, histories: Self.screens, cases: Self.screenCases, runs: 12, shrinkBudget: 30,
                         describe: \.description) { screen, _ in
            let state = screen.long ? states.long : states.plain
            state.navigateTo(screen.from ?? screen.mode)
            var problems: [String] = []
            var size = CGSize.zero
            LaidOut.window(TermsForTests.agreed(removedAfter: self).environment(state).environment(\.locale, screen.locale),
                           screen.size, settle: 1.2, arrive: screen.from.map { _ in { state.navigateTo(screen.mode) } }) { host in
                size = host.frame.size
                problems = Self.problems(in: host)
            }
            try Self.keptItsSize(size, screen)
            try Oracle.check(problems, [], "Every control within its pane and the window, at its size, over none")
        }
    }

    static func problems(in host: NSView) -> [String] {
        LaidOut.splitsWiderThanTheirRoom(host).map { "panes wider than their room: \($0)" }
            + LaidOut.controlsOutsideTheirPanes(host).map { "past its pane: \($0)" }
            + LaidOut.controlsOutside(host).map { "past the window: \($0)" }
            + LaidOut.controlsSqueezed(host).map { "narrower than it asks: \($0)" }
            + LaidOut.controlsOverlapping(host).map { "over another: \($0)" }
    }

    /// Each way U1 says a window is wrong, laid out so in a window of its own:
    /// the check must see it. A window laid out right passes.
    func testU1ChecksRejectWrongAnswers() {
        let room = CGSize(width: 400, height: 200)
        func segments(_ count: Int) -> some View {
            Picker("", selection: .constant(0)) { ForEach(0..<count, id: \.self) { Text("Segment \($0)").tag($0) } }
                .pickerStyle(.segmented).labelsHidden()
        }
        LaidOut.window(segments(2).fixedSize(), room) { host in
            XCTAssertEqual(Self.problems(in: host), [], "a window laid out right")
        }
        LaidOut.window(HStack(spacing: 0) { Color.clear.frame(width: 300); segments(5).fixedSize() }
                        .frame(width: 400, alignment: .leading), room) { host in
            Oracle.calibrate("U1: a control past the window") { try Self.seen("past the window", in: host) }
        }
        let overlapping = HStack(spacing: 0) { segments(2).fixedSize(); segments(2).fixedSize().padding(.leading, -40) }
        LaidOut.window(overlapping, room) { host in
            Oracle.calibrate("U1: a control over another") { try Self.seen("over another", in: host) }
        }
        // By hand: laid out by SwiftUI in a narrower frame, they were not squeezed on macOS 15.
        let squeezed = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        let six = NSSegmentedControl(labels: (0..<6).map { "Segment \($0)" }, trackingMode: .selectOne, target: nil, action: nil)
        six.frame = NSRect(x: 10, y: 10, width: 120, height: 24)
        squeezed.addSubview(six)
        Oracle.calibrate("U1: a control narrower than it asks") { try Self.seen("narrower than it asks", in: squeezed) }
        // Panes and what is in them, set by hand: SwiftUI would lay them out right.
        let narrow = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        narrow.addSubview(NSSplitView(frame: NSRect(x: 0, y: 0, width: 600, height: 200)))
        Oracle.calibrate("U1: panes wider than their room") { try Self.seen("panes wider than their room", in: narrow) }
        let split = NSSplitView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        split.isVertical = true
        let pane = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        split.addArrangedSubview(pane)
        split.addArrangedSubview(NSView(frame: NSRect(x: 200, y: 0, width: 200, height: 200)))
        split.adjustSubviews()
        let spilling = NSButton(title: "Spills", target: nil, action: nil)
        spilling.frame = NSRect(x: pane.bounds.width - 20, y: 10, width: 100, height: 30)
        pane.addSubview(spilling)
        Oracle.calibrate("U1: a control past its pane") { try Self.seen("past its pane", in: split) }
        let a = Self.element("research/popUp/Sort", kind: .popUp, name: "Sort",
                             frame: CGRect(x: 10, y: 40, width: 120, height: 22))
        let b = Self.element("research/segment/Files", kind: .segment, name: "Files",
                             frame: CGRect(x: 60, y: 44, width: 120, height: 22))
        let cut = Self.element("research/popUp/Observation", kind: .popUp, name: "Observation",
                               frame: CGRect(x: 10, y: 80, width: 14, height: 22))
        XCTAssertEqual(LaidOut.overlapping([a]) + LaidOut.wordsCut([a]), [], "listed right")
        Oracle.calibrate("U1 listed: a control over another") { try Oracle.check(LaidOut.overlapping([a, b]), [], "U1 listed") }
        Oracle.calibrate("U1 listed: a word cut") { try Oracle.check(LaidOut.wordsCut([cut]), [], "U1 listed") }
    }

    /// U1's check on `host`, of one kind of problem only: a calibration
    /// rejected for another reason would say nothing of this one.
    static func seen(_ kind: String, in host: NSView) throws {
        try Oracle.check(problems(in: host).filter { $0.hasPrefix(kind) }, [], "U1: \(kind)")
    }

    // MARK: - U1, as listed

    func testU1ListedNoControlOverAnotherNoWordCut() async throws {
        try await AXReadable.require()
        expectOlderMacOSControls("icon-only menus read as cut words, a filter's name cut")
        let states = try await states()
        await Oracle.run(Self.u1Listed, in: self, histories: Self.screens, cases: Self.screenCases, runs: 8, shrinkBudget: 20,
                         describe: \.description) { screen, _ in
            let shown = try await read(screen, states).elements
            try Oracle.require(!shown.isEmpty, "The screen is listed", observed: "nothing listed")
            try Oracle.check(LaidOut.overlapping(shown), [], "No control over another")
            try Oracle.check(LaidOut.wordsCut(shown), [], "No word in less room than it takes")
        }
    }

    // MARK: - U2, the arithmetic

    struct Home: CustomStringConvertible {
        let width: CGFloat
        let aiGuide: Bool
        var description: String { "Home at \(width)\(aiGuide ? ", the AI Guide's tile on" : "")" }
    }

    static let homes: Gen<Home> = Gen<Double>.double(0...3000, specials: [419, 420, 639, 640, 720, 859, 860, 1080, 1100])
        .flatMap { width in Gen<Bool>.bool.map { Home(width: CGFloat(width), aiGuide: $0) } }

    /// The model: the most full-size tiles with their gutters in `width`, two to five.
    static func tilesALine(_ width: CGFloat) -> Int {
        var fit = 0
        while CGFloat(fit + 1) * LandingView.tileWidth + CGFloat(fit) * LandingView.gutter <= width { fit += 1 }
        return min(5, max(2, fit))
    }

    func testU2TilesFlowAtFullSize() async {
        let cases = [OracleCase("exactly three", Home(width: 640, aiGuide: false)),
                     OracleCase("a point short of five", Home(width: 1079, aiGuide: true))]
        await Oracle.run(Self.u2, in: self, histories: Self.homes, cases: cases, runs: 2000, describe: \.description) { home, _ in
            let tiles = LandingView.tiles(aiGuide: home.aiGuide)
            let columns = LandingView.columnCount(home.width)
            try Self.checkFlow(home, tiles: tiles, columns: columns, lines: LandingView.lines(tiles, columns: columns))
        }
    }

    static func checkFlow(_ home: Home, tiles: [LandingView.Tile], columns: Int, lines: [[LandingView.Tile]]) throws {
        try Oracle.check(columns, tilesALine(home.width), "As many full-size tiles a line as fit, two to five")
        try Oracle.check(lines.flatMap { $0 }, tiles, "Every tile, in order")
        for (index, line) in lines.enumerated() {
            let last = index == lines.count - 1
            try Oracle.require(last ? (1...columns).contains(line.count) : line.count == columns, "Every line full but the last",
                               observed: "line \(index + 1) of \(lines.count) has \(line.count) of \(columns)")
        }
        let twoFit = 2 * LandingView.tileWidth + LandingView.gutter <= home.width
        let widest = CGFloat(columns) * LandingView.tileWidth + CGFloat(columns - 1) * LandingView.gutter
        try Oracle.require(!twoFit || widest <= home.width, "Where two fit, no line wider than the width",
                           observed: "\(columns) a line take \(widest) of \(home.width)")
    }

    func testU2ChecksRejectWrongAnswers() {
        let home = Home(width: 720, aiGuide: false)
        let tiles = LandingView.tiles(aiGuide: false)
        XCTAssertNil(Oracle.rejection {
            try Self.checkFlow(home, tiles: tiles, columns: 3, lines: LandingView.lines(tiles, columns: 3))
        })
        Oracle.calibrate("U2: four a line at 720, squeezed") {
            try Self.checkFlow(home, tiles: tiles, columns: 4, lines: LandingView.lines(tiles, columns: 4))
        }
        Oracle.calibrate("U2: a tile left out") {
            try Self.checkFlow(home, tiles: tiles, columns: 3, lines: LandingView.lines(Array(tiles.dropLast()), columns: 3))
        }
        Oracle.calibrate("U2: out of order") {
            try Self.checkFlow(home, tiles: tiles, columns: 3, lines: LandingView.lines(tiles.reversed(), columns: 3))
        }
        Oracle.calibrate("U2: a short line before the last") {
            let short = [Array(tiles.prefix(2))] + LandingView.lines(Array(tiles.dropFirst(2)), columns: 3)
            try Self.checkFlow(home, tiles: tiles, columns: 3, lines: short)
        }
    }

    // MARK: - U2, on screen

    struct Room: CustomStringConvertible {
        let mode: AppMode
        let width: CGFloat
        var description: String { "\(mode.key) at \(Int(width)) wide" }
    }

    static let rooms: Gen<Room> = Gen<AppMode>.element(of: AppMode.allCases).flatMap { mode in
        Gen<Double>.double(Double(least.width)...Double(min(1600, largest.width)), specials: [900, 1080, 1100, 1280]).map {
            Room(mode: mode, width: CGFloat($0.rounded()))
        }
    }

    func testU2OnScreenTilesAtFullSizeAndButtonsKeepTheirWords() async throws {
        try await AXReadable.require()
        let state = try await EverythingOpen.state(in: self)
        let roomy = CGSize(width: min(1600, Self.largest.width), height: Self.least.height)
        var withRoom: [AppMode: [UIElement]] = [:]
        let cases = [OracleCase("Home at the least", Room(mode: .landing, width: Self.least.width)),
                     OracleCase("Research at the least", Room(mode: .research, width: Self.least.width))]
        await Oracle.run(Self.u2OnScreen, in: self, histories: Self.rooms, cases: cases, runs: 8, shrinkBudget: 20,
                         describe: \.description) { room, _ in
            state.navigateTo(room.mode)
            if withRoom[room.mode] == nil {
                withRoom[room.mode] = try await HostedContentView.elements(state, size: roomy, settle: .seconds(1.2),
                                                                           until: { !$0.isEmpty }, in: self)
            }
            let shown = try await HostedContentView.elements(state, size: CGSize(width: room.width, height: Self.least.height),
                                                             settle: .seconds(1.2), until: { !$0.isEmpty }, in: self)
            if room.mode == .landing { try Self.checkTiles(shown, width: room.width) }
            try Oracle.check(Self.buttonsCut(shown, withRoom: withRoom[room.mode] ?? []), [], "Every button keeps its words")
        }
    }

    static func checkTiles(_ shown: [UIElement], width: CGFloat) throws {
        let tiles = shown.filter { $0.stable && $0.id.hasPrefix("home.") && $0.kind == .button }
            .sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
        try Oracle.require(!tiles.isEmpty, "Home's tiles are listed", observed: "none")
        var lines: [[UIElement]] = []
        for tile in tiles {
            if let last = lines.last?.first, abs(last.frame.minY - tile.frame.minY) < 6 { lines[lines.count - 1].append(tile) }
            else { lines.append([tile]) }
        }
        let columns = tilesALine(width)
        for (index, line) in lines.enumerated() where index < lines.count - 1 {
            try Oracle.check(line.count, columns, "Every line of tiles full but the last")
        }
        for tile in tiles {
            try Oracle.require(abs(tile.frame.width - LandingView.tileWidth) <= 0.5, "Every tile at its full size",
                               observed: "\(tile.id) \(tile.frame.width) wide")
            try Oracle.require(tile.frame.minX >= -1.5 && tile.frame.maxX <= width + 1.5, "Every tile inside the window",
                               observed: "\(tile.id) from \(tile.frame.minX) to \(tile.frame.maxX) of \(width)")
        }
    }

    /// The buttons narrower than with room and narrower than their words —
    /// cut to an icon. One that is an icon by design is as narrow with room;
    /// one that fills its room and is still wider than its words is not cut.
    static func buttonsCut(_ shown: [UIElement], withRoom: [UIElement]) -> [String] {
        let roomy = Dictionary(withRoom.filter { $0.kind == .button }.map { ($0.id, $0.frame.width) },
                               uniquingKeysWith: { a, _ in a })
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        return shown.compactMap { button in
            guard button.kind == .button, let wide = roomy[button.id], button.frame.width < wide - 0.5,
                  let name = button.name else { return nil }
            let words = (name as NSString).size(withAttributes: [.font: font]).width
            return button.frame.width < words ? "\(button.id): \(button.frame.width) of \(wide), its words \(Int(words))" : nil
        }
    }

    func testU2OnScreenChecksRejectWrongAnswers() {
        func tile(_ id: String, _ x: CGFloat, _ y: CGFloat, width: CGFloat = 200) -> UIElement {
            Self.element("home.\(id)", stable: true, kind: .button, name: id,
                         frame: CGRect(x: x, y: y, width: width, height: 212))
        }
        let right = [tile("a", 30, 100), tile("b", 250, 100), tile("c", 470, 100), tile("d", 30, 332)]
        XCTAssertNil(Oracle.rejection { try Self.checkTiles(right, width: 720) })
        Oracle.calibrate("U2 on screen: two a line where three fit") {
            try Self.checkTiles([tile("a", 30, 100), tile("b", 250, 100), tile("c", 30, 332), tile("d", 250, 332)], width: 720)
        }
        Oracle.calibrate("U2 on screen: a tile squeezed") {
            try Self.checkTiles(right.dropLast() + [tile("d", 30, 332, width: 150)], width: 720)
        }
        Oracle.calibrate("U2 on screen: a tile past the window") {
            try Self.checkTiles([tile("a", 300, 100), tile("b", 520, 100), tile("c", 740, 100)], width: 720)
        }
        let open = Self.element("research/button/Open in FITS Viewer", kind: .button, name: "Open in FITS Viewer",
                                frame: CGRect(x: 0, y: 0, width: 147, height: 22))
        let cut = Self.element(open.id, kind: .button, name: open.name, frame: CGRect(x: 0, y: 0, width: 31, height: 22))
        let icon = Self.element("research/button/Delete", kind: .button, name: "Delete",
                                frame: CGRect(x: 0, y: 0, width: 27, height: 22))
        let filling = Self.element("portal/button/Launch", kind: .button, name: "Launch",
                                   frame: CGRect(x: 0, y: 0, width: 300, height: 22))
        let filled = Self.element(filling.id, kind: .button, name: "Launch", frame: CGRect(x: 0, y: 0, width: 200, height: 22))
        XCTAssertEqual(Self.buttonsCut([cut, icon, filled], withRoom: [open, icon, filling]).count, 1,
                       "cut to its icon: seen; an icon by design, a button filling less room: not")
        Oracle.calibrate("U2 on screen: a button cut to its icon") {
            try Oracle.check(Self.buttonsCut([cut], withRoom: [open]), [], "Every button keeps its words")
        }
    }

    // MARK: - U3

    func testU3WhatAnAssistantCanNameIsThere() async throws {
        try await AXReadable.require()
        let states = try await states()
        await Oracle.run(Self.u3, in: self, histories: Self.screens, cases: Self.screenCases, runs: 8, shrinkBudget: 20,
                         describe: \.description) { screen, _ in
            let state = screen.long ? states.long : states.plain
            let shown = try await read(screen, states).elements
            try Self.checkNamed(shown, screen: state.screenName, window: Self.windowSize(screen.size))
        }
    }

    /// The window's size with its title bar: listed frames are in its points.
    static func windowSize(_ content: CGSize) -> CGSize {
        NSWindow.frameRect(forContentRect: NSRect(origin: .zero, size: content), styleMask: [.titled]).size
    }

    static func checkNamed(_ shown: [UIElement], screen: String, window: CGSize) throws {
        try Oracle.require(!shown.isEmpty, "The screen is listed", observed: "nothing listed")
        let twice = Dictionary(grouping: shown, by: \.id).filter { $0.value.count > 1 }.keys.sorted()
        try Oracle.check(twice, [], "Every target named by an id no other has")
        let bounds = CGRect(origin: .zero, size: window).insetBy(dx: -1.5, dy: -1.5)
        for element in shown {
            try Oracle.require(element.screen == screen, "Every target on the screen navigated to",
                               observed: "\(element.id) on \(element.screen), not \(screen)")
            try Oracle.require(!element.visible.isNull && element.visible.width >= 1 && element.visible.height >= 1,
                               "Every target with room to be seen", observed: "\(element.id) seen as \(element.visible)")
            try Oracle.require(bounds.contains(element.visible), "Every target inside the window",
                               observed: "\(element.id) at \(element.visible) in \(window)")
        }
    }

    func testU3ChecksRejectWrongAnswers() {
        let window = CGSize(width: 720, height: 628)
        let a = Self.element("search/button/Search", kind: .button, name: "Search",
                             frame: CGRect(x: 10, y: 40, width: 80, height: 22))
        let b = Self.element("search.observation", stable: true, kind: .area, name: "Observation",
                             frame: CGRect(x: 10, y: 80, width: 300, height: 200))
        XCTAssertNil(Oracle.rejection { try Self.checkNamed([a, b], screen: "search", window: window) })
        Oracle.calibrate("U3: one id twice") {
            try Self.checkNamed([a, Self.element(a.id, kind: .button, name: "Search", frame: a.frame.offsetBy(dx: 100, dy: 0))],
                                screen: "search", window: window)
        }
        Oracle.calibrate("U3: another screen's target") { try Self.checkNamed([a, b], screen: "research", window: window) }
        Oracle.calibrate("U3: no room to be seen") {
            let thin = Self.element(a.id, kind: .button, name: "Search", frame: CGRect(x: 10, y: 40, width: 0, height: 22))
            try Self.checkNamed([thin], screen: "search", window: window)
        }
        Oracle.calibrate("U3: past the window") {
            let past = Self.element(a.id, kind: .button, name: "Search", frame: CGRect(x: 700, y: 40, width: 80, height: 22))
            try Self.checkNamed([past], screen: "search", window: window)
        }
    }

    // MARK: - Elements for the calibrations

    static func element(_ id: String, stable: Bool = false, kind: UIElementKind, name: String?, frame: CGRect,
                        screen: String? = nil) -> UIElement {
        UIElement(id: id, stable: stable, kind: kind, name: name, help: nil, enabled: true, closed: false,
                  screen: screen ?? String(id.prefix { $0 != "/" && $0 != "." }), area: nil, frame: frame,
                  visible: frame, window: 0, handle: 0, clips: [])
    }
}

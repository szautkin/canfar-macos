// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest
import MCPCore
import VerbinalKit
import OracleKit
import os
@testable import Verbinal

// MARK: - The model: what was written for people (plan 95 U4)

/// A section of a screen, as `COVERAGE.md`'s Sections table names it (D24).
struct ManualSection: Hashable, CustomStringConvertible {
    /// Its title on screen, in English.
    let name: String
    /// Its hand tag: the table's Item.
    let tag: String
    /// The `navigate_to` mode of its screen: the one whose chapter it is.
    let screen: String
    let chapter: String
    let heading: String
    /// Its part of the parity table: the interaction area of the same
    /// chapter and heading ("Search — side panel"), if there is one.
    let parity: String?

    /// Where on its screen it is: its tag's words but the last ("search
    /// side panel" for `search.sidePanel.savedQueries`).
    var place: String { tag.split(separator: ".").dropLast().joined(separator: " ") }
    /// A side panel is beside every tab of its screen.
    var onEveryTab: Bool { tag.contains(".sidePanel.") }
    /// Where a person reads it from: its title on screen, its heading in the
    /// manual, its words in `COVERAGE.md`.
    var starts: [String] { [name, heading, tag] }

    var description: String { "\(name) (`\(tag)`; \(chapter) ▸ \(heading))" }
}

/// The manual's words, read from the repository.
enum ManualModel {
    static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    static let docs = repository.appendingPathComponent("docs")

    /// The rows of the table under `## title`, cells trimmed, backticks off.
    static func table(_ title: String, in text: String) -> [[String]] {
        var rows: [[String]] = [], inside = false
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("## ") { inside = line == "## " + title; continue }
            guard inside, line.hasPrefix("|"), !line.hasPrefix("|---"), !line.hasPrefix("| Item") else { continue }
            rows.append(line.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast()
                .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "`", with: "") })
        }
        return rows
    }

    /// The sections of `coverage`'s Sections table whose screen is one of
    /// `modes`; a label is a key of the string catalogue, named by its
    /// English (`english`) when it has one ("Wf_TemplatesHeader").
    static func sections(coverage: String, english: [String: String], modes: Set<String>) -> [ManualSection] {
        let screens = table("Screens", in: coverage).filter { $0.count >= 3 && modes.contains($0[0]) }
        let areas = table("Interaction areas", in: coverage).filter { $0.count >= 4 }
        return table("Sections", in: coverage).compactMap { row in
            guard row.count >= 4, let screen = screens.first(where: { $0[2] == row[2] }) else { return nil }
            return ManualSection(name: english[row[1]] ?? row[1], tag: row[0], screen: screen[0], chapter: row[2],
                                 heading: row[3], parity: areas.first { $0[2] == row[2] && $0[3] == row[3] }?[0])
        }
    }

    /// The repository's: `COVERAGE.md`, with the string catalogue's English.
    static func sections(screens modes: Set<String>) throws -> (sections: [ManualSection], rows: Int) {
        let coverage = try String(contentsOf: docs.appendingPathComponent("manual/COVERAGE.md"), encoding: .utf8)
        let catalogue = try Data(contentsOf: repository.appendingPathComponent("Verbinal/Resources/Localizable.xcstrings"))
        var english: [String: String] = [:]
        if let root = try JSONSerialization.jsonObject(with: catalogue) as? [String: Any],
           let strings = root["strings"] as? [String: [String: Any]] {
            for (key, entry) in strings {
                let units = entry["localizations"] as? [String: [String: Any]]
                if let unit = units?["en"]?["stringUnit"] as? [String: Any], let value = unit["value"] as? String {
                    english[key] = value
                }
            }
        }
        return (sections(coverage: coverage, english: english, modes: modes), table("Sections", in: coverage).count)
    }

    private static let parityTable = Result { try String(contentsOf: docs.appendingPathComponent("agent-ui-parity.md"), encoding: .utf8) }
    // swiftlint:disable:next force_try
    private static let ticked = try! NSRegularExpression(pattern: "`([a-z_/]+)`")

    /// The tools the parity table pairs, in the section's own part of it,
    /// with a control whose words open with the section's name; only names
    /// of tools there are kept.
    static func parityTools(for section: ManualSection, known: Set<String>) throws -> Set<String> {
        guard let part = section.parity else { return [] }
        let text = try parityTable.get()
        var tools: Set<String> = [], inside = false
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("## ") { inside = line == "## " + part; continue }
            guard inside, line.hasPrefix("| "), !line.hasPrefix("| UI interaction") else { continue }
            let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard cells.count >= 2, U4Words.opens(cells[0], with: section.name) else { continue }
            for match in ticked.matches(in: cells[1], range: NSRange(cells[1].startIndex..., in: cells[1])) {
                guard let range = Range(match.range(at: 1), in: cells[1]) else { continue }
                tools.formUnion(expanded(String(cells[1][range]), known: known))
            }
        }
        return tools
    }

    /// The tools a parity cell's name stands for. `list/get/save/update/
    /// delete_saved_query` is shorthand: each verb takes the first tool its
    /// suffix names, read from its whole length down to its last word, each
    /// also in the plural — `list_saved_queries`, `get_saved_query`,
    /// `save_query`.
    static func expanded(_ written: String, known: Set<String>) -> Set<String> {
        guard let slash = written.lastIndex(of: "/"), let joint = written[slash...].firstIndex(of: "_") else {
            return known.contains(written) ? [written] : []
        }
        let suffix = written[joint...].dropFirst().split(separator: "_").map(String.init)
        func plural(_ word: String) -> String { word.hasSuffix("y") ? word.dropLast() + "ies" : word + "s" }
        return Set(written[..<joint].split(separator: "/").compactMap { verb -> String? in
            for from in suffix.indices {
                let tail = Array(suffix[from...])
                let readings = [tail, tail.dropLast() + [plural(tail[tail.count - 1])]]
                if let name = readings.map({ ([String(verb)] + $0).joined(separator: "_") }).first(where: known.contains) {
                    return name
                }
            }
            return nil
        })
    }
}

// MARK: - Words, as the walker reads them

enum U4Words {
    private static let filler: Set<String> = ["a", "an", "the", "of", "on", "in", "at", "to", "for", "and", "or", "with",
                                              "by", "from", "your", "its", "it", "is"]

    /// One word, its case and plural ignored.
    static func stem(_ word: String) -> String {
        let word = word.lowercased()
        if word.hasSuffix("ies"), word.count > 4 { return String(word.dropLast(3)) + "y" }
        for ending in ["ches", "shes", "sses", "xes"] where word.hasSuffix(ending) { return String(word.dropLast(2)) }
        if word.hasSuffix("s"), !word.hasSuffix("ss"), word.count > 3 { return String(word.dropLast()) }
        return word
    }

    /// The words of `text`: letters and digits, camelCase and snake_case split.
    static func words(_ text: String) -> [String] {
        var spaced = ""
        var previous: Character?
        for character in text {
            if let previous, previous.isLowercase, character.isUppercase { spaced.append(" ") }
            spaced.append(character)
            previous = character
        }
        return spaced.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 1 && !filler.contains($0) }.map(stem)
    }

    /// Whether `text` holds every word of `name`.
    static func holds(_ text: String, every name: String) -> Bool {
        let wanted = Set(words(name)), there = Set(words(text))
        return !wanted.isEmpty && wanted.isSubset(of: there)
    }

    /// Whether `text` names `phrase`: its words, in order, among `text`'s.
    static func mentions(_ text: String, _ phrase: String) -> Bool {
        let wanted = words(phrase), there = words(text)
        guard !wanted.isEmpty, there.count >= wanted.count else { return false }
        return (0...(there.count - wanted.count)).contains { Array(there[$0..<($0 + wanted.count)]) == wanted }
    }

    /// Whether `text`'s words open with `name`'s.
    static func opens(_ text: String, with name: String) -> Bool {
        let wanted = words(name), there = words(text)
        return !wanted.isEmpty && there.starts(with: wanted)
    }
}

// MARK: - The checks: pure, so each is calibrated with a wrong answer

/// What the tools say, as an assistant reads them.
struct U4Surface {
    var areas: [ToolMap.Area]
    /// Area id → its tools.
    var tools: [String: [ToolMap.Entry]]
    /// navigate_to's modes, each with the words its description gives it.
    var screens: [String: String]
    /// The screens' labels, as the manual has them: mode → "Search".
    var labels: [String: String]
    var published: [ToolDefinitionWire]

    func area(of tool: String) -> String? { tools.first { $0.value.contains { $0.name == tool } }?.key }
}

/// A walk: the calls made, and every reply read on the way.
struct U4Walk {
    let calls: [String]
    let read: String
}

enum U4Checks {
    /// The areas a section's own: those whose title holds its name.
    static func areas(of section: ManualSection, in surface: U4Surface) -> [ToolMap.Area] {
        surface.areas.filter { U4Words.holds($0.title, every: section.name) }
    }

    /// Whether `text` names the screen `mode`: as `navigate_to` takes it, or
    /// as "the … screen", or by its mode in backticks.
    static func names(screen mode: String, label: String?, in text: String) -> Bool {
        let lowered = text.lowercased()
        if lowered.contains("navigate_to \(mode.lowercased())") || text.contains("`\(mode)`") { return true }
        guard let label else { return false }
        return lowered.contains("\(label.lowercased()) screen")
    }

    /// (a) The section's area leads to its screen, and says where on it the
    /// section is: every word of its place, its tag's but the last.
    static func areaLeadsToScreen(_ section: ManualSection, _ surface: U4Surface) throws {
        for area in areas(of: section, in: surface) {
            let said = ([area.summary, area.place ?? ""] + (surface.tools[area.id] ?? []).map(\.summary))
                .joined(separator: "\n")
            let screen = names(screen: section.screen, label: surface.labels[section.screen], in: said)
            guard !screen || !U4Words.holds(said, every: section.place) else { continue }
            throw OracleViolation(what: "An area that does not say where its section is",
                                  expected: "\(area.id) (\(area.title)) names the \(section.screen) screen, and \"\(section.place)\"",
                                  observed: (screen ? "it names the screen, not where on it: " : "its summary and its tools' say no screen: ")
                                    + [area.summary, area.place].compactMap { $0 }.joined(separator: " "))
        }
    }

    /// (c) What the section's controls do is in its area: those the parity
    /// table pairs with them, and, for a name of two words or more, the tools
    /// whose names hold it. One word says too little: `download_vospace_file`
    /// is not a control of Research's Downloads.
    static func toolsInItsArea(_ section: ManualSection, _ surface: U4Surface, parity: Set<String>) throws {
        let own = areas(of: section, in: surface)
        guard !own.isEmpty else { return }
        let byName = Set(U4Words.words(section.name)).count < 2 ? []
            : surface.published.map(\.name).filter { U4Words.holds($0, every: section.name) }
        let elsewhere = Set(byName).union(parity).sorted().compactMap { tool -> String? in
            guard let area = surface.area(of: tool), !own.contains(where: { $0.id == area }) else { return nil }
            return "\(tool) in \(area)"
        }
        guard elsewhere.isEmpty else {
            throw OracleViolation(what: "A tool for a section's control in another area",
                                  expected: "in \(own.map(\.id).joined(separator: " or "))",
                                  observed: elsewhere.joined(separator: ", "))
        }
    }

    /// A call the walker made, and what its reply says.
    struct Call: Hashable {
        let name: String
        let reply: String
    }

    /// (d), its words: the fewest calls by which a walker that follows only
    /// words gets from `start` to the section's screen, `navigate_to` the
    /// last of them, having read what `enough` needs (in the window: what
    /// tells it which target is the section); nil, none within `calls`.
    /// `list_ui_targets` comes after them: the law's five calls are four here
    /// and that one.
    static func walk(from start: String, to section: ManualSection, _ surface: U4Surface, calls: Int = 4,
                     until enough: (String) -> Bool = { _ in true }) -> U4Walk? {
        let listed = Call(name: "list_apps", reply: surface.areas.map { "\($0.id) \($0.title) \($0.summary) \($0.place ?? "")" }
            .joined(separator: "\n"))
        let hits = ToolMap.search(start, area: nil, in: surface.published).prefix(SearchToolsTool.maxMatches)
        let searched = Call(name: "search_tools \(start)",
                            reply: hits.map { "\($0.name) \($0.appID) \($0.app) \($0.summary)" }.joined(separator: "\n"))
        let described = surface.areas.map { area in
            (area, Call(name: "describe_app \(area.id)",
                        reply: (["\(area.id) \(area.title) \(area.summary) \(area.place ?? "")"]
                                + (surface.tools[area.id] ?? []).map { "\($0.name) \($0.summary)" }).joined(separator: "\n")))
        }
        let screenWords = surface.screens[section.screen] ?? ""
        // Breadth first: each path, the calls made in order.
        var paths: [[Call]] = [[]]
        for _ in 0..<calls {
            var next: [[Call]] = []
            for path in paths {
                let read = path.map(\.reply).joined(separator: "\n")
                // navigate_to: its words hold the start, or a reply leads there.
                if U4Words.holds(screenWords, every: start) || leads(to: section, from: start, in: read, surface),
                   enough(read) {
                    return U4Walk(calls: path.map(\.name) + ["navigate_to \(section.screen)"], read: read)
                }
                let tokens = Set(read.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted))
                var options = [searched, listed]
                for (area, call) in described
                where U4Words.holds("\(area.title) \(area.summary)", every: start) || tokens.contains(area.id.lowercased()) {
                    options.append(call)
                }
                for call in options where !path.contains(where: { $0.name == call.name }) {
                    next.append(path + [call])
                }
            }
            paths = next
        }
        return nil
    }

    /// (d), D25 (a): a reply leads to the section's screen only by one line of
    /// it, one area or one tool, that names the screen and holds every word
    /// of the start, or the section's title. A line about another section
    /// that names the screen leads nowhere: a weak assistant does not go to
    /// the Portal for Canfar Images because the Batch Jobs line names it.
    static func leads(to section: ManualSection, from start: String, in read: String, _ surface: U4Surface) -> Bool {
        read.split(separator: "\n").contains { line in
            let line = String(line)
            return names(screen: section.screen, label: surface.labels[section.screen], in: line)
                && (U4Words.holds(line, every: start) || U4Words.holds(line, every: section.name))
        }
    }

    /// (b) A screen's targets name the section by a stable id: its tag, as
    /// the table gives it, on an element that says its title. A control that
    /// only holds the words ("Refresh storage") is not the section.
    static func named(_ section: ManualSection, among elements: [UIElement]) -> Bool {
        elements.contains { isSection(section, $0) }
    }

    /// Its tag on an element that says its title. Inside a list's row too:
    /// a sidebar draws a section's header as a row (Workflows' TEMPLATES).
    private static func isSection(_ section: ManualSection, _ element: UIElement) -> Bool {
        element.stable && element.id == section.tag && U4Words.holds(element.name ?? "", every: section.name)
    }

    /// (d), its last call: `list_ui_targets` with `kind: all` and
    /// `includeScrolled` (its description says they add areas, and what is
    /// scrolled out of sight) shows a hand-tagged element the walker follows
    /// — its name or id holds every word of `start`, or a reply it read
    /// names it, by its id, its name or the section's title — and that
    /// element is the section's (b).
    static func reaches(_ section: ManualSection, from start: String, read: String, among elements: [UIElement]) -> Bool {
        elements.contains { element in
            guard isSection(section, element) else { return false }
            if U4Words.holds(element.name ?? "", every: start) || U4Words.holds(element.id, every: start) { return true }
            return read.contains(element.id) || U4Words.mentions(read, section.name)
                || (element.name.map { !$0.isEmpty && U4Words.mentions(read, $0) } ?? false)
        }
    }
}

// MARK: - The oracle

/// Plan 95 U4: what the person sees, an assistant can find.
@MainActor
final class FindabilityOracleTests: XCTestCase {

    private func surface() async throws -> U4Surface {
        let tools = AppState().makeAgentTools()
        let router = AIToolRouter(tools: tools, auditSink: CapturingAuditSink())
        let published = await PublishedManifest.tools(router: router, aiGuide: nil)
        let areas = ToolMap.areas(published)
        var byArea: [String: [ToolMap.Entry]] = [:]
        for area in areas { byArea[area.id] = ToolMap.entries(inArea: area.id, published) }
        let navigate = try XCTUnwrap(published.first { $0.name == "navigate_to" })
        var modes: [String] = []
        if case .object(let schema) = navigate.inputSchema, case .object(let properties)? = schema["properties"],
           case .object(let mode)? = properties["mode"], case .array(let values)? = mode["enum"] {
            modes = values.compactMap { if case .string(let value) = $0 { value } else { nil } }
        }
        // Each mode's words: "search (CADC archive search form)".
        var screens: [String: String] = [:]
        for mode in modes {
            let pattern = try NSRegularExpression(pattern: "\\b\(mode) \\(([^)]*)\\)")
            let text = navigate.description
            let found = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
                .flatMap { Range($0.range(at: 1), in: text) }.map { String(text[$0]) }
            screens[mode] = mode + " " + (found ?? "")
        }
        let coverage = try String(contentsOf: ManualModel.docs.appendingPathComponent("manual/COVERAGE.md"), encoding: .utf8)
        var labels: [String: String] = [:]
        for row in ManualModel.table("Screens", in: coverage) where row.count >= 2 { labels[row[0]] = row[1] }
        return U4Surface(areas: areas, tools: byArea, screens: screens, labels: labels, published: published)
    }

    /// (a), (c) and the walker's words (d): no window.
    func testU4WhatThePersonSeesAnAssistantCanFind() async throws {
        let surface = try await surface()
        let (sections, rows) = try ManualModel.sections(screens: Set(surface.screens.keys))
        XCTAssertEqual(sections.count, rows, "a Sections row whose chapter is no screen's: \(sections)")
        XCTAssertTrue(sections.contains { $0.name == "Saved Queries" && $0.screen == "search" },
                      "the model lost Saved Queries: \(sections)")
        let known = Set(surface.published.map(\.name))
        var failures: [String] = [], checks = 0
        for section in sections {
            checks += 2 + section.starts.count
            if let violation = Oracle.rejection({ try U4Checks.areaLeadsToScreen(section, surface) }) {
                failures.append("(a) \(section): \(violation.observed); expected \(violation.expected)")
            }
            let parity = try ManualModel.parityTools(for: section, known: known)
            if let violation = Oracle.rejection({ try U4Checks.toolsInItsArea(section, surface, parity: parity) }) {
                failures.append("(c) \(section): \(violation.observed); expected \(violation.expected)")
            }
            for start in section.starts {
                if U4Checks.walk(from: start, to: section, surface) == nil {
                    failures.append("(d) \(section), from \"\(start)\": no words lead to its screen within 4 calls")
                }
            }
        }
        XCTAssertTrue(failures.isEmpty, "U4 does not hold for \(failures.count) of \(checks) checks, \(sections.count) sections:\n"
                      + failures.joined(separator: "\n"))
    }

    /// (b), and the walker's last call (d): each screen names its sections,
    /// in each state the model knows of it — on every tab, its lists empty,
    /// with one entry and with many.
    func testU4EachScreenNamesItsSections() async throws {
        let surface = try await surface()
        let sections = try ManualModel.sections(screens: Set(surface.screens.keys)).sections
        var failures: [String] = []
        for (screen, mine) in Dictionary(grouping: sections, by: \.screen).sorted(by: { $0.key < $1.key }) {
            let mode = try XCTUnwrap(AppMode(rawValue: screen), screen)
            let states = try Self.states(of: mode)
            // All of them, whichever one a throw stops at.
            defer { states.forEach { $0.cleanUp() } }
            for state in states {
                state.app.currentMode = mode
                if mode.requiresAuthentication { state.app.auth.apply(username: "qa-person", userInfo: nil) }
                let expected = mine.filter { state.tab == nil || state.tab == .search || $0.onEveryTab }
                let shown = try await HostedContentView.elements(state.app, includeScrolled: true, until: { elements in
                    expected.allSatisfy { U4Checks.named($0, among: elements) }
                }, in: self)
                for section in expected {
                    guard U4Checks.named(section, among: shown) else {
                        let near = shown.filter { U4Words.holds($0.name ?? "", every: section.name) || $0.id == section.tag }
                            .map { "\($0.id)\($0.stable ? " (tagged)" : "") \($0.kind.rawValue) \"\($0.name ?? "")\"" }
                        failures.append("(b) \(section), \(state.name): no hand-tagged target names it; "
                                        + "what holds its title: \(near.isEmpty ? "nothing" : near.joined(separator: ", "))")
                        continue
                    }
                    for start in section.starts {
                        // No words to the screen: the first test says so.
                        guard U4Checks.walk(from: start, to: section, surface) != nil else { continue }
                        if U4Checks.walk(from: start, to: section, surface, until: {
                            U4Checks.reaches(section, from: start, read: $0, among: shown)
                        }) == nil {
                            failures.append("(d) \(section), \(state.name), from \"\(start)\": list_ui_targets shows "
                                            + "no target the walker follows")
                        }
                    }
                }
            }
        }
        XCTAssertTrue(failures.isEmpty, "U4 (b) and (d) do not hold for \(failures.count):\n" + failures.joined(separator: "\n"))
    }

    /// A state of a screen to read: the app, and what to remove after.
    private struct ScreenState {
        let name: String
        let app: AppState
        var tab: SearchFormModel.SearchTab? = nil
        let cleanUp: () -> Void
    }

    /// The states the model knows of a screen. Search: each tab, its lists
    /// empty, with one entry and with three. A viewer: its recent files, one
    /// and three; with none it shows no list (the manual: "With no file open,
    /// the viewer lists the files you opened recently"). Another screen: as
    /// it opens; Remote Compute with an image chosen in Settings, which its
    /// Runs list waits for. Every store is the test's own, removed after: no
    /// state is the person's.
    private static func states(of mode: AppMode) throws -> [ScreenState] {
        switch mode {
        case .search:
            return SearchFormModel.SearchTab.allCases.flatMap { tab in
                [0, 1, 3].map { entries in
                    let (app, files) = Self.searchState(entries: entries)
                    app.searchModel.selectedTab = tab
                    return ScreenState(name: "tab \(tab.rawValue), \(entries) entries", app: app, tab: tab,
                                       cleanUp: { files.forEach { try? FileManager.default.removeItem(at: $0) } })
                }
            }
        case .fitsViewer, .cubeViewer, .specViewer:
            var made: [() -> Void] = []
            var complete = false
            defer { if !complete { made.forEach { $0() } } }
            let states = try [1, 3].map { entries in
                let (recents, cleanUp) = try Self.recents(entries)
                made.append(cleanUp)
                let app = mode == .specViewer ? AppState(specViewer: SpecViewerModel(recentFiles: recents)) : AppState()
                if mode == .fitsViewer { app.fitsTabHost.recentFiles = recents }
                if mode == .cubeViewer { app.cubeTabHost.tabs.first?.recentFiles = recents }
                return ScreenState(name: "\(entries) recent files", app: app, cleanUp: cleanUp)
            }
            complete = true
            return states
        case .remoteCompute:
            let name = "u4-\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
            let settings = AIComputeSettingsService(userDefaults: defaults, changes: ChangeLog())
            settings.setImage("images.canfar.net/skaha/astroml:latest")
            return [ScreenState(name: "an image chosen", app: AppState(aiComputeSettings: settings),
                                cleanUp: { defaults.removePersistentDomain(forName: name) })]
        default:
            return [ScreenState(name: "as it opens", app: AppState(), cleanUp: {})]
        }
    }

    /// An app whose saved queries and recent searches are files of its own,
    /// `entries` in each: the person's are never touched.
    private static func searchState(entries count: Int) -> (AppState, [URL]) {
        let name = "u4-\(UUID().uuidString)"
        let log = ChangeLog()
        let saved = SavedQueryStore(fileName: name + "-saved.json", changes: log)
        let recent = RecentSearchStore(fileName: name + "-recent.json", changes: log)
        for index in 0..<count {
            saved.save(SavedQuery(name: "U4 query \(index + 1)", adql: "SELECT TOP 1 * FROM ivoa.ObsCore"))
            recent.save(RecentSearch(name: "U4 search \(index + 1)", formSnapshot: SearchFormSnapshot()))
        }
        let logger = Logger(subsystem: "com.codebg.Verbinal.tests", category: "U4")
        let files = [name + "-saved.json", name + "-recent.json"].compactMap {
            DiskPersistence<[SavedQuery]>(subdirectory: "Verbinal", fileName: $0, logger: logger).fileURL
        }
        return (AppState(searchModel: SearchFormModel(recentSearchStore: recent, savedQueryStore: saved)), files)
    }

    /// A recent-files list of its own — its own defaults, and `count` files in
    /// a folder of its own in Caches (a list keeps no temporary file).
    private static func recents(_ count: Int) throws -> (RecentFiles, () -> Void) {
        let name = "u4-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let caches = try XCTUnwrap(FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first)
        let folder = caches.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let recents = RecentFiles(key: "recents", defaults: defaults)
        for index in 0..<count {
            let file = folder.appendingPathComponent("U4 file \(index + 1).fits")
            try Data("SIMPLE  =                    T".utf8).write(to: file)
            recents.add(file)
        }
        let cleanUp = {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder)
        }
        guard recents.items.count == count else {
            cleanUp()
            throw OracleViolation(what: "The test's recent files", expected: "\(count) kept", observed: "\(recents.items.count)")
        }
        return (recents, cleanUp)
    }

    func testU4ChecksRejectWrongAnswers() {
        let section = ManualSection(name: "Saved Queries", tag: "search.sidePanel.savedQueries", screen: "search",
                                    chapter: "02-search.md", heading: "Recent searches and saved queries",
                                    parity: "Search — side panel")
        // The model: a row, its screen by its chapter, its parity part by its
        // heading, a semantic key by its English; a row of no screen's is not one.
        let coverage = """
            ## Screens
            | Item | Label | Chapter | Heading |
            |---|---|---|---|
            | `search` | Search | 02-search.md | |
            | `workflows` | Workflows | 11-workflows.md | |
            ## Interaction areas
            | Item | Label | Chapter | Heading |
            |---|---|---|---|
            | `Search — side panel` | — | 02-search.md | Recent searches and saved queries |
            ## Sections
            | Item | Label | Chapter | Heading |
            |---|---|---|---|
            | `search.sidePanel.savedQueries` | Saved Queries | 02-search.md | Recent searches and saved queries |
            | `workflows.templates` | Wf_TemplatesHeader | 11-workflows.md | Workflows |
            | `fits.recentlyOpened` | RECENTLY OPENED | 04-fits-viewer.md | Opening a file |
            """
        let parsed = ManualModel.sections(coverage: coverage, english: ["Wf_TemplatesHeader": "TEMPLATES"],
                                          modes: ["search", "workflows"])
        XCTAssertEqual(parsed.first, section)
        XCTAssertEqual(parsed.map(\.name), ["Saved Queries", "TEMPLATES"], "by its English; FITS is no screen here")
        XCTAssertNil(parsed.last?.parity)
        XCTAssertEqual(section.place, "search sidePanel")
        XCTAssertTrue(section.onEveryTab)
        XCTAssertFalse(parsed[1].onEveryTab)
        let saved: Set = ["list_saved_queries", "get_saved_query", "save_query", "update_saved_query", "delete_saved_query"]
        XCTAssertEqual(ManualModel.expanded("list/get/save/update/delete_saved_query", known: saved),
                       saved, "the parity table's shorthand, each verb's tool (M007)")
        XCTAssertEqual(ManualModel.expanded("load_saved_search", known: ["load_saved_search"]), ["load_saved_search"])
        XCTAssertEqual(ManualModel.expanded("run/stop_compute", known: []), [], "only tools there")

        let area = ToolMap.Area(id: "queries", title: "Saved Queries", summary: "Save and run queries.", toolCount: 1)
        let run = ToolMap.Entry(name: "run_saved_query", summary: "Runs one.", appID: "search", app: "Search & Archive")
        let list = ToolMap.Entry(name: "list_saved_queries", summary: "Lists them.", appID: "queries", app: "Saved Queries")
        var surface = U4Surface(areas: [area], tools: ["queries": [list], "search": [run]],
                                screens: ["search": "search CADC archive search form"], labels: ["search": "Search"],
                                published: [ToolDefinitionWire(name: "run_saved_query", description: "Runs one.", inputSchema: .object([:])),
                                            ToolDefinitionWire(name: "list_saved_queries", description: "Lists them.", inputSchema: .object([:]))])
        Oracle.calibrate("U4 (a): an area that names no screen") { try U4Checks.areaLeadsToScreen(section, surface) }
        Oracle.calibrate("U4 (c): a section's tool in another area") {
            try U4Checks.toolsInItsArea(section, surface, parity: [])
        }
        XCTAssertNil(U4Checks.walk(from: section.name, to: section, surface), "U4 (d): no words lead to the screen")
        XCTAssertNil(U4Checks.walk(from: section.tag, to: section, surface), "U4 (d): nor from its tag")
        XCTAssertFalse(U4Checks.named(section, among: []), "U4 (b): nothing on screen names it")

        // Wrong answers a step nearer.
        surface.areas = [ToolMap.Area(id: "queries", title: "Saved Queries", summary: "On the Search screen.", toolCount: 1)]
        Oracle.calibrate("U4 (a): an area that names the screen, not where on it") {
            try U4Checks.areaLeadsToScreen(section, surface)
        }
        let row = Self.element(id: "search/row/Saved Queries", name: "Saved Queries", stable: false, item: "Saved Queries")
        let derived = Self.element(id: "Saved Queries", name: "Saved Queries", stable: false)
        let mentioning = Self.element(id: "search.sidePanel.savedQueries.clear", name: "Clear Saved Queries")
        let untitled = Self.element(id: section.tag, name: "Bookmarks")
        XCTAssertFalse(U4Checks.named(section, among: [row, derived, mentioning, untitled]),
                       "U4 (b): a row, a title with no tag, a control that holds the words, the tag without the title")
        let box = Self.element(id: section.tag, name: "Saved Queries")
        XCTAssertFalse(U4Checks.reaches(section, from: section.heading, read: "nothing about it", among: [box]),
                       "U4 (d): a tag no reply names, from the heading")
        XCTAssertFalse(U4Checks.reaches(section, from: section.heading, read: "a query that was saved", among: [box]),
                       "U4 (d): its words out of order, not its title")
        let away = Self.element(id: section.tag, name: "Saved Queries", visible: .null)
        XCTAssertTrue(U4Checks.named(section, among: [away]), "U4 (b) counts what is scrolled away")
        XCTAssertTrue(U4Checks.reaches(section, from: section.name, read: "", among: [away]),
                      "U4 (d): the walker lists what is scrolled away too")

        // Right answers pass.
        surface.areas = [ToolMap.Area(id: "queries", title: "Saved Queries", summary: "Save and run queries.", toolCount: 2,
                                      place: "The Search screen's side panel.")]
        surface.tools = ["queries": [list, ToolMap.Entry(name: "run_saved_query", summary: "Runs one.", appID: "queries",
                                                           app: "Saved Queries")]]
        XCTAssertNil(Oracle.rejection { try U4Checks.areaLeadsToScreen(section, surface) })
        XCTAssertNil(Oracle.rejection { try U4Checks.toolsInItsArea(section, surface, parity: []) })
        XCTAssertEqual(U4Checks.walk(from: section.name, to: section, surface)?.calls.last, "navigate_to search")
        XCTAssertNotNil(U4Checks.walk(from: section.tag, to: section, surface))
        XCTAssertTrue(U4Checks.named(section, among: [box]))
        XCTAssertTrue(U4Checks.reaches(section, from: section.name, read: "", among: [box]))
        XCTAssertTrue(U4Checks.reaches(section, from: section.heading, read: "the box `search.sidePanel.savedQueries`", among: [box]))
        XCTAssertTrue(U4Checks.reaches(section, from: section.heading, read: "its Saved Queries box", among: [box]),
                      "a reply that names its title")
        // (d): the screen's words hold the heading, so the shortest walk reads
        // nothing; one through list_apps names the box, and is the walk.
        let form = ManualSection(name: "Observation", tag: "search.observation", screen: "search", chapter: "02-search.md",
                                 heading: "The search form", parity: nil)
        let observation = Self.element(id: "search.observation", name: "Observation constraints")
        var withForm = surface
        withForm.areas.append(ToolMap.Area(id: "search", title: "Search & Archive", summary: "Find observations.", toolCount: 0,
                                           place: "The Search screen: its form's Observation box."))
        XCTAssertEqual(U4Checks.walk(from: form.heading, to: form, withForm)?.read, "")
        XCTAssertEqual(U4Checks.walk(from: form.heading, to: form, withForm, until: {
            U4Checks.reaches(form, from: form.heading, read: $0, among: [observation])
        })?.calls, ["list_apps", "navigate_to search"])
        withForm.areas.removeLast()
        XCTAssertNil(U4Checks.walk(from: form.heading, to: form, withForm, until: {
            U4Checks.reaches(form, from: form.heading, read: $0, among: [observation])
        }), "U4 (d): no reply names the box")
        // (d), D25 (a): a line that names the screen leads there only if it
        // holds the start, or the section's title. Recent Searches' place
        // names the Search screen; it says nothing of Saved Queries.
        var beside = surface
        beside.areas = [ToolMap.Area(id: "queries", title: "Saved Queries", summary: "Save and run queries.", toolCount: 2),
                        ToolMap.Area(id: "recents", title: "Recent Searches", summary: "Searches run before.", toolCount: 0,
                                     place: "The Search screen's side panel.")]
        XCTAssertNil(U4Checks.walk(from: section.name, to: section, beside),
                     "U4 (d), D25 (a): a line that names the screen, of another section")
        XCTAssertNil(U4Checks.walk(from: section.tag, to: section, beside), "U4 (d), D25 (a): nor from its tag")
        beside.areas[1] = ToolMap.Area(id: "recents", title: "Recent Searches", summary: "Searches run before.", toolCount: 0,
                                       place: "The Search screen's side panel, under Saved Queries.")
        XCTAssertEqual(U4Checks.walk(from: section.heading, to: section, beside)?.calls, ["list_apps", "navigate_to search"],
                       "a line that names the screen and the section's title")

        // (c): a one-word name matches no tool by its name.
        let downloads = ManualSection(name: "Downloads", tag: "research.downloads", screen: "research", chapter: "03-research.md",
                                      heading: "The list", parity: nil)
        let vospace = U4Surface(areas: [ToolMap.Area(id: "downloads", title: "Downloads", summary: "", toolCount: 1)],
                                tools: ["storage": [ToolMap.Entry(name: "download_vospace_file", summary: "", appID: "storage",
                                                                  app: "Storage")]],
                                screens: [:], labels: [:],
                                published: [ToolDefinitionWire(name: "download_vospace_file", description: "", inputSchema: .object([:]))])
        XCTAssertNil(Oracle.rejection { try U4Checks.toolsInItsArea(downloads, vospace, parity: []) })
        Oracle.calibrate("U4 (c): a one-word section's parity tool elsewhere") {
            try U4Checks.toolsInItsArea(downloads, vospace, parity: ["download_vospace_file"])
        }
        XCTAssertTrue(U4Words.holds("searchSidePanel.savedQueries", every: "Saved Queries"))
        XCTAssertFalse(U4Words.holds("No saved queries yet", every: "Saved Queries Run"))
    }

    private static func element(id: String, name: String?, stable: Bool = true, item: String? = nil,
                                visible: CGRect = .zero) -> UIElement {
        UIElement(id: id, stable: stable, kind: .area, name: name, help: nil, enabled: true, closed: false,
                  screen: "search", area: nil, item: item, frame: .zero, visible: visible, window: 0, handle: 0, clips: [])
    }
}

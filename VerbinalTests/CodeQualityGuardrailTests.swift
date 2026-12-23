// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import XCTest
import VerbinalKit
@testable import Verbinal

/// Plan 36, item 0.3: the code keeps its shape as it grows. Each rule
/// starts from the app as it is, its exceptions listed; a list may only
/// shrink. When a test here fails:
/// - a new exception: keep to the rule instead;
/// - "take it off the list": the code now keeps to the rule; remove the entry.
@MainActor
final class CodeQualityGuardrailTests: XCTestCase {

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    /// Each folder is read once for the whole class.
    private static var read: [String: [(path: String, text: String)]] = [:]

    /// Every Swift file under `folders`, by its path from the repository. A file
    /// that cannot be read fails the test: a rule must not pass for not seeing it.
    private static func sources(in folders: [String]) -> [(path: String, text: String)] {
        folders.flatMap { folder -> [(path: String, text: String)] in
            if let known = read[folder] { return known }
            let base = root.appendingPathComponent(folder)
            let found = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?
                .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
            let texts: [(path: String, text: String)] = found.compactMap { url in
                do {
                    return (String(url.path.dropFirst(root.path.count + 1)), try String(contentsOf: url, encoding: .utf8))
                } catch {
                    XCTFail("\(url.path) was not read: \(error)")
                    return nil
                }
            }
            XCTAssertFalse(texts.isEmpty, "no Swift file under \(folder)")
            if texts.count == found.count { read[folder] = texts }
            return texts
        }
    }

    // MARK: - Tools live in their areas

    /// The folders a catalogue area's tools belong in (`Verbinal/<folder>/…`).
    /// Areas with no folder of their own — foundational, navigation, control,
    /// sessions — are not checked.
    static let areaFolders: [String: Set<String>] = [
        "search": ["Search"], "queries": ["Search"],
        "research": ["Research"], "downloads": ["Research"],
        "fits": ["FITSViewer", "Marks"], "cube": ["CubeViewer", "Marks"], "spectra": ["SpecViewer", "Marks"], "analysis": ["RemoteAnalysis"],
        "storage": ["Storage", "StorageSync"],
        "headless": ["BatchJobs", "JobHistory"],
        "discovery": ["ImageDiscovery", "RegistryImages", "CanfarImages"],
        "compute": ["RemoteCompute"],
        "workflows": ["Workflows"],
        "sessionLog": ["AgentSession"],
    ]

    /// Tools that live outside their area: none since plan 36 tier 6. A
    /// tool goes in its area's `MCP/` folder.
    static let toolsOutsideTheirArea: Set<String> = []

    func testEveryToolLivesInItsArea() {
        let sources = Self.sources(in: ["Verbinal"])
        var outside: [String] = []
        for tool in Set(AppState().makeAgentTools().map(\.name)) {
            guard let folders = Self.areaFolders[AIGuideCatalog.categoryID(forTool: tool)] else { continue }
            let defining = sources.filter { $0.text.contains("name: \"\(tool)\"") }
                .map { $0.path.split(separator: "/").dropFirst().first.map(String.init) ?? "" }
            // An alias or a name the scan cannot see is not judged.
            guard !defining.isEmpty, !defining.contains(where: folders.contains) else { continue }
            outside.append(tool)
        }
        let new = Set(outside).subtracting(Self.toolsOutsideTheirArea).sorted()
        XCTAssertEqual(new, [], "a tool outside its area's folder: put it in the area's MCP/ folder")
        let moved = Self.toolsOutsideTheirArea.subtracting(outside).sorted()
        XCTAssertEqual(moved, [], "now in its area: take it off toolsOutsideTheirArea")
    }

    // MARK: - Files keep to their size

    static let budget = 600

    /// Files over the budget today, each with its size as a ceiling: it may
    /// shrink, never grow. Shrink only.
    static let overBudget: [String: Int] = [
        "Verbinal/ViewModels/AppState.swift": 737,
    ]

    func testFilesKeepToTheirBudget() {
        var problems: [String] = []
        var over: Set<String> = []
        for (path, text) in Self.sources(in: ["Verbinal", "shared/VerbinalKit/Sources"]) {
            // A last line without a newline is a line too.
            let lines = text.utf8.reduce(0) { $1 == UInt8(ascii: "\n") ? $0 + 1 : $0 }
                + (text.isEmpty || text.hasSuffix("\n") ? 0 : 1)
            guard lines > Self.budget else { continue }
            over.insert(path)
            if let ceiling = Self.overBudget[path] {
                if lines > ceiling { problems.append("\(path) grew to \(lines) lines (ceiling \(ceiling)): split it") }
            } else {
                problems.append("\(path) is \(lines) lines, over \(Self.budget): split it by job")
            }
        }
        for path in Self.overBudget.keys where !over.contains(path) {
            problems.append("\(path) is within \(Self.budget) lines now, or gone: take it off overBudget")
        }
        XCTAssertEqual(problems, [])
    }

    // MARK: - Words a person reads are in the catalogue (QA 82, G6)

    /// `Text("…" + "…")` is a String, not a key: shown as written, in
    /// English on a French Mac — eight Settings footers were. One literal,
    /// or String(localized:), is looked up.
    func testNoTextIsBuiltByJoiningLiterals() throws {
        let joined = try NSRegularExpression(pattern: #"Text\("[^"\n]*"\s*\+"#)
        var found: [String] = []
        for (path, text) in Self.sources(in: ["Verbinal"]) {
            let range = NSRange(text.startIndex..., in: text)
            for match in joined.matches(in: text, range: range) {
                let line = text[..<Range(match.range, in: text)!.lowerBound].filter { $0 == "\n" }.count + 1
                found.append("\(path):\(line)")
            }
        }
        XCTAssertEqual(found, [], "join the words into one literal, or use String(localized:)")
    }

    // MARK: - Loose state flags (plan 38)

    /// The loose flags plan 38 replaced (47 when it began, 2026-10-13): a
    /// new one is a state written by hand — use Phase or a Machine.
    static let looseFlags = ["isLoading", "errorMessage", "hasError", "loadError", "lastError", "statusMessage", "isBusy"]

    /// The few left, each with why it is not a state to replace.
    static let looseFlagsKept: [String: String] = [
        "Verbinal/ViewModels/AppState.swift statusMessage": "the toolbar's caption: a line of text, read from the sign-in",
        "Verbinal/ViewModels/AuthLifecycleController.swift statusMessage": "the toolbar's caption as the sign-in words it",
        "Verbinal/Storage/ViewModels/StorageBrowserModel.swift statusMessage": "the status line: progress and outcomes in words",
        "Verbinal/Storage/ViewModels/StorageBrowserModel.swift isBusy": "a read of three regions — the listing, a transfer, a delete",
        "Verbinal/CubeViewer/Render/CubeVolumeRenderer.swift lastError": "the Metal renderer's own report, which the cube's volume path takes in",
        "Verbinal/iOS/Portal/Views/iOSSessionRow.swift isBusy": "given by the Portal: an action on this session is under way",
    ]

    func testLooseStateFlagsAreGoneOrKeptForAReason() throws {
        var found: Set<String> = []
        var problems: [String] = []
        let patterns = try Self.looseFlags.map {
            (flag: $0, pattern: try NSRegularExpression(pattern: "\\bvar\\s+\($0)\\b"))
        }
        for (path, text) in Self.sources(in: ["Verbinal"]) {
            for (flag, pattern) in patterns {
                guard pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil else { continue }
                let key = "\(path) \(flag)"
                found.insert(key)
                if Self.looseFlagsKept[key] == nil {
                    problems.append("\(key): a loose state flag — use Phase or a Machine (plan 38), or keep it here with why")
                }
            }
        }
        for key in Self.looseFlagsKept.keys where !found.contains(key) {
            problems.append("\(key) is gone: take it off looseFlagsKept")
        }
        XCTAssertEqual(problems.sorted(), [])
    }

    // MARK: - Every result goes through ResultDestination

    /// Files that place a file on the Mac that is not a result to send: a
    /// download of a file already in storage, a session log (the device's),
    /// the Research bundle (its own upload choice), and the folder itself.
    static let placesNotAResult: Set<String> = [
        "Verbinal/Helpers/DownloadsFolder.swift", "Verbinal/Storage/MCP/VOSpaceWriteTools.swift",
        "Verbinal/AgentSession/MCP/SessionLogWriteTools.swift", "Verbinal/Research/MCP/AppState+ResearchTools.swift",
    ]

    /// Plan 36 4.1: a result kept on the Mac goes to the person's storage
    /// too when they choose — so each place that keeps one says so to
    /// `ResultDestination`, or writes it through what does (`FigureFile`,
    /// `DownloadPlacement`).
    func testEveryResultGoesThroughResultDestination() {
        var unsaid: [String] = []
        for (path, text) in Self.sources(in: ["Verbinal"]) where !Self.placesNotAResult.contains(path) {
            guard text.contains("DownloadsFolder.move(") || text.contains("DownloadsFolder.timestampedURL(") else { continue }
            let says = ["ResultDestination.shared.kept(", "FigureFile.write(", "DownloadPlacement.place("].contains { text.contains($0) }
            if !says { unsaid.append(path) }
        }
        XCTAssertEqual(unsaid.sorted(), [], "a result kept on the Mac: tell ResultDestination (plan 36 4.1)")
    }

    // MARK: - One folder for Verbinal's files (plan 40)

    /// Where Application Support is asked for but through `AppSupport`, and why.
    static let applicationSupportKept: [String: String] = [
        "shared/VerbinalKit/Sources/MCPCore/SocketSidecar.swift":
            "the socket's address, where the relay looks for it at fixed paths; a test host never writes it (plan 36 Q2)",
    ]

    /// A selectable Text given its own accessibilityLabel sends SwiftUI round
    /// a loop until the stack runs out, the moment anything reads its label —
    /// list_ui_targets on Settings ▸ MCP Clients killed the app (2026-11-21;
    /// SettingsReadTests). Its words are its name already.
    func testNoSelectableTextIsGivenItsOwnLabel() {
        var found: [String] = []
        for (path, text) in Self.sources(in: ["Verbinal"]) {
            found += Self.labelledSelectableText(in: text).map { "\(path):\($0)" }
        }
        XCTAssertEqual(found, [], "a selectable Text's words are its name: no accessibilityLabel on it")
    }

    /// The lines giving an `accessibilityLabel` in the modifier chain of a
    /// selectable Text — before it, after it or on its line.
    static func labelledSelectableText(in text: String) -> [Int] {
        let lines = text.components(separatedBy: "\n")
        let code = lines.map { line -> String in
            let bare = line.replacingOccurrences(of: #""(\\.|[^"\\])*""#, with: "\"\"", options: .regularExpression)
            return String(bare.components(separatedBy: "//")[0]).trimmingCharacters(in: .whitespaces)
        }
        // How many more brackets a line opens than it closes.
        let balance = code.map { line in
            line.reduce(0) { "([{".contains($1) ? $0 + 1 : ")]}".contains($1) ? $0 - 1 : $0 }
        }
        var found: [Int] = []
        for (index, line) in lines.enumerated() where line.contains(".textSelection(.enabled)") {
            // Back to what the modifiers are on: past "." lines, and into
            // brackets closed there and opened above.
            var first = index, closed = balance[index]
            while first > 0, closed < 0 || code[first].hasPrefix(".") {
                first -= 1
                closed += balance[first]
            }
            var last = index, open = balance[first...index].reduce(0, +)
            while last + 1 < lines.count, open > 0 || code[last + 1].hasPrefix(".") {
                last += 1
                open += balance[last]
            }
            found += (first...last).filter { code[$0].contains(".accessibilityLabel(") }.map { $0 + 1 }
        }
        return found
    }

    /// The reading above sees a label wherever it is in the chain (calibration).
    func testALabelIsFoundBeforeAndAfterTheSelection() {
        XCTAssertEqual(Self.labelledSelectableText(in: """
            Text("a")
                .accessibilityLabel("b")
                .textSelection(.enabled)
            """), [2])
        XCTAssertEqual(Self.labelledSelectableText(in: """
            Text("a")
                .textSelection(.enabled)
                .help(String(
                    localized: "c"))
                .accessibilityLabel("b")
            """), [5])
        XCTAssertEqual(Self.labelledSelectableText(in: """
            Text("a").textSelection(.enabled).accessibilityLabel("b")
            """), [1])
        XCTAssertEqual(Self.labelledSelectableText(in: """
            Button("x") {}
                .accessibilityLabel("b")
            Text("a")
                .textSelection(.enabled)
            """), [])
    }

    func testOnlyAppSupportAsksForApplicationSupport() {
        let asking = Self.sources(in: ["Verbinal", "shared/VerbinalKit/Sources", "VerbinalTests", "shared/VerbinalKit/Tests"])
            .filter { $0.text.contains(".applicationSupport" + "Directory") }.map(\.path)
            .filter { !$0.hasSuffix("Storage/AppSupport.swift") && Self.applicationSupportKept[$0] == nil }
        XCTAssertEqual(asking.sorted(), [], "Application Support through AppSupport.directory, so a test run keeps its files to itself (plan 40)")
    }

    func testATestRunKeepsItsFilesToItself() {
        XCTAssertTrue(AppSupport.isTestHost)
        XCTAssertNotEqual(AppSupport.directory.standardizedFileURL.path, AppSupport.realDirectory.standardizedFileURL.path)
        XCTAssertTrue(AppSupport.directory.path.contains("VerbinalTestRuns"), AppSupport.directory.path)
    }

    // MARK: - Every store is synced, the device's, or kept in its place

    /// Synced through CANFAR storage when the person chooses (plan 34 V, 36
    /// tier 3): Research and its notes, saved and recent searches, guides
    /// for assistants, compute runs, job history, added images, recent
    /// launches and Portal defaults.
    static let synced: Set<String> = [
        "observation", "note", "noteTag", "saved_queries.json", "recent_searches.json",
        "aiGuideTool", "aiToolOverride", "compute_runs.json", "job_history.json", "user_images.json",
        "recent_launches.json", "portal_settings.json", "bookmarks.json", "marks.json",
    ]
    /// Never synced: an assistant's sessions on this Mac, caches, indexes,
    /// the app's own bookkeeping — the jobs launched and not yet ended,
    /// whose records sync once they end — and the notes file read once into
    /// the database.
    static let deviceOnly: Set<String> = [
        "agent_activity.json", "assistant_made.json", "pending_proposals.json", "job_launches.json",
        "file_origins.json", "result_uploads.json",
        // Spec Viewer's projects on this Mac: its id, storage projects as last
        // read, bookmarks. The projects themselves are kept in their place —
        // the person's storage or this Mac — not as a sync collection (plan 55 1.3).
        "spec_projects.json",
        // What a check found of each compute image, for this account's
        // sessions: checked again, never synced (plan 55 2.4).
        "compute_env_reports.json",
        // The compute images sessions ran on, to go back to one: this Mac's,
        // as the person chose (2026-11-10); a sync kind later, if they want.
        "compute_images.json",
        "archiveObservation", "portal_image_cache.json", "meta", "noteSearch", "observation_notes.json",
    ]
    /// The person's work kept where they chose (plan 55 1.3, the third
    /// answer): in their CANFAR storage first, else on this Mac; read and
    /// written there by revision, not a sync collection.
    static let keptInPlace: Set<String> = ["project.json"]
    /// The person's work not yet synced. Shrink only: everything is, since
    /// plan 36 tier 5 — a new store says which it is.
    static let notSyncedYet: Set<String> = []

    func testEveryStoreIsSyncedOrTheDevices() {
        let text = Self.sources(in: ["Verbinal"]).map(\.text).joined(separator: "\n")
        var found: Set<String> = []
        for pattern in [#"fileName: (?:String = )?"([^"]+\.json)""#, #"static let fileName = "([^"]+\.json)""#,
                        #"create\((?:virtualTable|table): "([A-Za-z]+)""#] {
            let regex = try! NSRegularExpression(pattern: pattern)
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let range = Range(match.range(at: 1), in: text) { found.insert(String(text[range])) }
            }
        }
        XCTAssertGreaterThan(found.count, 15, "the scan finds the stores")
        let lists = [Self.synced, Self.deviceOnly, Self.keptInPlace, Self.notSyncedYet]
        let listed = lists.reduce(Set<String>()) { $0.union($1) }
        XCTAssertEqual(found.subtracting(listed).sorted(), [], "a new store: say whether it is synced, the device's, or kept in its place")
        XCTAssertEqual(listed.subtracting(found).sorted(), [], "gone: take it off its list")
        XCTAssertEqual(lists.map(\.count).reduce(0, +), listed.count, "a store is in one list only")
    }

    // MARK: - One store over each file

    /// Stores made once for each feature, each over keys of its own: the
    /// registry sign-in of Image Discovery and of AI Compute.
    static let madePerFeature: Set<String> = ["RegistryCredentialsStore"]

    /// Each store is made once in the app and handed round. Two over one
    /// file each keep a copy, and the last to write drops the other's:
    /// list_recent_launches had its own Recent Launches, read once, and an
    /// assistant's launches went to a third (the live check of plan 42).
    func testEachStoreIsMadeOnce() {
        let regex = try! NSRegularExpression(pattern: #"\b([A-Z][A-Za-z]*Store)\("#)
        var made: [String: [String]] = [:]
        for (path, text) in Self.sources(in: ["Verbinal"]) {
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let range = Range(match.range(at: 1), in: text) else { continue }
                let type = String(text[range])
                // These read UserDefaults on every call: they keep no copy.
                if type.hasPrefix("UserDefaults") { continue }
                made[type, default: []].append(path)
            }
        }
        XCTAssertGreaterThan(made.count, 10, "the scan finds the stores")
        let twice = made.filter { $0.value.count > 1 }
        XCTAssertEqual(twice.filter { !Self.madePerFeature.contains($0.key) }.mapValues { $0.sorted() }, [:],
                       "make it once and pass it")
        XCTAssertEqual(Self.madePerFeature.subtracting(twice.keys).sorted(), [], "made once now: take it off madePerFeature")
    }

    // MARK: - Symbols are drawn (plan 95 P14)

    /// A symbol the code names, and where. `systemOnly`: written at `systemImage:`, `systemName:` or
    /// `systemSymbolName:`, which draw only the system's. Elsewhere (`symbol:`, `icon:`, or what a
    /// property named for its icon or symbol returns) it may reach `Image(symbol:)`, which draws one
    /// of the app's own assets when the system has none.
    struct NamedSymbol: Equatable {
        let name: String
        let place: String
        let systemOnly: Bool
    }

    static func namedSymbols(in sources: [(path: String, text: String)]) -> [NamedSymbol] {
        let literal = #""([^"\\\n]+)""#
        let systemOnly = try! NSRegularExpression(pattern: #"\b(?:systemImage|systemName|systemSymbolName):\s*"# + literal)
        let either = try! NSRegularExpression(pattern: #"\b(?:symbol|icon|iconName|symbolName):\s*"# + literal)
        let property = try! NSRegularExpression(
            pattern: #"\b(?:var|func)\s+(\w*(?:[Ii]con|[Ss]ymbol|systemImage)\w*)\b[^{\n]*?(?::|->)\s*String\s*\{"#)
        let quoted = try! NSRegularExpression(pattern: literal)
        var found: [NamedSymbol] = []
        for (path, text) in sources {
            let ns = text as NSString
            let all = NSRange(location: 0, length: ns.length)
            func place(_ at: Int) -> String { "\(path):\(ns.substring(to: at).filter { $0 == "\n" }.count + 1)" }
            for (regex, only) in [(systemOnly, true), (either, false)] {
                for match in regex.matches(in: text, range: all) {
                    found.append(NamedSymbol(name: ns.substring(with: match.range(at: 1)),
                                             place: place(match.range.location), systemOnly: only))
                }
            }
            for match in property.matches(in: text, range: all) {
                // The property's body, to its closing brace.
                var depth = 1, end = match.range.upperBound
                while end < ns.length, depth > 0 {
                    switch ns.character(at: end) {
                    case 0x7B: depth += 1
                    case 0x7D: depth -= 1
                    default: break
                    }
                    end += 1
                }
                let body = ns.substring(with: NSRange(location: match.range.upperBound,
                                                      length: end - match.range.upperBound))
                // A property named for `systemImage:` draws only the system's.
                let declared = ns.substring(with: match.range(at: 1))
                let only = declared.contains("systemImage") || declared.contains("systemName")
                    || declared.contains("systemSymbol")
                var rowStart = match.range.upperBound
                for row in body.components(separatedBy: "\n") {
                    let returned = afterCasePattern(row) as NSString
                    for name in quoted.matches(in: returned as String, range: NSRange(location: 0, length: returned.length)) {
                        found.append(NamedSymbol(name: returned.substring(with: name.range(at: 1)),
                                                 place: place(rowStart), systemOnly: only))
                    }
                    rowStart += (row as NSString).length + 1
                }
            }
        }
        return found
    }

    /// What a `case` returns, not what it matches: `row` past its pattern's colon, or whole.
    static func afterCasePattern(_ row: String) -> String {
        let trimmed = row.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("case ") || trimmed.hasPrefix("default:") else { return row }
        var quoted = false
        for index in trimmed.indices {
            switch trimmed[index] {
            case "\"": quoted.toggle()
            case ":" where !quoted: return String(trimmed[trimmed.index(after: index)...])
            default: break
            }
        }
        return ""
    }

    /// The app's own symbols and images, which `Image(symbol:)` draws when the system has none.
    static var ownImages: Set<String> {
        let assets = root.appendingPathComponent("Verbinal/Assets.xcassets")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: assets.path)) ?? []
        return Set(names.filter { $0.hasSuffix(".symbolset") || $0.hasSuffix(".imageset") }
            .map { ($0 as NSString).deletingPathExtension })
    }

    /// The release each symbol came in, from Apple's list beside the symbols: per platform, by name.
    static func symbolReleases() throws -> [String: [String: String]] {
        let url = URL(fileURLWithPath: "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/name_availability.plist")
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any]
        let years = try XCTUnwrap(plist?["symbols"] as? [String: String])
        let releases = try XCTUnwrap(plist?["year_to_release"] as? [String: [String: String]])
        return years.compactMapValues { releases[$0] }
    }

    /// The least macOS and iOS the app runs on, from `project.yml`.
    static func deploymentTargets() throws -> [String: String] {
        let yml = try String(contentsOf: root.appendingPathComponent("project.yml"), encoding: .utf8)
        var targets: [String: String] = [:]
        for platform in ["macOS", "iOS"] {
            let regex = try NSRegularExpression(pattern: "\\n\\s+\(platform): \"([0-9.]+)\"")
            let match = try XCTUnwrap(regex.firstMatch(in: yml, range: NSRange(yml.startIndex..., in: yml)))
            targets[platform] = String(yml[Range(match.range(at: 1), in: yml)!])
        }
        return targets
    }

    static func isLater(_ version: String, than floor: String) -> Bool {
        let a = version.split(separator: ".").compactMap { Int($0) }, b = floor.split(separator: ".").compactMap { Int($0) }
        for i in 0..<max(a.count, b.count) where (i < a.count ? a[i] : 0) != (i < b.count ? b[i] : 0) {
            return (i < a.count ? a[i] : 0) > (i < b.count ? b[i] : 0)
        }
        return false
    }

    /// The reading finds what is drawn, not what is matched: a name at `systemImage:`, and what an
    /// icon property returns, never the file extensions its cases match (calibration).
    func testTheSymbolReadingFindsWhatIsDrawn() {
        let source = """
            Label("Remove", systemImage: "no.such.symbol")
            Row(icon: "robot")
            var icon: String {
                switch fileExtension {
                case "fits", "fit": return "star.circle"
                case .notebook: "doc.text"
                default: return "doc"
                }
            }
            """
        let found = Self.namedSymbols(in: [("Probe.swift", source)])
        XCTAssertEqual(found.map(\.name), ["no.such.symbol", "robot", "star.circle", "doc.text", "doc"])
        XCTAssertEqual(found.map(\.systemOnly), [true, false, false, false, false])
        XCTAssertEqual(found.map(\.place), [1, 2, 5, 6, 7].map { "Probe.swift:\($0)" }, "each at its own line")
        let drawn = Self.namedSymbols(in: [("Probe.swift", "var systemImage: String { \"robot\" }")])
        XCTAssertEqual(drawn.map(\.systemOnly), [true], "what `systemImage:` is given draws no asset of the app's")
        XCTAssertNil(NSImage(systemSymbolName: "no.such.symbol", accessibilityDescription: nil), "a wrong name is caught")
        XCTAssertTrue(Self.ownImages.contains("robot"), "the app's own are found")
    }

    /// Every symbol the code names is drawn, on every macOS and iOS the app runs on. A name the system
    /// lacks draws nothing; SwiftUI only logs "No symbol named … found in system symbol set". Found
    /// 2026-12-16 (P14): Research's Remove File…, the file browser's ask for a folder, About in Settings.
    func testEverySymbolTheCodeNamesIsDrawn() throws {
        let named = Self.namedSymbols(in: Self.sources(in: ["Verbinal"]))
        XCTAssertGreaterThan(named.count, 150, "the reading finds the code's symbols")
        let own = Self.ownImages
        let missing = named.filter { symbol in
            NSImage(systemSymbolName: symbol.name, accessibilityDescription: nil) == nil
                && (symbol.systemOnly || !own.contains(symbol.name))
        }
        XCTAssertEqual(missing.map { "\($0.place): \($0.name)" }, [], "no such symbol: nothing is drawn")
        let releases = try Self.symbolReleases(), floors = try Self.deploymentTargets()
        var late: [String] = []
        for symbol in named {
            for (platform, floor) in floors.sorted(by: { $0.key < $1.key }) {
                if let came = releases[symbol.name]?[platform], Self.isLater(came, than: floor) {
                    late.append("\(symbol.place): \(symbol.name), \(platform) \(came)")
                }
            }
        }
        XCTAssertEqual(late, [], "came after the least macOS or iOS the app runs on: nothing is drawn there")
    }
}

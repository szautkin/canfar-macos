// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import XCTest

/// Plan 69: Spec Viewer is a viewer, and Remote Analysis has the analyses and
/// the projects. The viewer's files — Spec Viewer's, and the workspace and
/// charts both tiles use — name no analysis and no project: what they name of
/// either today is listed here, file by file, and the list may only shrink.
final class ArchitectureBoundaryTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

    /// The viewer's folders: Spec Viewer, and what both tiles share.
    static let viewerFolders = ["Verbinal/SpecViewer", "Verbinal/SpecWorkspace", "Verbinal/SpectrumCharts"]

    /// The names only Remote Analysis may say: the analyses' and the projects' types and state, a
    /// name inside an identifier too (`makeAnalysisTools`).
    static let remoteAnalysisNames = try! NSRegularExpression(pattern: #"""
        \w*([Aa]nalys|SpecProject|ProjectRunLog|ProjectPlace|ProjectSession|ProjectMember|DeleteProject|project[A-Z]|newProject|[Gg]etReady|CanfarEngine|CanfarChip|ComputeEnvironment|ComputeAnalyses|[Rr]esultOverlay)\w*|\bprojects\b
        """#.trimmingCharacters(in: .whitespacesAndNewlines))

    /// What each viewer file names of them (plan 69 phase 0, 2026-11-17): nothing since phase 8. Shrink
    /// only: a name added fails, and so does one no longer said.
    static let allowed: [String: Set<String>] = [:]

    /// Each Swift file under `folder`, by its path from the repository's root, comments left out.
    static func swiftFiles(in folder: String) throws -> [(path: String, code: String)] {
        let base = root.appendingPathComponent(folder)
        let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        return try files.map { url in
            let code = withoutComments(try String(contentsOf: url, encoding: .utf8))
            return (String(url.path.dropFirst(root.path.count + 1)), code)
        }.sorted { $0.path < $1.path }
    }

    /// `text` without its `//` and `/* */` comments; a string's own `//`, as in a URL, stays.
    static func withoutComments(_ text: String) -> String {
        // Strings first, so that what looks like a comment inside one is read as the string.
        // A raw string of several lines before one of one line: `#"""` begins as `#"` does.
        let pattern = ##"(#"""(?s:.*?)"""#|#"(?s:.*?)"#|"""(?s:.*?)"""|"(?:\\.|[^"\\\n])*")|//[^\n]*|/\*(?s:.*?)\*/"##
        return text.replacingOccurrences(of: pattern, with: "$1", options: .regularExpression)
    }

    /// Each viewer file's Swift, comments left out, and what it names of Remote Analysis's.
    static func viewerNames() throws -> [String: Set<String>] {
        var found: [String: Set<String>] = [:]
        for folder in viewerFolders {
            let files = try swiftFiles(in: folder)
            XCTAssertFalse(files.isEmpty, "\(folder) is there to be read")
            for (path, code) in files {
                let names = Set(remoteAnalysisNames.matches(in: code, range: NSRange(code.startIndex..., in: code))
                    .compactMap { Range($0.range, in: code).map { String(code[$0]) } })
                if !names.isEmpty { found[path] = names }
            }
        }
        return found
    }

    func testTheViewerNamesNoAnalysisAndNoProject() throws {
        let found = try Self.viewerNames()
        var added: [String] = [], gone: [String] = []
        for (path, names) in found.sorted(by: { $0.key < $1.key }) {
            let more = names.subtracting(Self.allowed[path] ?? [])
            if !more.isEmpty { added.append("\(path): \(more.sorted().joined(separator: ", "))") }
        }
        for (path, names) in Self.allowed.sorted(by: { $0.key < $1.key }) {
            let unused = names.subtracting(found[path] ?? [])
            if !unused.isEmpty { gone.append("\(path): \(unused.sorted().joined(separator: ", "))") }
        }
        let now = found.sorted { $0.key < $1.key }
            .map { "        \"\($0.key)\": [\($0.value.sorted().map { "\"\($0)\"" }.joined(separator: ", "))]," }
            .joined(separator: "\n")
        XCTAssertEqual(added, [], "a viewer file names an analysis or a project: it belongs to Remote Analysis (plan 69).\nWhat the viewer names now:\n\(now)")
        XCTAssertEqual(gone, [], "no longer named: take it off `allowed`, which only shrinks.\nWhat the viewer names now:\n\(now)")
    }

    /// What the chart may not name (plan 69 phase 2): a tile's model, the app's state, a
    /// source of a tile's list, a tile's control ids. It takes a `SpectrumChartModel` and values.
    static let tileNames = try! NSRegularExpression(pattern: #"""
        \b(SpecViewerModel|RemoteAnalysis\w*|AppState|appState|SpecSource|SpecImage|SpecPhotometry|SpecItem)\b|"spec\.
        """#.trimmingCharacters(in: .whitespacesAndNewlines))

    /// The chart is below both tiles: it names neither, nor an analysis or a project. No allowlist.
    func testTheChartNamesNoTileAndNoAnalysis() throws {
        var found: [String] = []
        let files = try Self.swiftFiles(in: "Verbinal/SpectrumCharts")
        for (path, code) in files {
            let names = [Self.tileNames, Self.remoteAnalysisNames].flatMap { pattern in
                pattern.matches(in: code, range: NSRange(code.startIndex..., in: code))
                    .compactMap { Range($0.range, in: code).map { String(code[$0]) } }
            }
            if !names.isEmpty { found.append("\(path): \(Set(names).sorted().joined(separator: ", "))") }
        }
        XCTAssertFalse(files.isEmpty, "the chart's folder is there")
        XCTAssertEqual(found, [], "the chart takes a SpectrumChartModel and values (plan 69)")
    }

    func testCommentsGoAndStringsStay() {
        let code = """
            let url = "https://host/a" // SpecProject
            /* two
               lines */ let b = ProjectSession()
            """
        let read = Self.withoutComments(code)
        XCTAssertTrue(read.contains("\"https://host/a\""), read)
        XCTAssertTrue(read.contains("let b = ProjectSession()"), read)
        XCTAssertFalse(read.contains("SpecProject"), read)
        XCTAssertFalse(read.contains("two"), read)
    }

    /// The scan finds what it looks for: the analyses' own files are full of it.
    func testTheScanFindsTheNames() throws {
        let inspector = Self.root.appendingPathComponent("Verbinal/RemoteAnalysis/Analyses/AnalysisInspector.swift")
        let text = try String(contentsOf: inspector, encoding: .utf8)
        XCTAssertGreaterThan(Self.remoteAnalysisNames.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)), 20)
        // Every analysis and project file is Remote Analysis's (plan 69 phases 6, 7): none is in a viewer's folder.
        let scanned = try Self.viewerFolders.flatMap { try Self.swiftFiles(in: $0).map(\.path) }
        XCTAssertTrue(scanned.contains("Verbinal/SpecViewer/Views/SpecViewerRootView.swift"), "the viewer's root is scanned")
        XCTAssertFalse(scanned.contains { $0.contains("/Analyses/") || $0.contains("/Projects/") || $0.contains("AnalysisFormTool") })
    }
}

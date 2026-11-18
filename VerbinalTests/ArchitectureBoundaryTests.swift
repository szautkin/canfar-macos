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

    /// What is the analyses' and the projects' while it still sits in Spec Viewer's folder: not the viewer.
    /// Their tools, until they move to Remote Analysis's `MCP/` in phase 7 (the rest moved in phase 6).
    static let analysisSide = try! NSRegularExpression(pattern: #"""
        ^Verbinal/SpecViewer/MCP/(Analysis\w*|AppState\+AnalysisTools|ComputeEnvTools|SuggestAnalysisImagesTool|SpecProjectTools|ProjectMemberTools|DeleteProjectTool)\.swift$
        """#.trimmingCharacters(in: .whitespacesAndNewlines))

    /// The names only Remote Analysis may say: the analyses' and the projects' types and state, a
    /// name inside an identifier too (`makeAnalysisTools`).
    static let remoteAnalysisNames = try! NSRegularExpression(pattern: #"""
        \w*([Aa]nalys|SpecProject|ProjectRunLog|ProjectPlace|ProjectSession|ProjectMember|DeleteProject|project[A-Z]|newProject|[Gg]etReady|CanfarEngine|CanfarChip|ComputeEnvironment|ComputeAnalyses|[Rr]esultOverlay)\w*|\bprojects\b
        """#.trimmingCharacters(in: .whitespacesAndNewlines))

    /// What each viewer file names of them today (plan 69 phase 0, 2026-11-17). Shrink only: a name
    /// added fails, and so does one no longer said — take it off, so the list says where the work is.
    static let allowed: [String: Set<String>] = [
        // `projectSession`, `RemoteAnalysisModel`: the project and the side pane it already named, at their new address
        // (phase 4); they leave with the tools' split in phase 7.
        // `makeAnalysisViewTools`, `set_analysis_view`, "Remote Analysis": the twins registered with the viewer's tools, and
        // set_spec_view's refusal of a pane naming its twin (phase 5); the registration splits in phase 7.
        "Verbinal/SpecViewer/MCP/AppState+SpecTools.swift": ["Analysis", "AnalysisInspectorModel", "RemoteAnalysisModel", "analyses", "analysesPart", "analysis", "get_analysis_run", "list_analysis_runs", "makeAnalysisTools", "makeAnalysisViewTools", "makeProjectMemberTools", "makeSpecProjectTools", "projectSession", "projects", "set_analysis_view"],
        "Verbinal/SpecViewer/MCP/ExportSpectrumTool.swift": ["makeAnalysisAppliers", "makeProjectMemberAppliers", "makeSpecProjectAppliers"],
        "Verbinal/SpecViewer/MCP/SpecImageTool.swift": ["resultOverlay"],
        // `RemoteAnalysisModel`: the side pane's choice, which the one snapshot says for `get_analysis_view` (phases 4–5);
        // it splits with the tools in phase 7.
        "Verbinal/SpecViewer/MCP/SpecViewSnapshot.swift": ["AnalysisInspectorModel", "RemoteAnalysisModel", "analysesPart"],
        // "Remote Analysis": open_spectrum's addToProject saying where it adds (phase 5); it moves to add_to_project in phase 7.
        "Verbinal/SpecViewer/MCP/SpecViewerTools.swift": ["Analysis", "analyses", "analysesPart", "list_analysis_runs"],
        "Verbinal/SpecWorkspace/Views/SpecItemViews.swift": ["analyses"],
    ]

    /// Each Swift file under `folder`, by its path from the repository's root, comments left out.
    static func swiftFiles(in folder: String) -> [(path: String, code: String)] {
        let base = root.appendingPathComponent(folder)
        let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        return files.compactMap { url in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            let code = text.split(separator: "\n", omittingEmptySubsequences: false)
                .map { line in line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? String(line) }
                .joined(separator: "\n")
            return (String(url.path.dropFirst(root.path.count + 1)), code)
        }.sorted { $0.path < $1.path }
    }

    /// Each viewer file's Swift, comments left out, and what it names of Remote Analysis's.
    static func viewerNames() -> [String: Set<String>] {
        var found: [String: Set<String>] = [:]
        for folder in viewerFolders {
            for (path, code) in swiftFiles(in: folder)
            where analysisSide.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)) == nil {
                let names = Set(remoteAnalysisNames.matches(in: code, range: NSRange(code.startIndex..., in: code))
                    .compactMap { Range($0.range, in: code).map { String(code[$0]) } })
                if !names.isEmpty { found[path] = names }
            }
        }
        return found
    }

    func testTheViewerNamesNoAnalysisAndNoProject() {
        let found = Self.viewerNames()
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
    func testTheChartNamesNoTileAndNoAnalysis() {
        var found: [String] = []
        for (path, code) in Self.swiftFiles(in: "Verbinal/SpectrumCharts") {
            let names = [Self.tileNames, Self.remoteAnalysisNames].flatMap { pattern in
                pattern.matches(in: code, range: NSRange(code.startIndex..., in: code))
                    .compactMap { Range($0.range, in: code).map { String(code[$0]) } }
            }
            if !names.isEmpty { found.append("\(path): \(Set(names).sorted().joined(separator: ", "))") }
        }
        XCTAssertFalse(Self.swiftFiles(in: "Verbinal/SpectrumCharts").isEmpty, "the chart's folder is there")
        XCTAssertEqual(found, [], "the chart takes a SpectrumChartModel and values (plan 69)")
    }

    /// The scan finds what it looks for: the analyses' own files are full of it.
    func testTheScanFindsTheNames() throws {
        let inspector = Self.root.appendingPathComponent("Verbinal/RemoteAnalysis/Analyses/AnalysisInspector.swift")
        let text = try String(contentsOf: inspector, encoding: .utf8)
        XCTAssertGreaterThan(Self.remoteAnalysisNames.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text)), 20)
        let tool = "Verbinal/SpecViewer/MCP/AnalysisFormTool.swift", viewer = "Verbinal/SpecViewer/Views/SpecViewerRootView.swift"
        XCTAssertNotNil(Self.analysisSide.firstMatch(in: tool, range: NSRange(tool.startIndex..., in: tool)), "an analysis tool is not the viewer")
        XCTAssertNil(Self.analysisSide.firstMatch(in: viewer, range: NSRange(viewer.startIndex..., in: viewer)), "the viewer's root is")
    }
}

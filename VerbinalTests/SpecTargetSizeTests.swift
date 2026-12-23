// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import VerbinalKit
import XCTest
@testable import Verbinal

/// Plan 59 3.4 (U12): the plot's "?" was 11 × 11 pt, the marks' ‹ › 6 × 10.
/// No control of Spec Viewer or of Remote Analysis is under 20 × 20 pt of
/// hit area, read from a real window as an assistant's `list_ui_targets`
/// reads it.
@MainActor
final class SpecTargetSizeTests: XCTestCase {
    static let smallest: CGFloat = 20

    /// A Jy spectrum with an emission line, in a folder of its own.
    private func vega() throws -> (folder: URL, url: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("targets-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var text = "wavelength [Angstrom],flux [Jy],err\n"
        for step in 0...200 { text += "\(6500 + step),\(1 + (step == 100 ? 2 : 0)),0.1\n" }
        let url = folder.appendingPathComponent("vega.csv")
        try Data(text.utf8).write(to: url)
        return (folder, url)
    }

    /// `view` in a window, read as `list_ui_targets` reads it once two reads
    /// a moment apart agree and controls under `prefix` are among them.
    private func snapshot(_ view: some View, _ state: AppState, _ prefix: String, width: CGFloat = 1162) async throws -> (UISnapshot, NSRect) {
        let window = ShownWindow.open(view, size: CGSize(width: width, height: 878))
        defer { ShownWindow.close(window) }
        let source = AXElementSource(screenName: { state.screenName(of: $0, parentScreen: $1, title: $2) })
        await source.ready()
        var snapshot = source.snapshot()
        var last: [String] = []
        try await eventually("\(prefix) is laid out") {
            try await Task.sleep(for: .milliseconds(300))
            snapshot = source.snapshot()
            let now = snapshot.elements.map { "\($0.id) \($0.frame)" }
            defer { last = now }
            return now == last && !controls(snapshot, prefix).isEmpty
        }
        return (snapshot, window.frame)
    }

    /// The enabled controls with ids under `prefix`.
    private func controls(_ snapshot: UISnapshot, _ prefix: String) -> [UIElement] {
        snapshot.elements.filter { $0.kind.isControl && $0.id.hasPrefix(prefix) && $0.enabled }
    }

    /// The enabled controls with ids under `prefix` that are under 20 points.
    private func small(_ snapshot: UISnapshot, _ prefix: String, _ place: String) -> [String] {
        controls(snapshot, prefix).filter { $0.frame.width < Self.smallest || $0.frame.height < Self.smallest }
            .map { "\(place): \($0.id) (\($0.kind.rawValue)) is \(Int($0.frame.width)) × \(Int($0.frame.height))" }
    }

    func testNoControlOfSpecViewerIsUnderTwentyPoints() async throws {
        expectOlderMacOSControls("small controls 16 points tall")
        try await AXReadable.require()
        let state = AppState()
        state.currentMode = .specViewer
        let (folder, url) = try vega()
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = await state.specViewer.open(url)
        state.specViewer.display.band = 6550...6650
        // A mark: the Marks list's filter is on screen only with one (seen live, 2026-11-12).
        let target = try XCTUnwrap(state.specViewer.markTarget)
        let line = try XCTUnwrap(SpectralMarks.line(at: 6600, unit: .angstroms, text: "a line", author: .user, id: "targets-1"))
        try state.marks.add(line, to: target)
        defer { try? state.marks.remove("targets-1", from: target) }
        let (snapshot, _) = try await snapshot(TermsForTests.agreed(removedAfter: self).uiWindowPlace(.main).environment(state), state, "spec.")
        let problems = small(snapshot, "spec.", "Spec Viewer")
        XCTAssertTrue(problems.isEmpty, "\n" + problems.sorted().joined(separator: "\n"))
    }

    /// Remote Analysis's screen (plan 69), each face of its side pane: a mark,
    /// a project and a run — the Marks list's filter and each run's menu are
    /// on screen only with them, and were missed (seen live, 2026-11-12).
    func testNoControlOfRemoteAnalysisIsUnderTwentyPoints() async throws {
        expectOlderMacOSControls("small controls 16 points tall")
        try await AXReadable.require()
        let state = AppState()
        state.currentMode = .remoteAnalysis
        let (folder, url) = try vega()
        defer { try? FileManager.default.removeItem(at: folder) }
        let workspace = state.analysisWorkspace
        _ = await workspace.open(url)
        workspace.display.band = 6550...6650
        let target = try XCTUnwrap(workspace.markTarget)
        let line = try XCTUnwrap(SpectralMarks.line(at: 6600, unit: .angstroms, text: "a line", author: .user, id: "targets-2"))
        try state.marks.add(line, to: target)
        defer { try? state.marks.remove("targets-2", from: target) }
        let name = "Targets_\(UUID().uuidString.prefix(6))"
        try await state.projectSession.createProject(named: name, in: .mac, adding: true)
        defer {
            state.projectSession.closeProject()
            try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name))
        }
        let runner = AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)],
                                    cache: ProjectRunLog(projects: state.projectSession.projects), newRunID: { "20261112-140000-0001" })
        _ = try await runner.run(AnalysisRequest(analysis: SpectrumAnalyses.fitLineProfile.id,
                                                 inputs: [.init(identity: url.path, name: "vega.csv", checksum: "sha256:a")],
                                                 band: .init(lower: 6550, upper: 6650, unit: "Angstrom")))
        // A member not on this Mac, with its Locate…; and the Project tab (plan 67 4b).
        state.projectSession.projectMissing = [SpecProject.Source(id: "gone", identity: "/nowhere/gone.csv", name: "gone.csv", choice: "")]
        let added = try XCTUnwrap(workspace.sources.first)
        state.projectSession.assistantNote = .init(what: .added(added.id), name: "vega.csv")
        var problems: [String] = []
        let views: [(RemoteAnalysisModel.DetailPane, AnalysisInspectorModel.Part?)] = [(.spectrum, nil), (.analyses, .analysis), (.analyses, .runs),
                                                                                   (.project, nil)]
        for (pane, part) in views {
            state.remoteAnalysis.detailPane = pane
            if let part { state.analyses.inspector.part = part }
            if pane == .analyses { state.analyses.inspector.chosen = SpectrumAnalyses.normalizeContinuum.id }
            let (snapshot, _) = try await snapshot(RemoteAnalysisRootView().uiWindowPlace(.main).environment(state), state, "analysis.")
            problems += small(snapshot, "analysis.", "\(pane.rawValue)\(part.map { "/\($0.rawValue)" } ?? "")")
        }
        XCTAssertTrue(problems.isEmpty, "\n" + problems.sorted().joined(separator: "\n"))
    }

    /// Plan 67 4b: an empty project shows its layout — Add Source under its
    /// list and over the empty plot, each named apart (seen live, 2026-11-13:
    /// one id for both left the plot's unnamed), the Project tab — and none of
    /// it under 20 points. In Remote Analysis since plan 69.
    func testAnEmptyProjectShowsItsLayoutEachTargetNamed() async throws {
        try await AXReadable.require()
        let state = AppState()
        state.currentMode = .remoteAnalysis
        let name = "Empty_\(UUID().uuidString.prefix(6))"
        try await state.projectSession.createProject(named: name, in: .mac, adding: false)
        defer {
            state.projectSession.closeProject()
            try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name))
        }
        XCTAssertEqual(state.remoteAnalysis.detailPane, .project)
        let (snapshot, _) = try await snapshot(RemoteAnalysisRootView().uiWindowPlace(.main).environment(state), state, "analysis.")
        let ids = Set(snapshot.elements.map(\.id))
        for id in ["analysis.addSource", "analysis.emptyAddSource", "analysis.project.title", "analysis.project.notes", "analysis.projectMenu"] {
            XCTAssertTrue(ids.contains(id), "\(id) is not on screen")
        }
        XCTAssertFalse(ids.contains("analysis.newProject"), "the start screen is for no project")
        XCTAssertEqual(small(snapshot, "analysis.", "empty project"), [])
    }

    /// Plan 59 3.1 (U6): `list_ui_targets` found Run at y 1004 in an
    /// 878-point window. With a parameter-heavy analysis chosen, Run is in
    /// sight with no scroll, at every width the plan checks.
    func testRunIsInSightWithoutScrolling() async throws {
        try await AXReadable.require()
        let state = AppState()
        state.currentMode = .remoteAnalysis
        let (folder, url) = try vega()
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = await state.analysisWorkspace.open(url)
        state.analysisWorkspace.display.band = 6550...6650
        state.remoteAnalysis.detailPane = .analyses
        state.analyses.inspector.chosen = SpectrumAnalyses.fitLineProfile.id
        for width in [900.0, 1162, 1400] {
            let (snapshot, windowFrame) = try await snapshot(RemoteAnalysisRootView().uiWindowPlace(.main).environment(state), state, "analysis.", width: width)
            let run = try XCTUnwrap(snapshot.elements.first { $0.id == "analysis.run" }, "\(Int(width)): no Run")
            XCTAssertEqual(run.visible.size, run.frame.size, "\(Int(width)): Run is cut off or scrolled away: \(run.frame)")
            XCTAssertLessThanOrEqual(run.frame.maxY, windowFrame.height, "\(Int(width)): Run below the window: \(run.frame)")
        }
    }
}

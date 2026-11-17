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
/// No control of Spec Viewer is under 20 × 20 pt of hit area, read from a
/// real window as an assistant's `list_ui_targets` reads it.
@MainActor
final class SpecTargetSizeTests: XCTestCase {
    static let smallest: CGFloat = 20

    func testNoControlOfSpecViewerIsUnderTwentyPoints() async throws {
        try await AXReadable.require()
        let state = AppState()
        state.currentMode = .specViewer
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("targets-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var text = "wavelength [Angstrom],flux [Jy],err\n"
        for step in 0...200 { text += "\(6500 + step),\(1 + (step == 100 ? 2 : 0)),0.1\n" }
        let url = folder.appendingPathComponent("vega.csv")
        try Data(text.utf8).write(to: url)
        _ = await state.specViewer.open(url)
        state.specViewer.display.band = 6550...6650
        // A mark, a project and a run: the Marks list's filter and each run's
        // menu are on screen only with them, and were missed (seen live, 2026-11-12).
        let target = try XCTUnwrap(state.specViewer.markTarget)
        let line = try XCTUnwrap(SpectralMarks.line(at: 6600, unit: .angstroms, text: "a line", author: .user, id: "targets-1"))
        try state.marks.add(line, to: target)
        defer { try? state.marks.remove("targets-1", from: target) }
        let name = "Targets_\(UUID().uuidString.prefix(6))"
        try await state.projectSession.createProject(named: name, in: .mac, adding: true)
        defer { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
        let runner = AnalysisRunner(catalog: .standard, engines: [FixtureEngine(kind: .canfar)],
                                    cache: ProjectRunLog(projects: state.projectSession.projects), newRunID: { "20261112-140000-0001" })
        _ = try await runner.run(AnalysisRequest(analysis: SpectrumAnalyses.fitLineProfile.id,
                                                 inputs: [.init(identity: url.path, name: "vega.csv", checksum: "sha256:a")],
                                                 band: .init(lower: 6550, upper: 6650, unit: "Angstrom")))
        // A member not on this Mac, with its Locate…; and the Project tab (plan 67 4b).
        state.projectSession.projectMissing = [SpecProject.Source(id: "gone", identity: "/nowhere/gone.csv", name: "gone.csv", choice: "")]
        let added = try XCTUnwrap(state.specViewer.sources.first)
        state.projectSession.assistantNote = .init(what: .added(added.id), name: "vega.csv")
        var problems: [String] = []
        let views: [(RemoteAnalysisModel.DetailPane, AnalysisInspectorModel.Part?)] = [(.spectrum, nil), (.analyses, .analysis), (.analyses, .runs),
                                                                                   (.project, nil)]
        for (pane, part) in views {
            state.remoteAnalysis.detailPane = pane
            if let part { state.analyses.inspector.part = part }
            if pane == .analyses { state.analyses.inspector.chosen = SpectrumAnalyses.normalizeContinuum.id }
            let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 1162, height: 878), styleMask: [.titled],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: TermsForTests.agreed(removedAfter: self).uiWindowPlace(.main).environment(state))
            window.orderFrontRegardless()
            let source = AXElementSource(screenName: { state.screenName(of: $0, parentScreen: $1, title: $2) })
            await source.ready()
            try await Task.sleep(for: .milliseconds(900))
            let snapshot = source.snapshot()
            window.close()
            for element in snapshot.elements where element.kind.isControl && element.id.hasPrefix("spec") && element.enabled {
                if element.frame.width < Self.smallest || element.frame.height < Self.smallest {
                    problems.append("\(pane.rawValue)\(part.map { "/\($0.rawValue)" } ?? ""): \(element.id) (\(element.kind.rawValue)) is \(Int(element.frame.width)) × \(Int(element.frame.height))")
                }
            }
        }
        XCTAssertTrue(problems.isEmpty, "\n" + problems.sorted().joined(separator: "\n"))
    }

    /// Plan 67 4b: an empty project shows the viewer's layout — Add Source
    /// under its list and over the empty plot, each named apart (seen live,
    /// 2026-11-13: one id for both left the plot's unnamed), the Project tab
    /// — and none of it under 20 points.
    func testAnEmptyProjectShowsItsLayoutEachTargetNamed() async throws {
        try await AXReadable.require()
        let state = AppState()
        state.currentMode = .specViewer
        let name = "Empty_\(UUID().uuidString.prefix(6))"
        try await state.projectSession.createProject(named: name, in: .mac, adding: false)
        defer {
            state.projectSession.closeProject()
            try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name))
        }
        XCTAssertEqual(state.remoteAnalysis.detailPane, .project)
        let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: 1162, height: 878), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: TermsForTests.agreed(removedAfter: self).uiWindowPlace(.main).environment(state))
        window.orderFrontRegardless()
        let source = AXElementSource(screenName: { state.screenName(of: $0, parentScreen: $1, title: $2) })
        await source.ready()
        try await Task.sleep(for: .milliseconds(900))
        let snapshot = source.snapshot()
        window.close()
        let ids = Set(snapshot.elements.map(\.id))
        for id in ["spec.addSource", "spec.emptyAddSource", "spec.project.title", "spec.project.notes", "spec.projectMenu"] {
            XCTAssertTrue(ids.contains(id), "\(id) is not on screen")
        }
        XCTAssertFalse(ids.contains("spec.newProject"), "the start screen is for no project")
        let small = snapshot.elements.filter { $0.kind.isControl && $0.id.hasPrefix("spec") && $0.enabled
            && ($0.frame.width < Self.smallest || $0.frame.height < Self.smallest) }
        XCTAssertEqual(small.map { "\($0.id) is \(Int($0.frame.width)) × \(Int($0.frame.height))" }, [])
    }

    /// Plan 59 3.1 (U6): `list_ui_targets` found `spec.analyses.run` at y 1004
    /// in an 878-point window. With a parameter-heavy analysis chosen, Run is
    /// in sight with no scroll, at every width the plan checks.
    func testRunIsInSightWithoutScrolling() async throws {
        try await AXReadable.require()
        let state = AppState()
        state.currentMode = .specViewer
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("run-in-sight-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var text = "wavelength [Angstrom],flux [Jy],err\n"
        for step in 0...200 { text += "\(6500 + step),\(1 + (step == 100 ? 2 : 0)),0.1\n" }
        let url = folder.appendingPathComponent("vega.csv")
        try Data(text.utf8).write(to: url)
        _ = await state.specViewer.open(url)
        state.specViewer.display.band = 6550...6650
        state.remoteAnalysis.detailPane = .analyses
        state.analyses.inspector.chosen = SpectrumAnalyses.fitLineProfile.id
        for width in [900.0, 1162, 1400] {
            let window = NSWindow(contentRect: NSRect(x: 40, y: 40, width: width, height: 878), styleMask: [.titled],
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: TermsForTests.agreed(removedAfter: self).uiWindowPlace(.main).environment(state))
            window.orderFrontRegardless()
            let source = AXElementSource(screenName: { state.screenName(of: $0, parentScreen: $1, title: $2) })
            await source.ready()
            try await Task.sleep(for: .milliseconds(900))
            let snapshot = source.snapshot()
            let windowFrame = window.frame
            window.close()
            let run = try XCTUnwrap(snapshot.elements.first { $0.id == "spec.analyses.run" }, "\(Int(width)): no Run")
            XCTAssertEqual(run.visible.size, run.frame.size, "\(Int(width)): Run is cut off or scrolled away: \(run.frame)")
            XCTAssertLessThanOrEqual(run.frame.maxY, windowFrame.height, "\(Int(width)): Run below the window: \(run.frame)")
        }
    }
}

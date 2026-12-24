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

/// A project's controls in a real window, as the person meets them (plan 67
/// 4b; the person's report, 2026-11-13: "tried to add a file from the
/// research did not add it; cannot change the project name").
@MainActor
final class SpecProjectOnScreenTests: XCTestCase {
    private var names: [String] = []

    override func tearDown() {
        for name in names { try? FileManager.default.removeItem(at: MacProjectPlace.standard.root.appendingPathComponent(name)) }
        super.tearDown()
    }

    /// Remote Analysis's screen, where a project is worked (plan 69): hosted
    /// itself, as Remote Compute's tests host theirs — the tile is locked
    /// until sign-in, and a test host signs in to nothing.
    private func window(_ state: AppState) -> NSWindow {
        host(RemoteAnalysisRootView().uiWindowPlace(.main).environment(state))
    }

    /// The whole app, past its Terms.
    private func appWindow(_ state: AppState) -> NSWindow {
        host(TermsForTests.agreed(removedAfter: self).uiWindowPlace(.main).environment(state))
    }

    private func host(_ view: some View, width: CGFloat = 1162) -> NSWindow {
        ShownWindow.open(view, size: CGSize(width: width, height: 878))
    }

    private func project(_ state: AppState, adding: Bool) async throws -> String {
        let name = "OnScreen_\(UUID().uuidString.prefix(6))"
        names.append(name)
        try await state.projectSession.createProject(named: name, in: .mac, adding: adding)
        return name
    }

    /// Waits up to `seconds` for `done`, and fails when it never is.
    private func wait(_ seconds: Double = 5, file: StaticString = #filePath, line: UInt = #line,
                      until done: () -> Bool) async throws {
        try await eventually("the window shows what was asked", within: .seconds(seconds), file: file, line: line) { done() }
    }

    /// The window's views are up.
    private func waitUntilShown(_ window: NSWindow) async throws {
        try await wait { window.contentView?.subviews.isEmpty == false }
    }

    /// The views of a kind in `view`, itself included, deepest last.
    private func views<T: NSView>(of type: T.Type, in view: NSView) -> [T] {
        ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(of: type, in: $0) }
    }

    /// Where the notes' top is in the window.
    private func notesTop(in window: NSWindow) -> CGFloat? {
        textViews(in: window).first { !$0.isFieldEditor }.map { $0.convert($0.bounds, to: nil).maxY }
    }

    private func textFields(in window: NSWindow) -> [NSTextField] {
        window.contentView.map { views(of: NSTextField.self, in: $0) } ?? []
    }

    private func textViews(in window: NSWindow) -> [NSTextView] {
        window.contentView.map { views(of: NSTextView.self, in: $0) } ?? []
    }

    private func buttons(in window: NSWindow) -> [NSButton] {
        window.contentView.map { views(of: NSButton.self, in: $0) } ?? []
    }

    /// Changed by plan 69 (the person, 2026-11-17). Before, Research's Open
    /// In ▸ Spec Viewer while a project was open asked in the window, and Add
    /// put the file in. Now Spec Viewer is a viewer: the file opens there at
    /// once, nothing asks, and the project keeps what it had — Add to Project
    /// takes it from there.
    func testOpeningFromResearchWhileAProjectIsOpenOpensInSpecViewer() async throws {
        let state = AppState()
        let spectrum = try FITSTestFixtures.writeSpectrumTable()
        defer { try? FileManager.default.removeItem(at: spectrum) }
        _ = try await project(state, adding: false)
        defer { state.projectSession.closeProject() }
        state.currentMode = .research
        let window = appWindow(state)
        defer { ShownWindow.close(window) }
        try await waitUntilShown(window)

        await state.open(spectrum, in: .spec).value
        try await wait { !state.specViewer.sources.isEmpty }
        XCTAssertEqual(state.currentMode, .specViewer)
        XCTAssertEqual(state.specViewer.sources.map { $0.url.lastPathComponent }, [spectrum.lastPathComponent], "opened, to look at")
        XCTAssertNil(state.projectSession.pendingAdd, "nothing asked")
        XCTAssertNil(window.attachedSheet, "no question in the window")
        XCTAssertTrue(state.analysisWorkspace.isEmpty, "the project as it was")
    }

    /// The Project tab's title, typed and entered: the project is renamed.
    func testATitleTypedInTheProjectTabRenamesTheProject() async throws {
        let state = AppState()
        let name = try await project(state, adding: false)
        defer { state.projectSession.closeProject() }
        state.currentMode = .remoteAnalysis
        XCTAssertEqual(state.remoteAnalysis.detailPane, .project)
        let window = window(state)
        defer { ShownWindow.close(window) }
        try await wait { self.textFields(in: window).contains { $0.stringValue == name } }
        let field = try XCTUnwrap(textFields(in: window).first { $0.stringValue == name }, "no title field")
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        let before = try XCTUnwrap(notesTop(in: window))
        editor.insertText("Renamed \(name)", replacementRange: editor.selectedRange())
        // The pane has the title once it offers to rename, which moves the notes down.
        try await wait { self.notesTop(in: window) != before }
        editor.insertNewline(nil)
        try await wait { state.projectSession.projects.open?.project.title != name }
        XCTAssertEqual(state.projectSession.projects.open?.project.title, "Renamed \(name)")
        XCTAssertEqual(state.projectSession.projects.open?.entry.name, name, "D1: its folder stays")
    }

    /// A title typed and left for another tab of the side pane renames the
    /// project, as a field does on the Mac (seen live, 2026-11-13: it was
    /// dropped). Left for another field — focus taken away — is checked on
    /// screen: AppKit's field editor, giving up focus in a test host, waits
    /// on a lower-priority thread of its own, and the run warns of it.
    func testATitleTypedAndLeftForAnotherTabRenamesTheProject() async throws {
        let state = AppState()
        let name = try await project(state, adding: false)
        defer { state.projectSession.closeProject() }
        state.currentMode = .remoteAnalysis
        let window = window(state)
        defer { ShownWindow.close(window) }
        try await wait { self.textFields(in: window).contains { $0.stringValue == name } }
        let field = try XCTUnwrap(textFields(in: window).first { $0.stringValue == name }, "no title field")
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.selectAll(nil)
        let before = try XCTUnwrap(notesTop(in: window))
        editor.insertText("Left \(name)", replacementRange: editor.selectedRange())
        try await wait { self.notesTop(in: window) != before }
        state.remoteAnalysis.detailPane = .spectrum
        try await wait { state.projectSession.projects.open?.project.title != name }
        XCTAssertEqual(state.projectSession.projects.open?.project.title, "Left \(name)")
    }

    /// The side pane's tabs stay where they are, whichever is shown, in a
    /// project with nothing in it (the person, 2026-11-13: "tabs in the
    /// right panel jump while switching from source to analyses and Project
    /// when the project does not have any source").
    func testTheSidePanesTabsStayPutInAnEmptyProject() async throws {
        // Narrow too: there, a first source opened moved them (seen on CI's Mac, its screen 1024 wide).
        for width in [1162.0, 1000, 850] { try await sidePanesTabsStayPut(width) }
    }

    private func sidePanesTabsStayPut(_ width: CGFloat) async throws {
        let state = AppState()
        _ = try await project(state, adding: false)
        defer { state.projectSession.closeProject() }
        state.currentMode = .remoteAnalysis
        let window = host(RemoteAnalysisRootView().uiWindowPlace(.main).environment(state), width: width)
        defer { ShownWindow.close(window) }
        var first: NSRect?
        for holding in ["nothing", "a spectrum"] {
            if holding == "a spectrum" {
                let url = try SpecFixtures.writeThreePoints("tabs-\(UUID().uuidString).csv", in: FileManager.default.temporaryDirectory)
                defer { try? FileManager.default.removeItem(at: url) }
                _ = await state.analysisWorkspace.open(url)
            }
            for pane in [RemoteAnalysisModel.DetailPane.spectrum, .analyses, .project, .spectrum] {
                state.remoteAnalysis.detailPane = pane
                // Where they settle: read until two reads agree (a fixed wait read a frame mid-layout under load).
                var frame: NSRect?
                var last: NSRect?
                for _ in 0..<40 {
                    try await Task.sleep(for: .milliseconds(100))
                    let tabs = try XCTUnwrap(views(of: NSSegmentedControl.self, in: try XCTUnwrap(window.contentView)).first { $0.segmentCount == 3 && $0.label(forSegment: 0) == "Source" },
                                             "no side pane tabs")
                    let now = tabs.convert(tabs.bounds, to: nil)
                    if now == last { frame = now; break }
                    last = now
                }
                let settled = try XCTUnwrap(frame, "\(Int(width)) wide, holding \(holding), \(pane.rawValue): the tabs never settled")
                if let first { XCTAssertEqual(settled, first, "\(Int(width)) wide, holding \(holding), \(pane.rawValue): the tabs moved") } else { first = settled }
            }
        }
    }

    /// New Project… with a spectrum open: Create, and the question it asks
    /// answered — Add keeps the spectrum, Start Empty closes it and keeps
    /// its file (4b decision 1). Its name is the one the sheet offers, the
    /// file's: typing would focus a field, and AppKit's field editor, ending
    /// as the question comes, waits on a lower-priority thread of its own.
    func testANewProjectWithASpectrumOpenAsksThenAddsOrStartsEmpty() async throws {
        try await AXReadable.require()
        for answer in ["Add", "Start Empty"] {
            let state = AppState()
            let name = "Sheet_\(UUID().uuidString.prefix(6))"
            names.append(name)
            let file = try SpecFixtures.writeThreePoints("\(name).csv", in: FileManager.default.temporaryDirectory)
            defer { try? FileManager.default.removeItem(at: file) }
            _ = await state.analysisWorkspace.open(file)
            defer { state.projectSession.closeProject() }
            var done = false
            let window = ShownWindow.open(SpecNewProjectSheet(session: state.projectSession) { done = true }.environment(state),
                                         size: CGSize(width: 480, height: 420))
            defer { ShownWindow.close(window) }
            let source = AXElementSource(screenName: { state.screenName(of: $0, parentScreen: $1, title: $2) })
            try await press("analysis.newProject.create", in: source)
            try await wait { window.attachedSheet != nil }
            let question = try XCTUnwrap(window.attachedSheet, "\(answer): Create did not ask whether to add what is open")
            XCTAssertTrue(textOf(question).contains { $0.contains("Add what is open to “\(name)”?") }, "\(textOf(question))")
            let button = try XCTUnwrap(buttons(in: question).first { $0.title == answer }, "no \(answer): \(textOf(question))")
            button.performClick(nil)
            try await wait { state.projectSession.projects.open != nil && done }
            XCTAssertTrue(done, "\(answer): the sheet closes")
            XCTAssertEqual(state.projectSession.projects.open?.project.title, name, answer)
            let held = state.projectSession.projectSnapshot(of: try XCTUnwrap(state.projectSession.projects.open?.project)).sources.map(\.name)
            XCTAssertEqual(held, answer == "Add" ? [file.lastPathComponent] : [], answer)
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "\(answer): its file stays")
        }
    }

    /// Remove from Project, then Edit ▸ Undo: the same entry back.
    func testRemoveFromProjectIsUndone() async throws {
        let state = AppState()
        let file = try SpecFixtures.writeThreePoints("undo-\(UUID().uuidString).csv", in: FileManager.default.temporaryDirectory)
        defer { try? FileManager.default.removeItem(at: file) }
        let model = state.analysisWorkspace
        let source = await model.open(file)
        let opened = try XCTUnwrap(source)
        _ = try await project(state, adding: true)
        defer { state.projectSession.closeProject() }
        let entry = try XCTUnwrap(state.projectSession.projectSnapshot(of: try XCTUnwrap(state.projectSession.projects.open?.project)).sources.first)
        let undo = UndoManager()
        SpecProjectListActions(session: state.projectSession, undo: undo).remove(opened.id)
        XCTAssertTrue(model.isEmpty)
        XCTAssertEqual(undo.undoActionName, String(localized: "Remove from Project"))
        undo.undo()
        try await wait { !model.isEmpty }
        XCTAssertEqual(state.projectSession.projectSnapshot(of: try XCTUnwrap(state.projectSession.projects.open?.project)).sources.first?.id, entry.id)
    }

    /// Notes typed, then the tab left before the save's pause: kept.
    func testNotesTypedAndLeftAreKept() async throws {
        let state = AppState()
        _ = try await project(state, adding: false)
        defer { state.projectSession.closeProject() }
        state.currentMode = .remoteAnalysis
        let window = window(state)
        defer { ShownWindow.close(window) }
        try await wait { self.textViews(in: window).contains { !$0.isFieldEditor } }
        let notes = try XCTUnwrap(textViews(in: window).first { !$0.isFieldEditor }, "no notes")
        XCTAssertTrue(window.makeFirstResponder(notes))
        notes.insertText("Observed in 2024.", replacementRange: notes.selectedRange())
        // The pane has them, the save's pause not yet over.
        try await wait { state.projectSession.typedNotes != nil || state.projectSession.projects.open?.project.notes != "" }
        state.remoteAnalysis.detailPane = .analyses
        try await wait { state.projectSession.projects.open?.project.notes != "" }
        XCTAssertEqual(state.projectSession.projects.open?.project.notes, "Observed in 2024.")
    }

    /// The bar's line on what an assistant did: Remove from Project and Put
    /// It Back, pressed as the person presses them.
    func testTheBarsWayBackDoesWhatItSays() async throws {
        try await AXReadable.require()
        let state = AppState()
        let file = try SpecFixtures.writeThreePoints("bar-\(UUID().uuidString).csv", in: FileManager.default.temporaryDirectory)
        defer { try? FileManager.default.removeItem(at: file) }
        let model = state.analysisWorkspace
        _ = try await project(state, adding: false)
        defer { state.projectSession.closeProject() }
        let item = await model.openItem(file, by: .assistant)
        let added = try XCTUnwrap(item)
        state.projectSession.assistantNote = .init(what: .added(added.id), name: file.lastPathComponent)
        state.currentMode = .remoteAnalysis
        let window = window(state)
        defer { ShownWindow.close(window) }
        let source = AXElementSource(screenName: { state.screenName(of: $0, parentScreen: $1, title: $2) })
        try await press("analysis.added.remove", in: source)
        try await wait { model.isEmpty }
        XCTAssertTrue(model.isEmpty, "Remove from Project took it out")
        XCTAssertNil(state.projectSession.assistantNote)

        let reopened = await model.openItem(file, by: .assistant)
        let again = try XCTUnwrap(reopened)
        let removed = try XCTUnwrap(state.projectSession.removeFromProject(again.id))
        state.projectSession.assistantNote = .init(what: .removed(removed), name: file.lastPathComponent)
        try await press("analysis.removed.putBack", in: source)
        try await wait { !model.isEmpty }
        XCTAssertEqual(model.sources.map(\.url), [file], "Put It Back")
        XCTAssertNil(state.projectSession.assistantNote)
    }

    /// The Project tab follows a title and notes changed elsewhere — by an
    /// assistant's update_project, another Mac's — and leaving it never
    /// writes the old ones back (seen live, 2026-11-13: the tab kept "test CO
    /// 2-1" as if typed, and leaving it renamed the project back).
    func testTheProjectTabFollowsAChangeMadeElsewhereAndNeverWritesItBack() async throws {
        let state = AppState()
        state.projectSession.saveDelay = .milliseconds(50)
        let name = try await project(state, adding: false)
        defer { state.projectSession.closeProject() }
        state.currentMode = .remoteAnalysis
        let window = window(state)
        defer { ShownWindow.close(window) }
        try await wait { self.textFields(in: window).contains { $0.stringValue == name } }
        try await state.projectSession.retitleProject("\(name) elsewhere")
        await state.projectSession.setProjectNotes("Said elsewhere.")
        try await wait { self.textFields(in: window).contains { $0.stringValue == "\(name) elsewhere" } }
        XCTAssertTrue(textFields(in: window).contains { $0.stringValue == "\(name) elsewhere" }, "the title shown follows")
        XCTAssertTrue(textViews(in: window).contains { !$0.isFieldEditor && $0.string == "Said elsewhere." }, "the notes shown follow")
        state.remoteAnalysis.detailPane = .spectrum
        try await wait { !self.textViews(in: window).contains { !$0.isFieldEditor } }
        // Nothing to wait for: what leaving would write has had ten times a save's wait.
        try await Task.sleep(for: state.projectSession.saveDelay * 10)
        XCTAssertEqual(state.projectSession.projects.open?.project.title, "\(name) elsewhere", "leaving the tab wrote the old title back")
        XCTAssertEqual(state.projectSession.projects.open?.project.notes, "Said elsewhere.", "leaving the tab wrote the old notes back")
    }

    /// The notes show the focus as the title's field does (the person,
    /// 2026-11-13: "notes does not have focus frame as title"): their border
    /// takes the focus ring's colour while they have it.
    func testTheNotesShowTheFocus() async throws {
        let state = AppState()
        let name = try await project(state, adding: false)
        defer { state.projectSession.closeProject() }
        state.currentMode = .remoteAnalysis
        let window = window(state)
        defer { ShownWindow.close(window) }
        try await wait { self.textFields(in: window).contains { $0.stringValue == name } }
        let content = try XCTUnwrap(window.contentView)
        let notes = try XCTUnwrap(textViews(in: window).first { !$0.isFieldEditor }, "no notes")
        let scroll = try XCTUnwrap(notes.enclosingScrollView)
        let box = scroll.convert(scroll.bounds, to: content)
        // On the border, left of the editor's own frame (the editor sits 5 points inside it).
        let spot = NSPoint(x: box.minX - 4, y: box.midY)
        func border() -> NSColor? {
            guard let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { return nil }
            content.cacheDisplay(in: content.bounds, to: bitmap)
            let scale = CGFloat(bitmap.pixelsWide) / content.bounds.width
            let y = content.isFlipped ? spot.y : content.bounds.height - spot.y
            return bitmap.colorAt(x: Int(spot.x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB)
        }
        let unfocused = try XCTUnwrap(border())
        XCTAssertTrue(window.makeFirstResponder(notes))
        let ring = try XCTUnwrap(NSColor.keyboardFocusIndicatorColor.usingColorSpace(.sRGB))
        func distance(_ a: NSColor, _ b: NSColor) -> CGFloat {
            abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent) + abs(a.blueComponent - b.blueComponent)
        }
        // The border fades in.
        try await wait { border().map { distance($0, ring) < distance(unfocused, ring) - 0.3 } == true }
        let focused = try XCTUnwrap(border())
        XCTAssertLessThan(distance(focused, ring), distance(unfocused, ring) - 0.3,
                          "focused, the border is not the focus ring's colour: \(focused) against \(unfocused)")
    }

    /// The bar's line on what an assistant did, with a long file's name: the
    /// sentence on its own lines, its buttons on one row beneath (seen live,
    /// 2026-11-13: four lines, the buttons squeezed beside them).
    func testTheBarsNoteKeepsItsButtonsOnARowBeneath() async throws {
        try await AXReadable.require()
        let state = AppState()
        _ = try await project(state, adding: false)
        defer { state.projectSession.closeProject() }
        let long = "jcmth20260506_00030_01_reduced001_obs_000.fits"
        state.projectSession.assistantNote = .init(what: .added(UUID()), name: long)
        state.currentMode = .remoteAnalysis
        let window = window(state)
        defer { ShownWindow.close(window) }
        let source = AXElementSource(screenName: { state.screenName(of: $0, parentScreen: $1, title: $2) })
        await source.ready()
        // Read until it is laid out: two reads alike, the note and its buttons among them.
        var elements: [UIElement] = []
        var last: [NSRect] = []
        try await eventually("the bar's note is laid out") {
            elements = source.snapshot().elements
            let note = elements.filter { $0.id.hasPrefix("analysis.added.") || $0.name?.hasPrefix("An assistant added") == true }
            let settled = note.count >= 3 && note.map(\.frame) == last
            last = note.map(\.frame)
            return settled
        }
        let sentence = try XCTUnwrap(elements.first { $0.name?.hasPrefix("An assistant added") == true }, "no sentence")
        let remove = try XCTUnwrap(elements.first { $0.id == "analysis.added.remove" })
        let ok = try XCTUnwrap(elements.first { $0.id == "analysis.added.ok" })
        XCTAssertGreaterThanOrEqual(remove.frame.minY, sentence.frame.maxY - 1, "Remove from Project is beside the sentence, not beneath")
        XCTAssertEqual(remove.frame.midY, ok.frame.midY, accuracy: 2, "the buttons are not on one row")
        XCTAssertLessThanOrEqual(sentence.frame.height, 40, "the sentence takes more than two lines: \(sentence.frame)")
    }

    /// Delete Project… on the Project tab: the question says what goes and
    /// what stays, and its button deletes the project — never the file it
    /// refers to (plan 67 D2).
    func testDeleteProjectAsksSayingWhatGoesAndDeletesIt() async throws {
        let state = AppState()
        let file = try SpecFixtures.writeThreePoints("del-\(UUID().uuidString).csv", in: FileManager.default.temporaryDirectory)
        defer { try? FileManager.default.removeItem(at: file) }
        _ = await state.analysisWorkspace.open(file)
        let name = try await project(state, adding: true)
        state.remoteAnalysis.detailPane = .project
        state.currentMode = .remoteAnalysis
        let window = window(state)
        defer { ShownWindow.close(window); state.projectSession.closeProject() }
        // What the Project tab's Delete Project… and the project menu's call (its button's hint: SpecTargetSizeTests).
        try await wait { self.textFields(in: window).contains { $0.stringValue == name } }
        try await state.projectSession.askToDeleteProject()
        try await wait { window.attachedSheet != nil }
        let question = try XCTUnwrap(window.attachedSheet, "Delete Project… did not ask")
        let said = textOf(question)
        XCTAssertTrue(said.contains { $0.contains("Delete the Project “\(name)”?") }, "\(said)")
        XCTAssertTrue(said.contains { $0.contains("It goes from this Mac") && $0.contains("(1) stay") }, "what goes and what stays: \(said)")
        let delete = try XCTUnwrap(buttons(in: question).first { $0.title == "Delete Project" }, "no Delete Project: \(said)")
        delete.performClick(nil)
        let kept = MacProjectPlace.standard.root.appendingPathComponent(name).path
        // Closed first, then deleted: wait for the deletion, not the closing.
        try await wait { state.projectSession.projects.open == nil && !FileManager.default.fileExists(atPath: kept) }
        XCTAssertNil(state.projectSession.projects.open)
        XCTAssertFalse(FileManager.default.fileExists(atPath: MacProjectPlace.standard.root.appendingPathComponent(name).path), "deleted")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "the file it referred to stays")
    }

    /// Delete… on a file of the project: the window asks, saying who deletes
    /// it and which other projects refer to it, and Move to Trash does so.
    func testDeletingAFileAsksSayingWhoDeletesIt() async throws {
        let state = AppState()
        let file = try SpecFixtures.writeThreePoints("trash-\(UUID().uuidString).csv", in: FileManager.default.temporaryDirectory)
        defer { try? FileManager.default.removeItem(at: file) }
        let model = state.analysisWorkspace
        var trashed: [URL] = []
        state.projectSession.trashFile = { trashed.append($0) }
        let opened = await model.open(file)
        let id = try XCTUnwrap(opened?.id)
        _ = try await project(state, adding: true)
        defer { state.projectSession.closeProject() }
        state.currentMode = .remoteAnalysis
        let window = window(state)
        defer { ShownWindow.close(window) }
        try await waitUntilShown(window)
        await state.projectSession.askToDeleteFile(id)
        try await wait { window.attachedSheet != nil }
        let question = try XCTUnwrap(window.attachedSheet, "Delete… did not ask")
        let said = textOf(question)
        XCTAssertTrue(said.contains { $0.contains("Delete \(file.lastPathComponent)?") }, "\(said)")
        XCTAssertTrue(said.contains { $0.contains("Only this Mac has it") }, "who deletes it: \(said)")
        let trash = try XCTUnwrap(buttons(in: question).first { $0.title == "Move to Trash" }, "no Move to Trash: \(said)")
        trash.performClick(nil)
        try await wait { !trashed.isEmpty && model.isEmpty }
        XCTAssertEqual(trashed, [file])
        XCTAssertTrue(model.isEmpty, "out of the project")
    }

    /// Presses the control `id` as the person's click would.
    private func press(_ id: String, in source: AXElementSource) async throws {
        await source.ready()
        var found: UIElement?
        for _ in 0..<30 where found == nil {
            try await Task.sleep(for: .milliseconds(100))
            found = source.snapshot().elements.first { $0.id == id }
        }
        let element = try XCTUnwrap(found, "\(id) is not on screen")
        let target = try XCTUnwrap(source.element(element.handle))
        XCTAssertEqual(AXUIElementPerformAction(target, kAXPressAction as CFString), .success, id)
    }

    /// Every string a window's views show, alerts' included.
    private func textOf(_ window: NSWindow) -> [String] {
        func walk(_ view: NSView) -> [String] {
            var found: [String] = []
            if let field = view as? NSTextField { found.append(field.stringValue) }
            if let button = view as? NSButton { found.append(button.title) }
            return found + view.subviews.flatMap(walk)
        }
        return window.contentView.map(walk) ?? []
    }
}

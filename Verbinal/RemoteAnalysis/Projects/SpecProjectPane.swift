// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VerbinalKit

/// The side pane's Project tab (plan 67 4b): the project's title and notes,
/// the person's to change; where it is kept; what it holds.
struct SpecProjectPane: View {
    @Bindable var session: SpecProjectSession
    /// Delete Project…: asked first, in the viewer.
    let delete: () -> Void
    @State private var title = ""
    @State private var notes = ""
    @State private var problem: String?
    @State private var renaming = false
    /// The project the title and notes shown are of.
    @State private var shown: SpecProjectStore.Entry?
    /// The title's field and its two buttons: moving among them renames nothing.
    private enum TitleFocus { case field, rename, revert }
    @FocusState private var titleFocus: TitleFocus?
    @FocusState private var notesFocused: Bool

    var body: some View {
        if let open = session.projects.open {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    titleField(open)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Notes").font(.caption).foregroundStyle(.secondary)
                        // Its border behind it, as Research's notes: laid over it, the border took the
                        // click and the notes never had the focus (the person, 2026-11-13). Focused, the
                        // border is the focus ring's colour, as the title's field shows it.
                        ZStack(alignment: .topLeading) {
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(notesFocused ? Color(nsColor: .keyboardFocusIndicatorColor) : Color.secondary.opacity(0.35),
                                              lineWidth: notesFocused ? 3 : 1)
                            TextEditor(text: $notes)
                                .textEditorName(String(localized: "Notes"), pointable: "analysis.project.notes")
                                .focused($notesFocused)
                                .font(.callout)
                                .scrollContentBackground(.hidden)
                                .padding(5)
                        }
                        .frame(minHeight: 90)
                        .animation(.easeOut(duration: 0.15), value: notesFocused)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Kept in").font(.caption).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            SpecPlaceBadge(place: open.entry.place)
                            Text(session.projects.location(of: open.entry))
                                .font(.caption.monospaced()).textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        LabeledContent("Sources", value: "\(session.workspace.openFiles.count)")
                        if !session.projectMissing.isEmpty {
                            LabeledContent("Not on this Mac", value: "\(session.projectMissing.count)")
                        }
                        LabeledContent("Runs", value: "\(open.project.runs.count)")
                        LabeledContent("Created", value: open.project.created.formatted(date: .abbreviated, time: .shortened))
                    }
                    .font(.callout)
                    Text("The project refers to each file where it is: Remove from Project never deletes one.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Divider()
                    Button("Delete Project…", role: .destructive, action: delete)
                        .help(Text("Deletes the project and its runs; the files it refers to stay"))
                        .pointable("analysis.project.delete", opens: "Delete the Project?")
                }
                .padding(10)
            }
            .onAppear { load(open) }
            .onChange(of: open.entry) { load(session.projects.open) }
            // A title or notes changed elsewhere — an assistant's update_project, another Mac's — are
            // shown, unless the person is changing that one: leaving then never writes the old back
            // (seen live, 2026-11-13).
            .onChange(of: open.project.title) { old, new in if title == old { title = new; problem = nil } }
            .onChange(of: open.project.notes) { old, new in if notes == old { notes = new } }
            // The notes are saved as the person stops typing, not on every key; what was typed
            // last is saved when the tab is left too, and the title, as a field does on the Mac.
            .onChange(of: notes) { session.typeNotes(notes, of: shown) }
            .onDisappear {
                commitTitle(leaving: true)
                Task { await session.saveTypedNotes() }
            }
        } else {
            ContentUnavailableView("No project is open", systemImage: "folder")
        }
    }

    private func titleField(_ open: SpecProjectStore.Open) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Title").font(.caption).foregroundStyle(.secondary)
            TextField("Title", text: $title)
                .textFieldStyle(.roundedBorder)
                .focused($titleFocus, equals: .field)
                .onSubmit { commitTitle() }
                // Left for another field: renamed, as the person typed it (seen live, 2026-11-13: it was dropped).
                .onChange(of: titleFocus) { old, new in if old != nil, new == nil { commitTitle() } }
                .pointable("analysis.project.title")
            if title != open.project.title {
                HStack(spacing: 8) {
                    Button("Rename") { commitTitle() }
                        .disabled(renaming || SpecProjectStore.problem(with: title) != nil)
                        .focused($titleFocus, equals: .rename)
                        .pointable("analysis.project.rename")
                    Button("Revert") { title = open.project.title; problem = nil }
                        .focused($titleFocus, equals: .revert)
                    Spacer()
                }
                .controlSize(.small)
                Text(String(localized: "Its folder stays “\(open.entry.name)”."))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func load(_ open: SpecProjectStore.Open?) {
        shown = open?.entry
        title = open?.project.title ?? ""
        notes = open?.project.notes ?? ""
        problem = nil
    }

    /// Renames the project shown to the title typed, when it changed. Left
    /// with the tab, a refusal is said in the project's bar.
    private func commitTitle(leaving: Bool = false) {
        guard let entry = shown, !renaming, session.projects.open?.entry == entry,
              title != session.projects.open?.project.title else { return }
        let typed = title
        renaming = true
        problem = nil
        Task {
            do {
                try await session.retitleProject(typed, of: entry)
            } catch {
                if leaving {
                    session.projects.tell(Problem(error).message, about: String(localized: "Rename the project to “\(typed)”"))
                } else {
                    problem = Problem(error).message
                }
            }
            renaming = false
        }
    }
}

/// Add Source ▾ (plan 67 4b, plan 69): a file from this Mac goes in at once
/// — the person chose it here; one from Research or Storage opens in Spec
/// Viewer, to be looked at, and its Add to Project adds it.
struct SpecAddSourceMenu: View {
    @Environment(AppState.self) private var appState
    /// Its hint id: the list's, or the empty plot's.
    var id = "analysis.addSource"

    var body: some View {
        Menu {
            Button("From This Mac…") { Task { await appState.projectSession.workspace.openWithPicker() } }
            Button("From Research") { appState.navigateTo(.research) }
            Button("From Storage") { appState.navigateTo(.storage) }
        } label: {
            Label("Add Source", systemImage: "plus")
        }
        .help(Text("Add a spectrum, an image or a photometry table to the project: it refers to the file where it is"))
        .pointable(id)
    }
}

/// What the project's list does with its sources (plan 67 4b, D2): Remove
/// from Project — the reference, never the file — that ⌘Z puts back; a
/// member this Mac could not find, located or removed.
@MainActor
struct SpecProjectListActions {
    let session: SpecProjectSession
    let undo: UndoManager?

    /// Remove from Project: ⌘Z puts back the same entry, as it was.
    func remove(_ id: UUID) {
        guard let removed = session.removeFromProject(id) else { return }
        Self.registerRemoved(undo, session, removed)
    }

    /// ⌘Z puts `removed` back, and ⇧⌘Z takes it out again. The manager keeps
    /// these steps, so they hold it weakly.
    private static func registerRemoved(_ undo: UndoManager?, _ session: SpecProjectSession, _ removed: SpecProjectSession.Removed) {
        guard let undo else { return }
        undo.registerUndo(withTarget: session) { [weak undo] session in
            MainActor.assumeIsolated {
                Task { await session.restore(removed) }
                // Registered now, while undoing, so it is a redo.
                undo?.registerUndo(withTarget: session) { [weak undo] session in
                    MainActor.assumeIsolated {
                        guard session.projects.open?.project.id == removed.projectID, let id = removed.shownID,
                              let again = session.removeFromProject(id) else { return }
                        registerRemoved(undo, session, again)
                    }
                }
            }
        }
        undo.setActionName(String(localized: "Remove from Project"))
    }

    /// Takes out a member this Mac could not find: ⌘Z puts it back, ⇧⌘Z
    /// takes it again.
    func removeMissing(_ entry: SpecProject.Source) {
        guard let project = session.projects.open?.project.id else { return }
        session.removeMissing(entry)
        Self.registerMissing(undo, session, entry, of: project, present: true)
    }

    private static func registerMissing(_ undo: UndoManager?, _ session: SpecProjectSession, _ entry: SpecProject.Source,
                                        of project: String, present: Bool) {
        guard let undo else { return }
        undo.registerUndo(withTarget: session) { [weak undo] session in
            MainActor.assumeIsolated {
                guard session.projects.open?.project.id == project else { return }
                if present { session.restoreMissing(entry, of: project) } else { session.removeMissing(entry) }
                registerMissing(undo, session, entry, of: project, present: !present)
            }
        }
        undo.setActionName(String(localized: "Remove from Project"))
    }

    /// The person finds the file of a member this Mac could not: the same
    /// entry, shown as it was kept.
    func locate(_ entry: SpecProject.Source) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = (SpecViewerModel.fileExtensions + ["gz"]).compactMap { UTType(filenameExtension: $0) }
        panel.message = String(localized: "Where is \(entry.name)?")
        Task {
            guard await UIPresentations.shared.runModal(panel, "Locate") == .OK, let url = panel.url else { return }
            await session.locate(entry, at: url)
        }
    }

    func showInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

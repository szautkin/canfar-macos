// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// What the project's controls do, for the bar and the empty viewer alike:
/// copying and removing each ask the person first.
struct SpecProjectActions {
    let new: () -> Void
    let open: (SpecProjectStore.Entry) -> Void
    let copyToStorage: () -> Void
    let removeMacCopy: () -> Void
    /// Delete Project… — asked first, saying what goes and what stays (plan 67 D2).
    let delete: () -> Void
}

/// Over the sources: the project open, where it is kept, and its saving —
/// or that none is; New, Open, Copy to Storage and Close (plan 55 tier 1.3).
/// Where it is kept is said once when it cannot be the person's storage;
/// then the badge says it.
struct SpecProjectBar: View {
    @Bindable var session: SpecProjectSession
    /// Why the last project could not be opened.
    var problem: String?
    let actions: SpecProjectActions
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        let store = session.projects
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "folder").foregroundStyle(.secondary).accessibilityHidden(true)
                if let open = store.open {
                    Text(open.project.title).font(.callout.bold()).lineLimit(1).truncationMode(.middle)
                        .help(String(localized: "Kept in \(store.location(of: open.entry))"))
                    SpecPlaceBadge(place: open.entry.place, saved: savedAt(store))
                    // A save that failed, or waits for storage, on this line: never a line
                    // of its own that pushes the sources down. The activity bar says it too, with Retry.
                    if let why = saveProblem(store) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .help(why)
                            .accessibilityLabel(Text(why))
                    }
                } else {
                    Text("No project").font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                SpecProjectMenu(session: session, actions: actions) { Image(systemName: "ellipsis.circle") }
                    .iconMenu()
                    .accessibilityLabel(Text("Project"))
                    .pointable("analysis.projectMenu")
            }
            if let problem {
                Text(problem).font(.caption2).foregroundStyle(.red).lineLimit(3)
            }
            if store.open == nil, let note = store.listNote {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if store.listIsLoading { ProgressView().controlSize(.mini) }
                    Text(note).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            if let note = session.assistantNote {
                // Who changed the list, said (plan 67 4b decision 3): an assistant's call, not the person.
                SpecAssistantNoteLine(session: session, note: note, undo: undoManager)
            }
            if store.open?.entry.place == .mac, !store.device.saidKeptHere, let why = store.storageUnavailable {
                HStack(alignment: .top, spacing: 6) {
                    Text(why).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button { store.keptHereSaid() } label: { Text("OK").hitArea() }.buttonStyle(.borderless).font(.caption2)
                }
            }
            if store.macCopyOfOpen != nil {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("A copy is on this Mac too.").font(.caption2).foregroundStyle(.secondary)
                    Button("Remove It…", action: actions.removeMacCopy)
                        .buttonStyle(.borderless).font(.caption2)
                        .pointable("analysis.removeMacCopy", opens: "Remove the Copy on This Mac?")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .task { await store.refresh() }
        .pointableArea("analysis.project", label: String(localized: "Project"))
    }

    /// When the open project was last saved, said by its badge.
    private func savedAt(_ store: SpecProjectStore) -> Date? {
        if case .saved(let when) = store.status { return when }
        return nil
    }

    /// Why the last save did not reach where the project is kept.
    private func saveProblem(_ store: SpecProjectStore) -> String? {
        switch store.status {
        case .waiting(let why), .failed(let why): return why
        default: return nil
        }
    }
}

/// What an assistant added to the project's list or took out of it, with
/// the way back: Remove from Project, or Put It Back.
struct SpecAssistantNoteLine: View {
    let session: SpecProjectSession
    let note: SpecProjectSession.AssistantNote
    let undo: UndoManager?

    var body: some View {
        // The sentence on its own lines — a long file's name shortened in its middle, whole on hover —
        // and its buttons on one row beneath (seen live, 2026-11-13: four lines, the buttons beside).
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "sparkles").foregroundStyle(.secondary).accessibilityHidden(true)
                Group {
                    switch note.what {
                    case .added: Text(String(localized: "An assistant added \(note.name)."))
                    case .removed: Text(String(localized: "An assistant removed \(note.name) from the project."))
                    }
                }
                .font(.caption2).foregroundStyle(.secondary)
                .lineLimit(2).truncationMode(.middle)
                .help(note.name)
            }
            HStack(spacing: 10) {
                switch note.what {
                case .added(let id):
                    Button { SpecProjectListActions(session: session, undo: undo).remove(id) } label: {
                        Text("Remove from Project").hitArea()
                    }
                    .help(Text("Its file stays where it is"))
                    .pointable("analysis.added.remove")
                case .removed(let removed):
                    Button {
                        session.assistantNote = nil
                        Task { await session.restore(removed) }
                    } label: {
                        Text("Put It Back").hitArea()
                    }
                    .help(Text("The same entry, as it was"))
                    .pointable("analysis.removed.putBack")
                }
                Button { session.assistantNote = nil } label: { Text("OK").hitArea() }
                    .pointable("analysis.added.ok")
            }
            .buttonStyle(.borderless).font(.caption2)
            .padding(.leading, 20)
        }
        .accessibilityElement(children: .contain)
    }
}

/// The project's menu: New, Open, Copy to CANFAR Storage, Remove the Copy
/// on This Mac, Close — each there when it can be done, and why not when not.
struct SpecProjectMenu<MenuLabel: View>: View {
    @Bindable var session: SpecProjectSession
    let actions: SpecProjectActions
    @ViewBuilder var label: MenuLabel

    var body: some View {
        let store = session.projects
        Menu {
            Button("New Project…", action: actions.new)
            Menu("Open Project") { SpecOpenProjectItems(store: store, open: actions.open) }
            if store.open?.entry.place == .mac {
                Divider()
                Button("Copy to CANFAR Storage…", action: actions.copyToStorage)
                    .disabled(!store.canCopyToStorage)
                    .help(Text(store.storageUnavailable
                               ?? store.storageHasName.map { String(localized: "Your storage has a project “\($0)” already") }
                               ?? String(localized: "It opens on any Mac you sign in on; the copy on this Mac stays until you remove it")))
            }
            if store.macCopyOfOpen != nil {
                Divider()
                Button("Remove the Copy on This Mac…", action: actions.removeMacCopy)
            }
            Divider()
            Button("Close Project") { Task { await session.leaveProject() } }.disabled(store.open == nil)
            Button("Delete Project…", role: .destructive, action: actions.delete).disabled(store.open == nil)
        } label: {
            label
        }
        .help(Text("New, open or close a project: the spectra worked on together, kept in your storage or on this Mac"))
        .task { await store.refresh() }
    }
}

/// Open Project ▾ on the start screen: the projects there are.
struct SpecOpenProjectMenu: View {
    @Bindable var session: SpecProjectSession
    let open: (SpecProjectStore.Entry) -> Void

    var body: some View {
        Menu("Open Project") { SpecOpenProjectItems(store: session.projects, open: open) }
            .help(Text("A project made before: in your CANFAR storage or on this Mac"))
            .task { await session.projects.refresh() }
    }
}

/// The projects there are, by their titles, each with where it is kept;
/// what the list waits for, said.
struct SpecOpenProjectItems: View {
    let store: SpecProjectStore
    let open: (SpecProjectStore.Entry) -> Void

    var body: some View {
        if let note = store.listNote { Text(note) }
        if store.entries.isEmpty, !store.listIsLoading { Text("No projects yet") }
        ForEach(store.entries) { entry in
            Button { open(entry) } label: {
                Label(store.title(of: entry), systemImage: entry.place == .storage ? "icloud" : "laptopcomputer")
            }
        }
    }
}

/// Where a project is kept, as a badge.
struct SpecPlaceBadge: View {
    let place: SpecProjectPlace
    /// When the project was last saved, in this session: said with where it is kept.
    var saved: Date? = nil

    var body: some View {
        Image(systemName: place == .storage ? "icloud" : "laptopcomputer")
            .font(.caption)
            .foregroundStyle(.secondary)
            .help(help)
            .accessibilityLabel(Text(place.said))
    }

    private var help: Text {
        guard let saved else { return Text(place == .storage ? "Kept in your CANFAR storage" : "Kept on this Mac") }
        let time = saved.formatted(date: .omitted, time: .shortened)
        return place == .storage ? Text("Kept in your CANFAR storage; saved at \(time)") : Text("Kept on this Mac; saved at \(time)")
    }
}

/// A new project: its name and where it is kept — CANFAR storage first;
/// this Mac when the person chooses, or when there is no storage to keep it
/// in (plan 55 tier 1.3). It starts empty; what is open goes in when the
/// person says so (plan 67 4b decision 1).
struct SpecNewProjectSheet: View {
    @Bindable var session: SpecProjectSession
    let done: () -> Void
    @State private var name = ""
    @State private var place = SpecProjectPlace.storage
    @State private var problem: String?
    @State private var working = false
    @State private var askingToAdd = false

    var body: some View {
        let store = session.projects
        VStack(alignment: .leading, spacing: 14) {
            Text("New Project").font(.title2.bold())
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit { create() }
                .pointable("analysis.newProject.name")
            let kept = SpecProjectStore.keptName(name)
            if !kept.isEmpty, kept != name.trimmingCharacters(in: .whitespacesAndNewlines) {
                Text(String(localized: "Kept as “\(kept)”: CANFAR storage takes no spaces or accents in a name."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Picker("Kept", selection: $place) {
                Text("In your CANFAR storage").tag(SpecProjectPlace.storage)
                Text("On this Mac").tag(SpecProjectPlace.mac)
            }
            .pickerStyle(.radioGroup)
            .disabled(store.storage != .available)
            .pointable("analysis.newProject.place")
            Group {
                if let why = store.storageUnavailable {
                    Text(why)
                } else if place == .storage {
                    Text("In \(StorageProjectPlace.folder)/\(SpecProjectStore.keptName(name).isEmpty ? "…" : SpecProjectStore.keptName(name))/ — it opens on any Mac you sign in on, and offline from this one.")
                } else {
                    Text("Only on this Mac. You can make it again in your storage later.")
                }
            }
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Group {
                if session.workspace.isEmpty {
                    Text("It starts empty: add spectra, images or photometry to it from its list. Marks stay with each file.")
                } else {
                    Text("You are asked next whether to add what is open. Marks stay with each file.")
                }
            }
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(problem).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", action: done).keyboardShortcut(.cancelAction)
                Button("Create") { create() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(working || SpecProjectStore.problem(with: name) != nil)
                    .pointable("analysis.newProject.create")
            }
        }
        .padding(20)
        .frame(width: 440)
        .uiPresented("Add What Is Open?", .confirmation, isPresented: $askingToAdd)
        .confirmationDialog(String(localized: "Add what is open to “\(name.trimmingCharacters(in: .whitespacesAndNewlines))”?"),
                            isPresented: $askingToAdd, titleVisibility: .visible) {
            Button("Add") { make(adding: true) }
            Button("Start Empty") { make(adding: false) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(String(localized: "\(openNames): the project refers to each file where it is. Start Empty closes them; their files stay."))
        }
        .onAppear {
            store.refreshStorage()
            place = store.defaultPlace
            // The object's name, else the file's without its extension:
            // "TOI-1235.01" keeps its ".01".
            name = session.workspace.selected.map { $0.spectrum?.observation.object ?? $0.url.deletingPathExtension().lastPathComponent } ?? ""
        }
    }

    /// What is open, by file.
    private var openNames: String {
        (session.workspace.sources.map(\.url) + session.workspace.images.map(\.url) + session.workspace.photometry.map(\.url)).map(\.lastPathComponent).joined(separator: ", ")
    }

    /// Create: with something open, the person says first whether it goes in.
    private func create() {
        guard SpecProjectStore.problem(with: name) == nil, !working else { return }
        if session.workspace.isEmpty { make(adding: false) } else { askingToAdd = true }
    }

    private func make(adding: Bool) {
        guard SpecProjectStore.problem(with: name) == nil, !working else { return }
        working = true
        problem = nil
        let where_ = session.projects.storage == .available ? place : .mac
        Task {
            do {
                try await session.createProject(named: name, in: where_, adding: adding)
                done()
            } catch {
                problem = Problem(error).message
            }
            working = false
        }
    }
}

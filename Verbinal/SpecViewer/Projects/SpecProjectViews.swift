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
}

/// Over the sources: the project open, where it is kept, and its saving —
/// or that none is; New, Open, Copy to Storage and Close (plan 55 tier 1.3).
/// Where it is kept is said once when it cannot be the person's storage;
/// then the badge says it.
struct SpecProjectBar: View {
    @Bindable var model: SpecViewerModel
    /// Why the last project could not be opened.
    var problem: String?
    let actions: SpecProjectActions

    var body: some View {
        let store = model.projects
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: "folder").foregroundStyle(.secondary).accessibilityHidden(true)
                if let open = store.open {
                    Text(open.project.title).font(.callout.bold()).lineLimit(1).truncationMode(.middle)
                        .help(String(localized: "Kept in \(store.location(of: open.entry))"))
                    SpecPlaceBadge(place: open.entry.place)
                } else {
                    Text("No project").font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                SpecProjectMenu(model: model, actions: actions) { Image(systemName: "ellipsis.circle") }
                    .iconMenu()
                    .accessibilityLabel(Text("Project"))
                    .pointable("spec.projectMenu")
            }
            if let problem {
                Text(problem).font(.caption2).foregroundStyle(.red).lineLimit(3)
            }
            if let line = statusLine(store) {
                Text(line).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            if store.open == nil, let note = store.listNote {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if store.listIsLoading { ProgressView().controlSize(.mini) }
                    Text(note).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            if !model.projectMissing.isEmpty {
                Text(String(localized: "Not on this Mac: \(model.projectMissing.map(\.name).joined(separator: ", "))"))
                    .font(.caption2).foregroundStyle(.orange).lineLimit(3)
                    .help(Text("Kept in the project: open it from Research or your storage, and it is shown"))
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
                        .pointable("spec.removeMacCopy", opens: "Remove the Copy on This Mac?")
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .task { await store.refresh() }
        .pointableArea("spec.project", label: String(localized: "Project"))
    }

    private func statusLine(_ store: SpecProjectStore) -> String? {
        switch store.status {
        case .idle: return nil
        case .saving: return String(localized: "Saving…")
        case .saved(let when): return String(localized: "Saved \(when.formatted(date: .omitted, time: .shortened))")
        case .waiting(let why), .failed(let why): return why
        }
    }
}

/// The project's menu: New, Open, Copy to CANFAR Storage, Remove the Copy
/// on This Mac, Close — each there when it can be done, and why not when not.
struct SpecProjectMenu<MenuLabel: View>: View {
    @Bindable var model: SpecViewerModel
    let actions: SpecProjectActions
    @ViewBuilder var label: MenuLabel

    var body: some View {
        let store = model.projects
        Menu {
            Button("New Project…", action: actions.new)
            Menu("Open Project") {
                if let note = store.listNote { Text(note) }
                if store.entries.isEmpty, !store.listIsLoading { Text("No projects yet") }
                ForEach(store.entries) { entry in
                    Button { actions.open(entry) } label: {
                        Label(entry.name, systemImage: entry.place == .storage ? "icloud" : "laptopcomputer")
                    }
                }
            }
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
            Button("Close Project") { model.closeProject() }.disabled(store.open == nil)
        } label: {
            label
        }
        .help(Text("New, open or close a project: the spectra worked on together, kept in your storage or on this Mac"))
        .task { await store.refresh() }
    }
}

/// Where a project is kept, as a badge.
struct SpecPlaceBadge: View {
    let place: SpecProjectPlace

    var body: some View {
        Image(systemName: place == .storage ? "icloud" : "laptopcomputer")
            .font(.caption)
            .foregroundStyle(.secondary)
            .help(Text(place == .storage ? "Kept in your CANFAR storage" : "Kept on this Mac"))
            .accessibilityLabel(Text(place.said))
    }
}

/// A new project of the spectra open: its name and where it is kept —
/// CANFAR storage first; this Mac when the person chooses, or when there is
/// no storage to keep it in (plan 55 tier 1.3).
struct SpecNewProjectSheet: View {
    @Bindable var model: SpecViewerModel
    let done: () -> Void
    @State private var name = ""
    @State private var place = SpecProjectPlace.storage
    @State private var problem: String?
    @State private var working = false

    var body: some View {
        let store = model.projects
        VStack(alignment: .leading, spacing: 14) {
            Text("New Project").font(.title2.bold())
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit { create() }
                .pointable("spec.newProject.name")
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
            .pointable("spec.newProject.place")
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
                if model.isEmpty {
                    Text("No spectra are open: it starts empty, and keeps those you open. Marks stay with each file.")
                } else if model.images.isEmpty, model.photometry.isEmpty {
                    Text(String(localized: "It keeps the spectra open (\(model.sources.count)), with their units, lines and z. Marks stay with each file."))
                } else {
                    Text(String(localized: "It keeps what is open — \(model.sources.count) spectra, \(model.images.count) images, \(model.photometry.count) photometry tables — with the spectra's units, lines and z. Marks stay with each file."))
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
                    .pointable("spec.newProject.create")
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            store.refreshStorage()
            place = store.defaultPlace
            // The object's name, else the file's without its extension:
            // "TOI-1235.01" keeps its ".01".
            name = model.selected.map { $0.spectrum?.observation.object ?? $0.url.deletingPathExtension().lastPathComponent } ?? ""
        }
    }

    private func create() {
        guard SpecProjectStore.problem(with: name) == nil, !working else { return }
        working = true
        problem = nil
        let where_ = model.projects.storage == .available ? place : .mac
        Task {
            do {
                try await model.createProject(named: name, in: where_)
                done()
            } catch {
                problem = Problem(error).message
            }
            working = false
        }
    }
}

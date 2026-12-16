// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Spec Viewer's Add to Project (plan 69, the person's flow): a file looked
/// at in Spec Viewer goes into a Remote Analysis project — the one open, one
/// opened with it, or a new one — with what was said of it there. Shown only
/// signed in: Remote Analysis is locked until then. The app gives it to Spec
/// Viewer, which names no project. `inMenu`: a row's menu item, not the
/// Source pane's button.
struct AddToProjectMenu: View {
    @Environment(AppState.self) private var appState
    let file: SpecSourceFile
    var inMenu = false

    var body: some View {
        if appState.isAuthenticated {
            let session = appState.projectSession
            if let open = session.projects.open, session.workspace.isOpen(file.url) {
                Button { appState.navigateTo(.remoteAnalysis) } label: {
                    Label(String(localized: "In “\(open.project.title)”"), systemImage: "checkmark.circle")
                }
                .help(Text("In the project open in Remote Analysis: show it there"))
                .pointable("spec.inProject")
            } else if inMenu {
                menu(session)
            } else {
                menu(session)
                    .menuStyle(.button)
                    .buttonStyle(.bordered)
                    .fixedSize()
                    .help(Text("Add this file to a Remote Analysis project, to run analyses on it: it refers to the file where it is"))
                    .pointable("spec.addToProject")
            }
        }
    }

    private func menu(_ session: SpecProjectSession) -> some View {
        Menu {
            if let open = session.projects.open {
                Button(String(localized: "Add to “\(open.project.title)”")) { add() }
                Divider()
            }
            let others = session.projects.entries.filter { $0 != session.projects.open?.entry }
            if !others.isEmpty {
                Menu("Open Project with It") {
                    ForEach(others) { entry in
                        Button(session.projects.title(of: entry)) { open(entry) }
                    }
                }
            }
            Button("New Project with It…") { newProject() }
        } label: {
            Label("Add to Project", systemImage: "plus.rectangle.on.folder")
        }
    }

    /// Into the project open; Spec Viewer stays, the menu saying it is in.
    private func add() {
        Task {
            do throws(AddToProjectRefusal) {
                try await appState.addToProject(file, by: .person)
            } catch {
                appState.projectSession.projects.tell(error.message, about: String(localized: "Add \(file.url.lastPathComponent) to the project"))
            }
        }
    }

    /// The project opened in Remote Analysis, then the file added to it.
    private func open(_ entry: SpecProjectStore.Entry) {
        let session = appState.projectSession
        Task {
            do {
                try await session.openProject(entry) { await appState.locate($0) }
                if !session.workspace.isOpen(file.url) { try await appState.addToProject(file, by: .person) }
                appState.navigateTo(.remoteAnalysis)
            } catch {
                session.projects.tell(Problem(error).message, about: String(localized: "Add \(file.url.lastPathComponent) to the project"))
            }
        }
    }

    /// A new project holding it: what Remote Analysis has open is closed —
    /// a project's own is saved — the file opened there, and New Project
    /// asks, as it does, whether to take what is open.
    private func newProject() {
        let session = appState.projectSession
        Task {
            if session.projects.open != nil { await session.leaveProject() }
            do throws(AddToProjectRefusal) {
                try await appState.addToProject(file, by: .person)
            } catch {
                // With no project open, the workspace takes it as it is, and New Project asks to keep it.
                if case .spectrum? = await session.workspace.openItem(file.url, said: file.said, by: .person),
                   let choice = file.choice, let source = session.workspace.selected { session.workspace.choose(choice, of: source.id) }
            }
            appState.navigateTo(.remoteAnalysis)
            appState.remoteAnalysis.newProjectPresented = true
        }
    }
}

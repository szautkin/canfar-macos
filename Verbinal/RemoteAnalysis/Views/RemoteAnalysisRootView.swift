// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Remote Analysis's screen (plan 69): a project — its sources, their plot
/// and the analyses run on them on CANFAR. The panes are the workspace's,
/// as Spec Viewer shows them, with the project's bar and the side pane's
/// Source · Analyses · Project. With no project, how to start one.
struct RemoteAnalysisRootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    @State private var projectProblem: String?
    @State private var confirmingCopy = false
    @State private var confirmingRemoval = false
    private var tile: RemoteAnalysisModel { appState.remoteAnalysis }
    private var session: SpecProjectSession { tile.session }
    private var model: SpecViewerModel { tile.workspace }

    /// Remote Analysis's controls' ids: `analysis.fit`, `analysis.run` (plan 69 D4).
    static let idPrefix = "analysis"

    var body: some View {
        Group {
            // A project open shows its layout, even empty, to add to (plan 67 4b).
            if session.showsLayout {
                HSplitView {
                    sources
                        .frame(minWidth: SpecPanes.listMin, idealWidth: 210, maxWidth: 300)
                        // The room goes to the side pane, then to the list, and the plot takes the rest. With no
                        // order said, a first source opened divided it anew, and the side pane's tabs moved in a
                        // window less than 1150 wide.
                        .layoutPriority(-1)
                    SpecPlotPane(model: model, overlay: appState.resultOverlay) {
                        if session.projectOpening.isEmpty { noSourceYet } else { projectOpening }
                    }
                        .frame(minWidth: SpecPanes.plotMin, maxWidth: .infinity, maxHeight: .infinity)
                        .layoutPriority(-2)
                    // From the top, whatever it shows: its tabs never move (the person, 2026-11-13: they jumped
                    // between Source, Analyses and Project in an empty project). Centred across: its width is its
                    // content's to say — a frame of its own let the split view squeeze the Inspector past it.
                    detail
                        .frame(minWidth: SpecPanes.inspectorMin, idealWidth: 280, maxWidth: 380, maxHeight: .infinity, alignment: .top)
                }
            } else {
                switch model.document.state {
                case .opening(let stage, _): SpecOpening(stage: stage)
                default: emptyState
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) { SpecProblemBanner(model: model) }
        .remoteAnalysisSheets(session: session, tile: tile, problem: $projectProblem,
                              confirmingCopy: $confirmingCopy, confirmingRemoval: $confirmingRemoval)
        .dropDestination(for: URL.self) { urls, _ in
            // Into the project open, as Add Source ▸ From This Mac.
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty, let entry = session.projects.open?.entry else { return false }
            Task {
                // Stops if another project is opened meanwhile: the rest are not its.
                for url in files where session.projects.open?.entry == entry { await model.open(url) }
            }
            return true
        }
        .environment(\.controlIDPrefix, Self.idPrefix)
    }

    /// The project's bar, then what is open — its members not found too.
    private var sources: some View {
        let list = SpecProjectListActions(session: session, undo: undoManager)
        let waiting = session.projectOpening.map { SpecWaitingSource(id: $0.id, name: $0.name, kind: $0.kind ?? .spectrum) }
        return SpecSourcesList(model: model, waiting: waiting) {
            SpecProjectBar(session: session, problem: projectProblem, actions: projectActions)
            Divider()
        } more: {
            if !session.projectMissing.isEmpty {
                Section {
                    ForEach(session.projectMissing) { entry in missingRow(entry, list) }
                } header: {
                    SpecSourcesList<EmptyView, EmptyView, EmptyView, EmptyView>.header("Not on This Mac")
                }
            }
        } rowMenu: { id, file in
            // Out of the project — never its file (D2); the file itself, apart, by its owner.
            Button("Remove from Project") { list.remove(id) }
            Divider()
            Button("Delete…", role: .destructive) { Task { await session.askToDeleteFile(id) } }
            Divider()
            Button("Show in Finder") { list.showInFinder(file) }
        } footer: {
            // Bordered, at the regular size: a borderless pull-down is 16 points high whatever its frame (plan 59 3.4).
            SpecAddSourceMenu()
                .menuStyle(.button)
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .fixedSize()
        }
    }

    /// A project opening, before its first file is read: never "No source
    /// yet" over a list of the sources on their way.
    private var projectOpening: some View {
        ProgressView {
            Text("Opening \(session.projects.open?.project.title ?? "")…")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// A project with nothing shown yet (plan 67 4b).
    private var noSourceYet: some View {
        ContentUnavailableView {
            Label("No source yet", systemImage: "chart.xyaxis.line")
        } description: {
            Text("Add a spectrum, an image or a photometry table to it.")
        } actions: {
            SpecAddSourceMenu(id: "analysis.emptyAddSource").fixedSize()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// One pane, three faces: the source and its marks, the analyses — the
    /// Inspector, the CANFAR chip at its top (plan 55 2.4, 2.6) — or the project.
    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            Picker("Side pane", selection: Bindable(tile).detailPane) {
                Text("Source").tag(RemoteAnalysisModel.DetailPane.spectrum)
                Text("Analyses").tag(RemoteAnalysisModel.DetailPane.analyses)
                if session.projects.open != nil {
                    Text("Project").tag(RemoteAnalysisModel.DetailPane.project)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .pointable("analysis.detailPane")
            switch tile.detailPane {
            case .analyses:
                CanfarChip { tile.getReadyPresented = true }
                    .padding(.horizontal, 10)
                AnalysisInspector()
            case .project:
                SpecProjectPane(session: session, delete: projectActions.delete)
            case .spectrum:
                if model.isEmpty, !session.projectOpening.isEmpty {
                    projectOpening
                } else {
                    SpecSourcePane(model: model) { _ in EmptyView() }
                }
            }
        }
    }

    /// A member of the project this Mac could not find: kept in it, found
    /// again by Locate…, or taken out.
    private func missingRow(_ entry: SpecProject.Source, _ list: SpecProjectListActions) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).lineLimit(1).foregroundStyle(.secondary)
                Text("Not found on this Mac").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button { list.locate(entry) } label: { Text("Locate…").hitArea() }
                .buttonStyle(.borderless).font(.caption)
                .pointable("analysis.locate", opens: "Locate")
        }
        .help(Text("Kept in the project: open it from Research or your storage, or locate it, and it is shown"))
        .contextMenu {
            Button("Locate…") { list.locate(entry) }
            Divider()
            Button("Remove from Project") { list.removeMissing(entry) }
        }
    }

    private var projectActions: SpecProjectActions {
        SpecProjectActions(new: { tile.newProjectPresented = true }, open: { openProject($0) },
                           copyToStorage: { confirmingCopy = true }, removeMacCopy: { confirmingRemoval = true },
                           delete: { askToDeleteProject() })
    }

    /// Asks before the open project is deleted, saying what goes — read from
    /// where it is kept: never offline (plan 67 D2).
    private func askToDeleteProject() {
        projectProblem = nil
        Task {
            do { try await session.askToDeleteProject() } catch { projectProblem = Problem(error).message }
        }
    }

    /// Opens a project in place of what is open; each file found where it is.
    private func openProject(_ entry: SpecProjectStore.Entry) {
        projectProblem = nil
        Task {
            do {
                try await session.openProject(entry) { await appState.locate($0) }
            } catch is ProjectOpenSuperseded {
                // The person opened another: nothing to say.
            } catch {
                projectProblem = Problem(error).message
            }
        }
    }

    /// No project open (plan 67 4b): a new project, or one made before. Its
    /// sources come in from Add Source, or from Spec Viewer's Add to Project.
    /// Over it, why the last project did not open.
    private var emptyState: some View {
        VStack(spacing: 0) {
            if projectProblem != nil {
                SpecProjectBar(session: session, problem: projectProblem, actions: projectActions)
                    .frame(maxWidth: 420)
                Divider()
            }
            ContentUnavailableView {
                Label("Remote Analysis", systemImage: "function")
            } description: {
                Text("Analyses of spectra, images and photometry, run on CANFAR and kept in a project. Start one, or open one made before; add its sources here, or from Spec Viewer with Add to Project.")
            } actions: {
                HStack(spacing: 10) {
                    Button("New Project…") { tile.newProjectPresented = true }
                        .buttonStyle(.borderedProminent)
                        .pointable("analysis.newProject", opens: "New Project")
                    SpecOpenProjectMenu(session: session, open: { openProject($0) })
                        .fixedSize()
                        .pointable("analysis.emptyProjectMenu")
                }
            }
        }
    }
}

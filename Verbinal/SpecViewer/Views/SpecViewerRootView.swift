// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Spec Viewer's screen (plan 55 tier 1): what is open, and the selected
/// spectrum. With nothing open, how to open a spectrum, and the ones opened
/// lately. Opens from the file picker or a dropped file.
struct SpecViewerRootView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    @State private var exporting = false
    @State private var projectProblem: String?
    @State private var confirmingCopy = false
    @State private var confirmingRemoval = false
    private var model: SpecViewerModel { appState.specViewer }
    /// The project at work, which the panes and the bar show (plan 69: Remote Analysis's).
    private var session: SpecProjectSession { appState.projectSession }

    var body: some View {
        Group {
            // A project open shows its layout, even empty, to add to (plan 67 4b).
            if session.showsLayout {
                HSplitView {
                    SpecSourcesList(model: model, session: session, problem: projectProblem, actions: projectActions,
                                    list: SpecProjectListActions(session: session, undo: undoManager))
                        .frame(minWidth: 170, idealWidth: 210, maxWidth: 300)
                    plotPane
                        .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                    // From the top, whatever it shows: its tabs never move (the person, 2026-11-13: they jumped
                    // between Source, Analyses and Project in an empty project). Centred across: its width is its
                    // content's to say — a frame of its own let the split view squeeze the Inspector past it.
                    detail
                        .frame(minWidth: 220, idealWidth: 280, maxWidth: 380, maxHeight: .infinity, alignment: .top)
                }
            } else {
                switch model.document.state {
                case .opening(let stage, _): opening(stage)
                default: emptyState
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) { problemBanner }
        .uiPresented("Add to the Project?", .confirmation, item: Bindable(session).pendingAdd)
        // The question each button answers is the one shown (`presenting`): the dialog's dismissal clears
        // what is asked before a button's action runs — Add found nothing to add (seen live, 2026-11-13).
        .confirmationDialog(addQuestion, isPresented: Binding(get: { session.pendingAdd != nil }, set: { if !$0 { session.cancelAdd() } }),
                            titleVisibility: .visible, presenting: session.pendingAdd) { pending in
            Button("Add") { Task { await session.confirm(pending) } }
            Button("Cancel", role: .cancel) { session.cancelAdd() }
        } message: { _ in
            Text("The project refers to the file where it is: nothing is moved or copied.")
        }
        .uiPresented("Get Ready for Analyses", .sheet, isPresented: Bindable(appState.remoteAnalysis).getReadyPresented)
        .sheet(isPresented: Bindable(appState.remoteAnalysis).getReadyPresented) {
            GetReadySheet { appState.remoteAnalysis.getReadyPresented = false }
        }
        .uiPresented("Analysis Code", .sheet, isPresented: Binding(get: { appState.analyses.inspector.code != nil },
                                                                    set: { if !$0 { appState.analyses.inspector.code = nil } }))
        .sheet(item: Bindable(appState.analyses.inspector).code) { request in
            AnalysisCodeSheet(request: request) { appState.analyses.inspector.code = nil }
        }
        .uiPresented("Export Result", .sheet, isPresented: Binding(get: { appState.analyses.inspector.exporting != nil },
                                                                    set: { if !$0 { appState.analyses.inspector.exporting = nil } }))
        .sheet(item: Bindable(appState.analyses.inspector).exporting) { run in
            if let descriptor = appState.analyses.runner.catalog[run.analysis] {
                AnalysisExportView(run: run, descriptor: descriptor) { appState.analyses.inspector.exporting = nil }
            }
        }
        .uiPresented("New Project", .sheet, isPresented: Bindable(appState.remoteAnalysis).newProjectPresented)
        .sheet(isPresented: Bindable(appState.remoteAnalysis).newProjectPresented) { SpecNewProjectSheet(session: session) { appState.remoteAnalysis.newProjectPresented = false } }
        .uiPresented("Copy the Project to Your CANFAR Storage?", .confirmation, isPresented: $confirmingCopy)
        .confirmationDialog(String(localized: "Copy the Project to Your CANFAR Storage?"), isPresented: $confirmingCopy) {
            Button("Copy") { projectTask { try await session.copyProjectToStorage($0) } }
        } message: {
            Text("It is copied to \(StorageProjectPlace.folder)/\(SpecProjectStore.keptName(session.projects.open?.entry.name ?? ""))/ and opened from there, on any Mac you sign in on. The copy on this Mac stays until you remove it.")
        }
        .uiPresented("Delete the Project?", .confirmation, item: Bindable(session).deletionAsked)
        .confirmationDialog(session.deletionAsked.map { String(localized: "Delete the Project “\($0.title)”?") } ?? "",
                            isPresented: Binding(get: { session.deletionAsked != nil }, set: { if !$0 { session.deletionAsked = nil } }),
                            titleVisibility: .visible, presenting: session.deletionAsked) { deletion in
            Button(deletion.runs == 0 ? String(localized: "Delete Project") : String(localized: "Delete Project and Its Runs"), role: .destructive) {
                Task {
                    do { try await session.deleteProject(deletion.entry) } catch { projectProblem = Problem(error).message }
                }
            }
        } message: { deletion in
            Text(Self.deletionSaid(deletion))
        }
        .uiPresented("Delete the File?", .confirmation, item: Bindable(session).fileDeletionAsked)
        .confirmationDialog(session.fileDeletionAsked.map { String(localized: "Delete \($0.name)?") } ?? "",
                            isPresented: Binding(get: { session.fileDeletionAsked != nil }, set: { if !$0 { session.fileDeletionAsked = nil } }),
                            titleVisibility: .visible, presenting: session.fileDeletionAsked) { deletion in
            switch deletion.owner {
            case .mac:
                Button("Move to Trash", role: .destructive) {
                    Task {
                        do { try await session.trash(deletion) } catch { projectProblem = Problem(error).message }
                    }
                }
            case .research(let key):
                Button("Show in Research") { appState.showResearchRecord(key) }
            case .storage(let path):
                Button("Show in Storage") { appState.showStorageFolder((path as NSString).deletingLastPathComponent) }
            }
        } message: { deletion in
            Text(Self.fileDeletionSaid(deletion))
        }
        .uiPresented("Remove the Copy on This Mac?", .confirmation, isPresented: $confirmingRemoval)
        .confirmationDialog(String(localized: "Remove the Copy on This Mac?"), isPresented: $confirmingRemoval) {
            Button("Remove", role: .destructive) {
                // The copy's own name: one named before names were kept as storage takes them differs.
                projectTask { _ in
                    guard let copy = session.projects.macCopyOfOpen else { return }
                    try await session.projects.removeFromMac(copy.name)
                }
            }
        } message: {
            Text("The project stays in your CANFAR storage, and opens from there.")
        }
        .uiPresented("Export Spectrum", .sheet, isPresented: $exporting)
        .sheet(isPresented: $exporting) {
            let actions = marks
            SpecExportView(model: model, marks: actions.list.shown, selectedMark: actions.selected)
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            Task { await model.open(url) }
            return true
        }
    }

    /// What is selected, drawn: a spectrum's plot, photometry's SED, or an
    /// image's place until photometry mode draws it (plan 55 2.10).
    @ViewBuilder
    private var plotPane: some View {
        if model.isEmpty {
            // A project with nothing shown yet (plan 67 4b).
            if case .opening(let stage, _) = model.document.state {
                opening(stage)
            } else {
                ContentUnavailableView {
                    Label("No source yet", systemImage: "chart.xyaxis.line")
                } description: {
                    Text("Add a spectrum, an image or a photometry table to it.")
                } actions: {
                    SpecAddSourceMenu(id: "spec.emptyAddSource").fixedSize()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if let photometry = model.selectedPhotometry {
            SpecPhotometryPlot(photometry: photometry)
        } else if let image = model.selectedImage {
            SpecImagePane(image: image)
        } else {
            spectrumPane
        }
    }

    /// Spec Viewer's controls' ids: `spec.fit`, `spec.plot` (plan 69 D4).
    static let idPrefix = "spec"

    /// The plot, its units over it and the whole spectrum under it.
    private var spectrumPane: some View {
        let actions = marks
        let list = actions.list
        return VStack(spacing: 0) {
            SpecPlotToolbar(model: model, idPrefix: Self.idPrefix, markBand: model.display.band == nil ? nil : { actions.markBand() },
                            export: model.plot == nil ? nil : { exporting = true })
            Divider()
            switch model.plotState {
            case .ready(let plot) where plot.sourceID == model.selected?.id:
                SpectrumPlotView(model: model, data: plot, idPrefix: Self.idPrefix, title: model.selected?.title ?? "",
                                 marks: list.all, dimmed: list.dimmed, selectedMark: actions.selected,
                                 markLine: { actions.markLine(at: $0, text: $1) }, removeMark: { actions.remove($0) },
                                 overlay: appState.resultOverlay)
                    .padding(.trailing, 4)
                Divider()
                SpectrumOverview(model: model, data: plot, idPrefix: Self.idPrefix, marks: list.all, dimmed: list.dimmed,
                                 selectedMark: actions.selected)
            case .unavailable(let why):
                ContentUnavailableView {
                    Label(why, systemImage: "chart.xyaxis.line")
                } actions: {
                    Button("Show as the File") { model.setSpectralUnit(nil); model.setFluxUnit(nil) }
                        .pointable("spec.showAsFile")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            default:
                ProgressView { Text("Preparing the plot…").font(.caption) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    /// One pane, two faces: the source and its marks, or the analyses —
    /// the Inspector, the CANFAR chip at its top (plan 55 2.4, 2.6).
    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            Picker("Side pane", selection: Bindable(appState.remoteAnalysis).detailPane) {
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
            .pointable("spec.detailPane")
            if appState.remoteAnalysis.detailPane == .analyses {
                CanfarChip { appState.remoteAnalysis.getReadyPresented = true }
                    .padding(.horizontal, 10)
                AnalysisInspector()
            } else if appState.remoteAnalysis.detailPane == .project {
                SpecProjectPane(session: session, delete: projectActions.delete)
            } else if let image = model.selectedImage {
                SpecItemFacts.image(image)
            } else if let photometry = model.selectedPhotometry {
                SpecItemFacts.photometry(photometry)
            } else if let source = model.selected {
                let actions = marks
                SpecSourceDetail(source: source, focus: actions.selected, choose: { model.choose($0, of: source.id) },
                                 say: { model.setFacts($0, of: source.id) }) {
                    SpecMarksSection(filter: Bindable(model).display.markFilter, list: actions.list,
                                     unit: model.shownSpectralUnit ?? source.spectrum?.spectralUnit ?? .angstroms,
                                     selected: actions.selected, elsewhere: actions.elsewhere(),
                                     select: { actions.select($0) }, selectElsewhere: { actions.select($0, in: $1) },
                                     step: { actions.step(forward: $0) }, rename: { actions.rename($0, $1) },
                                     remove: { actions.remove($0) }, velocity: { model.useVelocity(from: $0) })
                }
            } else {
                ContentUnavailableView {
                    Label("No source", systemImage: "chart.xyaxis.line")
                } description: {
                    Text("Add one to see what was read from it, and its marks.")
                }
            }
        }
    }

    /// What another screen would add to the project open, asked (plan 67 4b decision 3).
    private var addQuestion: String {
        guard let pending = session.pendingAdd, let open = session.projects.open else { return "" }
        return String(localized: "Add \(pending.name) to “\(open.project.title)”?")
    }

    /// The marks, as the person changes them: ⌘Z takes a change back (plan 55 tier 1.4).
    private var marks: SpecMarkActions { SpecMarkActions(marks: appState.marks, viewer: model, undo: undoManager) }

    private var projectActions: SpecProjectActions {
        SpecProjectActions(new: { appState.remoteAnalysis.newProjectPresented = true }, open: { openProject($0) },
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

    /// What Delete Project… says goes, and what stays: one sentence each way.
    private static func deletionSaid(_ deletion: SpecProjectStore.Deletion) -> String {
        if deletion.places.count > 1 {
            return String(localized: "It goes from your CANFAR storage and this Mac, with its runs and their results (\(deletion.runs)). The files it refers to (\(deletion.references)) stay where they are, with their marks. This cannot be undone.")
        }
        if deletion.entry.place == .storage {
            return String(localized: "It goes from your CANFAR storage, with its runs and their results (\(deletion.runs)). The files it refers to (\(deletion.references)) stay where they are, with their marks. This cannot be undone.")
        }
        return String(localized: "It goes from this Mac, with its runs and their results (\(deletion.runs)). The files it refers to (\(deletion.references)) stay where they are, with their marks. This cannot be undone.")
    }

    /// Who deletes a file, and which other projects refer to it (plan 67 D2).
    private static func fileDeletionSaid(_ deletion: SpecProjectSession.FileDeletion) -> String {
        let who: String = switch deletion.owner {
        case .mac: String(localized: "Only this Mac has it: it goes to the Trash, and out of this project.")
        case .research: String(localized: "Research keeps it: it is deleted there, by Research's rules — never its last copy without asking.")
        case .storage: String(localized: "It is in your CANFAR storage: it is deleted there, in Storage, which asks first.")
        }
        let others = deletion.otherProjects.isEmpty ? String(localized: "No other project refers to it.")
            : String(localized: "These projects refer to it too, and keep it, shown as not found: \(deletion.otherProjects.joined(separator: ", ")).")
        return who + " " + others
    }

    /// `work` on the open project's name; what went wrong, said in the bar.
    private func projectTask(_ work: @escaping (String) async throws -> Void) {
        guard let name = session.projects.open?.entry.name else { return }
        projectProblem = nil
        Task {
            do { try await work(name) } catch { projectProblem = Problem(error).message }
        }
    }

    /// Opens a project in place of what is open; each file found where it is.
    private func openProject(_ entry: SpecProjectStore.Entry) {
        projectProblem = nil
        Task {
            do {
                try await session.openProject(entry) { await appState.locate($0) }
            } catch {
                projectProblem = Problem(error).message
            }
        }
    }

    /// No project and nothing open (plan 67 4b): a new project, one made
    /// before, or a spectrum opened without one, to look at — the analyses
    /// need a project (D3). Over it, why the last project did not open.
    private var emptyState: some View {
        VStack(spacing: 0) {
            if projectProblem != nil {
                SpecProjectBar(session: session, problem: projectProblem, actions: projectActions)
                    .frame(maxWidth: 420)
                Divider()
            }
            ViewerEmptyState(icon: "chart.xyaxis.line", title: "Spec Viewer",
                             message: "Open or drop a spectrum — a FITS table such as an _x1d, a one-dimensional image, an ESPaDOnS product, or a CSV or ECSV table — or, for the analyses, an image or photometry.",
                             recents: model.recentFiles, openRecent: { model.openRecent($0) }) {
                HStack(spacing: 10) {
                    Button("New Project…") { appState.remoteAnalysis.newProjectPresented = true }
                        .buttonStyle(.borderedProminent)
                        .pointable("spec.newProject", opens: "New Project")
                    SpecOpenProjectMenu(session: session, open: { openProject($0) })
                        .fixedSize()
                        .pointable("spec.emptyProjectMenu")
                    Button("Open…") { Task { await model.openWithPicker() } }
                        .help(Text("Opens a file without a project, to look at it: the analyses need a project"))
                        .pointable("spec.open", opens: "Open in Spec Viewer")
                }
            }
        }
    }

    private func opening(_ stage: String) -> some View {
        ProgressView { Text(stage).font(.caption.monospaced()) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var problemBanner: some View {
        if let problem = model.document.state.problem {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text(problem.message).font(.callout).lineLimit(3)
                Spacer()
                if let remedy = model.openRemedy {
                    // What the file does not say, the person can (plan 59 1.5).
                    Button("These Magnitudes Are AB") { Task { await model.openItem(remedy.url, said: remedy.facts) } }
                        .buttonStyle(.bordered)
                        .help("Opens it, its magnitudes taken as AB on your word: shown as said by you")
                        .pointable("spec.open.magnitudesAB")
                }
                Button("Dismiss") { model.openRemedy = nil; model.document.send(.close) }
                    .buttonStyle(.borderless)
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .padding(12)
        }
    }
}

/// The project, then the files open, each with the spectrum it shows; the
/// one selected is shown.
private struct SpecSourcesList: View {
    @Bindable var model: SpecViewerModel
    let session: SpecProjectSession
    let problem: String?
    let actions: SpecProjectActions
    let list: SpecProjectListActions

    var body: some View {
        VStack(spacing: 0) {
            SpecProjectBar(session: session, problem: problem, actions: actions)
            Divider()
            List(selection: $model.selectedID) {
                if !model.sources.isEmpty {
                    Section {
                        ForEach(model.sources) { source in
                            row(source.id, title: source.title, detail: source.listDetail, file: source.url)
                        }
                    } header: {
                        Self.header(model.images.isEmpty && model.photometry.isEmpty ? "Sources" : "Spectra")
                    }
                }
                if !model.images.isEmpty {
                    Section {
                        ForEach(model.images) { image in
                            row(image.id, title: image.title, detail: image.listDetail, file: image.url)
                        }
                    } header: {
                        Self.header("Images")
                    }
                }
                if !model.photometry.isEmpty {
                    Section {
                        ForEach(model.photometry) { table in
                            row(table.id, title: table.title, detail: table.listDetail, file: table.url)
                        }
                    } header: {
                        Self.header("Photometry")
                    }
                }
                if !session.projectMissing.isEmpty {
                    Section {
                        ForEach(session.projectMissing) { entry in missingRow(entry) }
                    } header: {
                        Self.header("Not on This Mac")
                    }
                }
            }
            .listStyle(.sidebar)
            Divider()
            HStack {
                if session.projects.open != nil {
                    // Bordered, at the regular size: a borderless pull-down is 16 points high whatever its frame (plan 59 3.4).
                    SpecAddSourceMenu()
                        .menuStyle(.button)
                        .buttonStyle(.bordered)
                        .controlSize(.regular)
                        .fixedSize()
                } else {
                    Button { Task { await model.openWithPicker() } } label: {
                        Label("Open…", systemImage: "plus").hitArea()
                    }
                    .buttonStyle(.borderless)
                    .help("A spectrum, an image or photometry: a FITS file, or a CSV or ECSV table")
                    .pointable("spec.addSource", opens: "Open in Spec Viewer")
                }
                Spacer()
            }
            .padding(8)
        }
    }

    /// A member of the project this Mac could not find: kept in it, found
    /// again by Locate…, or taken out.
    private func missingRow(_ entry: SpecProject.Source) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).lineLimit(1).foregroundStyle(.secondary)
                Text("Not found on this Mac").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Button { list.locate(entry) } label: { Text("Locate…").hitArea() }
                .buttonStyle(.borderless).font(.caption)
                .pointable("spec.locate", opens: "Locate")
        }
        .help(Text("Kept in the project: open it from Research or your storage, or locate it, and it is shown"))
        .contextMenu {
            Button("Locate…") { list.locate(entry) }
            Divider()
            Button("Remove from Project") { list.removeMissing(entry) }
        }
    }

    /// A kind's heading in the list, as tall as any target there (plan 59
    /// 3.4): read as a row by the accessibility tree, it was 19 pt.
    private static func header(_ title: LocalizedStringKey) -> some View {
        Text(title).frame(minHeight: 20)
    }

    /// One source of any kind: selected by its id, its file named when the
    /// pointer rests on it. In a project, its menu takes it out of the
    /// project — never its file (D2); with none, it closes it.
    private func row(_ id: UUID, title: String, detail: String, file: URL) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).lineLimit(1)
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .help(file.lastPathComponent)
        .tag(id)
        .contextMenu {
            if session.projects.open != nil {
                Button("Remove from Project") { list.remove(id) }
                // Its own action, apart, with its words (D2): the file itself, by its owner.
                Divider()
                Button("Delete…", role: .destructive) { Task { await session.askToDeleteFile(id) } }
            } else {
                Button("Close") { model.close(id) }
            }
            Divider()
            Button("Show in Finder") { list.showInFinder(file) }
        }
        .pointableItem(title) { model.selectedID = id }
    }
}

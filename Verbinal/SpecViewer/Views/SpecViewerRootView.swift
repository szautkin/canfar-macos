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

    var body: some View {
        Group {
            if model.isEmpty {
                switch model.document.state {
                case .opening(let stage, _): opening(stage)
                default: emptyState
                }
            } else {
                HSplitView {
                    SpecSourcesList(model: model, problem: projectProblem, actions: projectActions)
                        .frame(minWidth: 170, idealWidth: 210, maxWidth: 300)
                    plotPane
                        .frame(minWidth: 360, maxWidth: .infinity, maxHeight: .infinity)
                    detail
                        .frame(minWidth: 220, idealWidth: 280, maxWidth: 380, maxHeight: .infinity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) { problemBanner }
        .uiPresented("Get Ready for Analyses", .sheet, isPresented: Bindable(model).getReadyPresented)
        .sheet(isPresented: Bindable(model).getReadyPresented) { GetReadySheet { model.getReadyPresented = false } }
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
        .uiPresented("New Project", .sheet, isPresented: Bindable(model).newProjectPresented)
        .sheet(isPresented: Bindable(model).newProjectPresented) { SpecNewProjectSheet(model: model) { model.newProjectPresented = false } }
        .uiPresented("Copy the Project to Your CANFAR Storage?", .confirmation, isPresented: $confirmingCopy)
        .confirmationDialog(String(localized: "Copy the Project to Your CANFAR Storage?"), isPresented: $confirmingCopy) {
            Button("Copy") { projectTask { try await model.copyProjectToStorage($0) } }
        } message: {
            Text("It is copied to \(StorageProjectPlace.folder)/\(SpecProjectStore.keptName(model.projects.open?.entry.name ?? ""))/ and opened from there, on any Mac you sign in on. The copy on this Mac stays until you remove it.")
        }
        .uiPresented("Remove the Copy on This Mac?", .confirmation, isPresented: $confirmingRemoval)
        .confirmationDialog(String(localized: "Remove the Copy on This Mac?"), isPresented: $confirmingRemoval) {
            Button("Remove", role: .destructive) {
                // The copy's own name: one named before names were kept as storage takes them differs.
                projectTask { _ in
                    guard let copy = model.projects.macCopyOfOpen else { return }
                    try await model.projects.removeFromMac(copy.name)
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
        if let photometry = model.selectedPhotometry {
            SpecPhotometryPlot(photometry: photometry)
        } else if let image = model.selectedImage {
            SpecImagePane(image: image)
        } else {
            spectrumPane
        }
    }

    /// The plot, its units over it and the whole spectrum under it.
    private var spectrumPane: some View {
        let actions = marks
        let list = actions.list
        return VStack(spacing: 0) {
            SpecPlotToolbar(model: model, markBand: model.display.band == nil ? nil : { actions.markBand() },
                            export: model.plot == nil ? nil : { exporting = true })
            Divider()
            switch model.plotState {
            case .ready(let plot) where plot.sourceID == model.selected?.id:
                SpectrumPlotView(model: model, data: plot, marks: list.all, dimmed: list.dimmed, selectedMark: actions.selected,
                                 markLine: { actions.markLine(at: $0, text: $1) }, removeMark: { actions.remove($0) },
                                 result: appState.resultOverlay)
                    .padding(.trailing, 4)
                Divider()
                SpectrumOverview(model: model, data: plot, marks: list.all, dimmed: list.dimmed, selectedMark: actions.selected)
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
            Picker("Side pane", selection: Bindable(model).detailPane) {
                Text("Source").tag(SpecViewerModel.DetailPane.spectrum)
                Text("Analyses").tag(SpecViewerModel.DetailPane.analyses)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .pointable("spec.detailPane")
            if model.detailPane == .analyses {
                CanfarChip { model.getReadyPresented = true }
                    .padding(.horizontal, 10)
                AnalysisInspector()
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
                Spacer()
            }
        }
    }

    /// The marks, as the person changes them: ⌘Z takes a change back (plan 55 tier 1.4).
    private var marks: SpecMarkActions { SpecMarkActions(marks: appState.marks, viewer: model, undo: undoManager) }

    private var projectActions: SpecProjectActions {
        SpecProjectActions(new: { model.newProjectPresented = true }, open: { openProject($0) },
                           copyToStorage: { confirmingCopy = true }, removeMacCopy: { confirmingRemoval = true })
    }

    /// `work` on the open project's name; what went wrong, said in the bar.
    private func projectTask(_ work: @escaping (String) async throws -> Void) {
        guard let name = model.projects.open?.entry.name else { return }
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
                try await model.openProject(entry) { await appState.locate($0) }
            } catch {
                projectProblem = Problem(error).message
            }
        }
    }

    /// How to open a spectrum, and the projects; over it, the project open
    /// when it shows nothing yet — an empty one, or one none of whose files
    /// this Mac has.
    private var emptyState: some View {
        VStack(spacing: 0) {
            if model.projects.open != nil || projectProblem != nil {
                SpecProjectBar(model: model, problem: projectProblem, actions: projectActions)
                    .frame(maxWidth: 420)
                Divider()
            }
            ViewerEmptyState(icon: "chart.xyaxis.line", title: "Spec Viewer",
                             message: "Open or drop a spectrum — a FITS table such as an _x1d, a one-dimensional image, an ESPaDOnS product, or a CSV or ECSV table — or, for the analyses, an image or photometry.",
                             recents: model.recentFiles, openRecent: { model.openRecent($0) }) {
                HStack(spacing: 10) {
                    Button("Open…") { Task { await model.openWithPicker() } }
                        .buttonStyle(.borderedProminent)
                        .pointable("spec.open", opens: "Open in Spec Viewer")
                    if model.projects.open == nil {
                        SpecProjectMenu(model: model, actions: projectActions) { Label("Projects", systemImage: "folder") }
                            .fixedSize()
                            .pointable("spec.emptyProjectMenu")
                    }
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
    let problem: String?
    let actions: SpecProjectActions

    var body: some View {
        VStack(spacing: 0) {
            SpecProjectBar(model: model, problem: problem, actions: actions)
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
            }
            .listStyle(.sidebar)
            Divider()
            HStack {
                Button { Task { await model.openWithPicker() } } label: {
                    Label("Open…", systemImage: "plus").hitArea()
                }
                .buttonStyle(.borderless)
                .help("A spectrum, an image or photometry: a FITS file, or a CSV or ECSV table")
                .pointable("spec.addSource", opens: "Open in Spec Viewer")
                Spacer()
            }
            .padding(8)
        }
    }

    /// A kind's heading in the list, as tall as any target there (plan 59
    /// 3.4): read as a row by the accessibility tree, it was 19 pt.
    private static func header(_ title: LocalizedStringKey) -> some View {
        Text(title).frame(minHeight: 20)
    }

    /// One source of any kind: selected by its id, closed from its menu, its
    /// file named when the pointer rests on it.
    private func row(_ id: UUID, title: String, detail: String, file: URL) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).lineLimit(1)
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .help(file.lastPathComponent)
        .tag(id)
        .contextMenu {
            Button("Close") { model.close(id) }
        }
        .pointableItem(title) { model.selectedID = id }
    }
}

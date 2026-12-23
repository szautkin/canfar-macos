// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

// The panes both tiles show of a workspace (plan 69): Spec Viewer composes
// them as a viewer, Remote Analysis with its project and its analyses. What
// differs is given — a slot — so each pane is written once. Their controls'
// ids are under the screen's prefix (`controlIDPrefix`).

/// What is open, by kind, each with the spectrum it shows; the one selected
/// is shown. Above it, `top` (a project's bar); after the kinds, `more` (a
/// project's members not found); each row's menu, `rowMenu`; under it, `footer`.
struct SpecSourcesList<Top: View, More: View, RowMenu: View, Footer: View>: View {
    @Bindable var model: SpecViewerModel
    /// Sources on their way in, each listed where it will be, with a
    /// spinner, until its file is read: a project opening.
    var waiting: [SpecWaitingSource] = []
    @ViewBuilder var top: () -> Top
    @ViewBuilder var more: () -> More
    @ViewBuilder var rowMenu: (_ id: UUID, _ file: URL) -> RowMenu
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        VStack(spacing: 0) {
            top()
            List(selection: $model.selectedID) {
                if !model.sources.isEmpty || has(.spectrum) {
                    Section {
                        ForEach(model.sources) { source in
                            row(source.id, title: source.title, detail: source.listDetail, file: source.url)
                        }
                        waitingRows(.spectrum)
                    } header: {
                        Self.header(model.images.isEmpty && model.photometry.isEmpty && !has(.image) && !has(.photometry)
                                    ? "Sources" : "Spectra")
                    }
                }
                if !model.images.isEmpty || has(.image) {
                    Section {
                        ForEach(model.images) { image in
                            row(image.id, title: image.title, detail: image.listDetail, file: image.url)
                        }
                        waitingRows(.image)
                    } header: {
                        Self.header("Images")
                    }
                }
                if !model.photometry.isEmpty || has(.photometry) {
                    Section {
                        ForEach(model.photometry) { table in
                            row(table.id, title: table.title, detail: table.listDetail, file: table.url)
                        }
                        waitingRows(.photometry)
                    } header: {
                        Self.header("Photometry")
                    }
                }
                more()
            }
            .listStyle(.sidebar)
            Divider()
            HStack {
                footer()
                Spacer()
            }
            .padding(8)
        }
    }

    /// A kind's heading in the list, as tall as any target there (plan 59
    /// 3.4): read as a row by the accessibility tree, it was 19 pt.
    static func header(_ title: LocalizedStringKey) -> some View {
        Text(title).frame(minHeight: 20)
    }

    private func has(_ kind: SourceKind) -> Bool { waiting.contains { $0.kind == kind } }

    /// The sources of `kind` on their way in, after those read: the files
    /// are read in the list's order, so each is where it will be. Not
    /// selectable until read.
    private func waitingRows(_ kind: SourceKind) -> some View {
        ForEach(waiting.filter { $0.kind == kind }) { entry in
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: entry.name).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    Text("Opening…").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                ProgressView().controlSize(.small)
            }
            .help(Text(verbatim: entry.name))
            .accessibilityElement(children: .combine)
        }
    }

    /// One source of any kind: selected by its id, its file named when the
    /// pointer rests on it, its menu the screen's.
    private func row(_ id: UUID, title: String, detail: String, file: URL) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).lineLimit(1)
            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .help(file.lastPathComponent)
        .tag(id)
        .contextMenu { rowMenu(id, file) }
        .pointableItem(title) { model.selectedID = id }
    }
}

/// A source on its way into the list: its file's name and its kind, as a
/// project names it before the file is read.
struct SpecWaitingSource: Identifiable, Equatable {
    let id: String
    let name: String
    let kind: SourceKind
}

/// What is selected, drawn: a spectrum's plot with its units over it and
/// the whole spectrum under it, photometry's SED, or an image's place until
/// photometry mode draws it (plan 55 2.10). With nothing open, `empty`.
struct SpecPlotPane<Empty: View>: View {
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    @Environment(\.controlIDPrefix) private var idPrefix
    @Bindable var model: SpecViewerModel
    /// Drawn over the spectrum: a result on show (plan 59 2.7).
    var overlay: SpecPlotOverlay?
    @ViewBuilder var empty: () -> Empty
    @State private var exporting = false

    var body: some View {
        Group {
            if model.isEmpty {
                if case .opening(let stage, _) = model.document.state {
                    SpecOpening(stage: stage)
                } else {
                    empty()
                }
            } else if let photometry = model.selectedPhotometry {
                SpecPhotometryPlot(photometry: photometry)
            } else if let image = model.selectedImage {
                SpecImagePane(image: image)
            } else if model.selected == nil {
                // Only images or tables are open and none is picked: no plot is on its way.
                ContentUnavailableView("No source", systemImage: "chart.xyaxis.line")
            } else {
                spectrumPane
            }
        }
        .uiPresented("Export Spectrum", .sheet, isPresented: $exporting)
        .sheet(isPresented: $exporting) {
            let actions = marks
            SpecExportView(model: model, marks: actions.list.shown, selectedMark: actions.selected, overlay: overlay)
        }
    }

    /// The marks, as the person changes them: ⌘Z takes a change back (plan 55 tier 1.4).
    private var marks: SpecMarkActions { SpecMarkActions(marks: appState.marks, viewer: model, undo: undoManager) }

    private var spectrumPane: some View {
        let actions = marks
        let list = actions.list
        return VStack(spacing: 0) {
            SpecPlotToolbar(model: model, markBand: model.display.band == nil ? nil : { actions.markBand() },
                            export: model.plot == nil ? nil : { exporting = true })
            Divider()
            switch model.plotState {
            case .ready(let plot) where plot.sourceID == model.selected?.id:
                SpectrumPlotView(model: model, data: plot, title: model.selected?.title ?? "",
                                 marks: list.all, dimmed: list.dimmed, selectedMark: actions.selected,
                                 markLine: { actions.markLine(at: $0, text: $1) }, removeMark: { actions.remove($0) },
                                 overlay: overlay)
                    .padding(.trailing, 4)
                Divider()
                SpectrumOverview(model: model, data: plot, marks: list.all, dimmed: list.dimmed, selectedMark: actions.selected)
            case .unavailable(let why):
                ContentUnavailableView {
                    Label(why, systemImage: "chart.xyaxis.line")
                } actions: {
                    Button("Show as the File") { model.setSpectralUnit(nil); model.setFluxUnit(nil) }
                        .pointable("\(idPrefix).showAsFile")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            default:
                ProgressView { Text("Preparing the plot…").font(.caption) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

/// The selected source: what was read from it, and its marks; an image's or
/// a photometry table's facts. `actions` go with a source — what the screen
/// offers to do with its file, and what was said of it.
struct SpecSourcePane<Actions: View>: View {
    @Environment(AppState.self) private var appState
    @Environment(\.undoManager) private var undoManager
    @Bindable var model: SpecViewerModel
    @ViewBuilder var actions: (_ source: SpecSourceFile) -> Actions

    var body: some View {
        if let image = model.selectedImage {
            VStack(alignment: .leading, spacing: 0) {
                if let file = model.sourceFile(image.id) { actions(file) }
                SpecItemFacts.image(image)
            }
        } else if let photometry = model.selectedPhotometry {
            VStack(alignment: .leading, spacing: 0) {
                if let file = model.sourceFile(photometry.id) { actions(file) }
                SpecItemFacts.photometry(photometry)
            }
        } else if let source = model.selected {
            let marks = SpecMarkActions(marks: appState.marks, viewer: model, undo: undoManager)
            VStack(alignment: .leading, spacing: 0) {
                if let file = model.sourceFile(source.id) { actions(file) }
                SpecSourceDetail(source: source, focus: marks.selected, choose: { model.choose($0, of: source.id) },
                                 say: { model.setFacts($0, of: source.id) }) {
                    SpecMarksSection(filter: $model.display.markFilter, list: marks.list,
                                     unit: model.shownSpectralUnit ?? source.spectrum?.spectralUnit ?? .angstroms,
                                     selected: marks.selected, elsewhere: marks.elsewhere(),
                                     select: { marks.select($0) }, selectElsewhere: { marks.select($0, in: $1) },
                                     step: { marks.step(forward: $0) }, rename: { marks.rename($0, $1) },
                                     remove: { marks.remove($0) }, velocity: { model.useVelocity(from: $0) })
                }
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

/// A file being read: its stage.
struct SpecOpening: View {
    let stage: String

    var body: some View {
        ProgressView { Text(stage).font(.caption.monospaced()) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Why the last file did not open, over the screen, and the person's word
/// that would open it (plan 59 1.5).
struct SpecProblemBanner: View {
    @Environment(\.controlIDPrefix) private var idPrefix
    @Bindable var model: SpecViewerModel

    var body: some View {
        if let problem = model.document.state.problem {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .accessibilityHidden(true)
                Text(problem.message).font(.callout).lineLimit(3)
                Spacer()
                if let remedy = model.openRemedy {
                    Button("These Magnitudes Are AB") {
                        // Taken back at once: a second click would open the file twice.
                        model.openRemedy = nil
                        Task { await model.openItem(remedy.url, said: remedy.facts) }
                    }
                        .buttonStyle(.bordered)
                        .help("Opens it, its magnitudes taken as AB on your word: shown as said by you")
                        .pointable("\(idPrefix).open.magnitudesAB")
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

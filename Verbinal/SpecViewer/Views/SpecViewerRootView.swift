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
    private var model: SpecViewerModel { appState.specViewer }

    var body: some View {
        Group {
            if model.sources.isEmpty {
                switch model.document.state {
                case .opening(let stage, _): opening(stage)
                default: emptyState
                }
            } else {
                HSplitView {
                    SpecSourcesList(model: model)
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

    /// The plot, its units over it and the whole spectrum under it.
    private var plotPane: some View {
        let actions = marks
        let list = actions.list
        return VStack(spacing: 0) {
            SpecPlotToolbar(model: model, markBand: model.display.band == nil ? nil : { actions.markBand() },
                            export: model.plot == nil ? nil : { exporting = true })
            Divider()
            switch model.plotState {
            case .ready(let plot) where plot.sourceID == model.selected?.id:
                SpectrumPlotView(model: model, data: plot, marks: list.all, dimmed: list.dimmed, selectedMark: actions.selected,
                                 markLine: { actions.markLine(at: $0, text: $1) }, removeMark: { actions.remove($0) })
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

    @ViewBuilder
    private var detail: some View {
        if let source = model.selected {
            let actions = marks
            SpecSourceDetail(source: source, focus: actions.selected, choose: { model.choose($0, of: source.id) }) {
                SpecMarksSection(filter: Bindable(model).display.markFilter, list: actions.list,
                                 unit: model.shownSpectralUnit ?? source.spectrum?.spectralUnit ?? .angstroms,
                                 selected: actions.selected, elsewhere: actions.elsewhere(),
                                 select: { actions.select($0) }, selectElsewhere: { actions.select($0, in: $1) },
                                 step: { actions.step(forward: $0) }, rename: { actions.rename($0, $1) },
                                 remove: { actions.remove($0) })
            }
        }
    }

    /// The marks, as the person changes them: ⌘Z takes a change back (plan 55 tier 1.4).
    private var marks: SpecMarkActions { SpecMarkActions(marks: appState.marks, viewer: model, undo: undoManager) }

    private var emptyState: some View {
        ViewerEmptyState(icon: "chart.xyaxis.line", title: "Spec Viewer",
                         message: "Open or drop a spectrum: a FITS table such as an _x1d, a one-dimensional image, an ESPaDOnS product, or a CSV or ECSV table.",
                         recents: model.recentFiles, openRecent: { model.openRecent($0) }) {
            Button("Open Spectrum…") { Task { await model.openWithPicker() } }
                .buttonStyle(.borderedProminent)
                .pointable("spec.open", opens: "Open Spectrum")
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
                Text(problem.message).font(.callout).lineLimit(2)
                Spacer()
                Button("Dismiss") { model.document.send(.close) }
                    .buttonStyle(.borderless)
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .padding(12)
        }
    }
}

/// The files open, each with the spectrum it shows; the one selected is shown.
private struct SpecSourcesList: View {
    @Bindable var model: SpecViewerModel

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $model.selectedID) {
                Section("Sources") {
                    ForEach(model.sources) { source in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(source.title).lineLimit(1)
                            Text(source.choice?.name ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .tag(source.id)
                        .contextMenu {
                            Button("Close") { model.close(source.id) }
                        }
                        .pointableItem(source.title) { model.selectedID = source.id }
                    }
                }
            }
            .listStyle(.sidebar)
            Divider()
            HStack {
                Button { Task { await model.openWithPicker() } } label: {
                    Label("Open Spectrum…", systemImage: "plus")
                }
                .buttonStyle(.borderless)
                .pointable("spec.addSource", opens: "Open Spectrum")
                Spacer()
            }
            .padding(8)
        }
    }
}

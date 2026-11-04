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
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first else { return false }
            Task { await model.open(url) }
            return true
        }
    }

    /// The plot, its units over it and the whole spectrum under it.
    private var plotPane: some View {
        VStack(spacing: 0) {
            SpecPlotToolbar(model: model, markBand: model.display.band == nil ? nil : { markBand() })
            Divider()
            switch model.plotState {
            case .ready(let plot) where plot.sourceID == model.selected?.id:
                SpectrumPlotView(model: model, data: plot, marks: marks, selectedMark: selectedMark,
                                 markLine: { markLine(at: $0) }, removeMark: { removeMark($0) })
                    .padding(.trailing, 4)
                Divider()
                SpectrumOverview(model: model, data: plot)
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
            SpecSourceDetail(source: source, choose: { model.choose($0, of: source.id) }) {
                SpecMarksSection(marks: marks, selected: selectedMark, select: { selectMark($0) },
                                 rename: { renameMark($0, $1) }, remove: { removeMark($0) })
            }
        }
    }

    // MARK: - Marks (plan 55 tier 1.4)

    /// The selected source's marks on its spectral axis.
    private var marks: [Mark] {
        guard let target = model.markTarget else { return [] }
        return appState.marks.marks(on: target).filter { $0.anchor.space == .spectral }
    }

    private var selectedMark: String? {
        guard let picked = appState.marks.selected, picked.target == model.markTarget else { return nil }
        return picked.id
    }

    private func markLine(at value: Double) {
        guard let target = model.markTarget, let unit = model.plot?.spectrum.spectralUnit,
              let mark = SpectralMarks.line(at: value, unit: unit, text: "", author: .user, id: appState.marks.newID(on: target))
        else { return }
        try? appState.marks.add(mark, to: target)
        appState.marks.selected = (target, mark.id)
    }

    private func markBand() {
        guard let target = model.markTarget, let unit = model.plot?.spectrum.spectralUnit, let band = model.display.band,
              let mark = SpectralMarks.band(band, unit: unit, text: "", author: .user, id: appState.marks.newID(on: target))
        else { return }
        try? appState.marks.add(mark, to: target)
        appState.marks.selected = (target, mark.id)
        model.display.band = nil
    }

    private func selectMark(_ id: String) {
        guard let target = model.markTarget else { return }
        appState.marks.selected = (target, id)
        if let mark = appState.marks.marks(on: target).first(where: { $0.id == id }) { model.centre(onMetres: mark.anchor.x) }
    }

    private func renameMark(_ id: String, _ text: String) {
        guard let target = model.markTarget else { return }
        _ = try? appState.marks.update(id, on: target) { $0.text = text.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private func removeMark(_ id: String) {
        guard let target = model.markTarget else { return }
        try? appState.marks.remove(id, from: target)
        if selectedMark == id { appState.marks.selected = nil }
    }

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

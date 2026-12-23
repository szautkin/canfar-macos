// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// Spec Viewer's screen (plan 55 tier 1, plan 69): what is open, and the
/// selected spectrum — a viewer. With nothing open, how to open a spectrum,
/// and the ones opened lately. Opens from the file picker or a dropped file.
/// `sourceAction` is what another tile offers to do with a source's file
/// and what was said of it — Remote Analysis's Add to Project — given by the
/// app, named nowhere here; `inMenu` when it is a row menu's item.
struct SpecViewerRootView<SourceAction: View>: View {
    @Environment(AppState.self) private var appState
    @ViewBuilder var sourceAction: (_ file: SpecSourceFile, _ inMenu: Bool) -> SourceAction
    private var model: SpecViewerModel { appState.specViewer }

    /// Spec Viewer's controls' ids: `spec.fit`, `spec.plot` (plan 69 D4).
    static var idPrefix: String { "spec" }

    var body: some View {
        Group {
            if !model.isEmpty {
                HSplitView {
                    SpecSourcesList(model: model) {
                        EmptyView()
                    } more: {
                        EmptyView()
                    } rowMenu: { id, file in
                        Button("Close") { model.close(id) }
                        if let source = model.sourceFile(id) { sourceAction(source, true) }
                        Divider()
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                    } footer: {
                        Button { Task { await model.openWithPicker() } } label: {
                            Label("Open…", systemImage: "plus").hitArea()
                        }
                        .buttonStyle(.borderless)
                        .help("A spectrum, an image or photometry: a FITS file, or a CSV or ECSV table")
                        .pointable("spec.addSource", opens: "Open in Spec Viewer")
                    }
                    .frame(minWidth: SpecPanes.listMin, idealWidth: 210, maxWidth: 300)
                    SpecPlotPane(model: model) { EmptyView() }
                        .frame(minWidth: SpecPanes.plotMin, maxWidth: .infinity, maxHeight: .infinity)
                    SpecSourcePane(model: model) { source in
                        sourceAction(source, false)
                            .padding(.horizontal, 10)
                            .padding(.top, 8)
                    }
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
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty else { return false }
            Task { for url in urls { await model.open(url) } }
            return true
        }
        .environment(\.controlIDPrefix, Self.idPrefix)
    }

    /// Nothing open: how to open a spectrum, and the ones opened lately.
    private var emptyState: some View {
        ViewerEmptyState(icon: "chart.xyaxis.line", title: "Spec Viewer",
                         message: "Open or drop a spectrum — a FITS table such as an _x1d, a one-dimensional image, an ESPaDOnS product, or a CSV or ECSV table — an image, or photometry.",
                         recents: model.recentFiles, recentsTag: "spec.recentlyOpened", openRecent: { model.openRecent($0) }) {
            Button("Open…") { Task { await model.openWithPicker() } }
                .buttonStyle(.borderedProminent)
                .pointable("spec.open", opens: "Open in Spec Viewer")
        }
    }
}

extension SpecViewerRootView where SourceAction == EmptyView {
    /// Spec Viewer alone, offering nothing of another tile's.
    init() { self.init { _, _ in EmptyView() } }
}

/// The least widths of the three panes Spec Viewer and Remote Analysis share
/// — what is open, the plot, the inspector — with their two dividers, inside
/// the window's least width, half a laptop's screen (plan 85 D5): 712 of
/// 720. 170, 360 and 220 came to 752. The inspector's 250: Remote
/// Analysis's side pane, the first time it shows in a launch, keeps the
/// width it was first laid out at, 250, until the window is resized — in a
/// 220-point pane, centred and cut at both edges (`HalfScreenLayoutTests`).
enum SpecPanes {
    static let listMin: CGFloat = 150
    static let plotMin: CGFloat = 310
    static let inspectorMin: CGFloat = 250
}

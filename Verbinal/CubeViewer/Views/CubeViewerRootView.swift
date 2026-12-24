// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI

/// Root of the Cube Viewer feature — its own landing-tile destination, fully
/// separate from the FITS viewer. Renders the app-owned `CubeViewerModel`
/// and opens a cube from the file picker, a dropped file, or a URL handed
/// in via `AppState`.
struct CubeViewerRootView: View {
    @Environment(AppState.self) private var appState

    /// App-owned (see `AppState.cubeViewer`): the loaded cube survives
    /// navigating away and back, and the agent tools steer the same model.
    private var model: CubeViewerModel { appState.cubeViewer }
    private var tabHost: CubeTabHostModel { appState.cubeTabHost }

    var body: some View {
        VStack(spacing: 0) {
            if tabHost.showsTabs {
                ViewerTabBar(host: tabHost)
            }
            Group {
                switch model.document.state {
                case .opening(let stage, let progress): loadingView(stage: stage, progress: progress)
                // A view per tab: nothing of one cube's view is left to the next.
                case .open: CubeViewerView(model: model).id(model.id)
                case .empty, .failed: emptyState
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .top) { errorBanner }
        .overlay(alignment: .bottom) { toastView }
        .opensDroppedFiles { await tabHost.openFiles($0) }
        .uiPresented("Cube Viewer Guide", .sheet, isPresented: Bindable(model).showGuide)
        .sheet(isPresented: Binding(get: { model.showGuide }, set: { model.showGuide = $0 })) {
            CubeGuideView()
        }
        .task(id: model.toast) {
            guard model.toast != nil else { return }
            // Cancelled: a newer toast, or another tab's, is on screen now.
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            withAnimation { model.toast = nil }
        }
    }

    private var emptyState: some View {
        ViewerEmptyState(icon: "cube.transparent", title: "Cube Viewer",
                         message: "Open or drop a FITS spectral cube to explore it as native-resolution slices and a GPU-rendered 3D volume.",
                         recents: model.recentFiles, recentsTag: "cube.recentlyOpened", openRecent: openRecent) {
            #if os(macOS)
            Button("Open Cube…") { Task { await tabHost.openFiles(FileChoice.cube.ask()) } }
                .buttonStyle(.borderedProminent)
                .opens("Open Cube")
            #endif
        }
    }

    /// A recent cube, in a tab of its own, by its security-scoped bookmark.
    private func openRecent(_ recent: RecentFile) {
        guard let url = model.recentFiles.resolve(recent) else {
            model.toast = String(localized: "“\(recent.name)” is no longer available.")
            return
        }
        Task { await tabHost.openFile(url: url) }
    }

    private func loadingView(stage: String, progress: Double?) -> some View {
        VStack(spacing: 12) {
            ProgressView(value: progress ?? 0) {
                Text(stage).font(.caption.monospaced())
            }
            .frame(width: 260)
            Text(model.fileName).font(.caption2).foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var errorBanner: some View {
        if let problem = model.document.state.problem {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(problem.message).font(.callout).lineLimit(2)
                Spacer()
                Button("Dismiss") { model.close() }
                    .buttonStyle(.borderless)
            }
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .padding()
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast = model.toast {
            Text(toast)
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.quaternary))
                .padding(.bottom, 24)
                .shadow(radius: 6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// Operating guide sheet — workflow, the slice/volume contract, and key map.
private struct CubeGuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Cube Viewer Guide").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    section("The loop", [
                        "Open a cube — the tile, drag-and-drop, or the AI agent.",
                        "Scrub channels in Slice; tune Window + Stretch for contrast.",
                        "Switch to Volume for 3D structure; shape opacity with the transfer function.",
                        "Click a feature in Volume to jump to its brightest channel.",
                    ])
                    section("Slice vs Volume", [
                        "Slice = quantitative: true voxel values with WCS + spectral readouts.",
                        "Volume = qualitative: GPU ray-march, emission or max-intensity.",
                    ])
                    section("Keys", [
                        "← / →  channel (Shift = ±10)",
                        "Space  play / pause",
                        "V  toggle slice ⇆ volume",
                        "R  reset window",
                    ])
                }
            }
        }
        .padding(20)
        .frame(width: 460, height: 420)
    }

    private func section(_ title: LocalizedStringKey, _ items: [LocalizedStringKey]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                (Text(verbatim: "•  ") + Text(item))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

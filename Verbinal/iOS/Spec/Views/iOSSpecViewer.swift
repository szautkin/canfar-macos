// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CoreTransferable
import SwiftUI
import VerbinalKit

/// Spec on iPhone and iPad (plan 90): the spectra opened to review, one
/// shown — its plot by touch, its units, ±1σ, the line lists at a redshift,
/// what was read of it, and its figure to share. Spec Viewer's own model,
/// as the Mac's: what it reads, and how.
struct iOSSpecViewer: View {
    @Bindable var model: SpecViewerModel
    /// A file on its way down from storage, to open once it is here.
    var download: FileInspection?
    var onOpen: () -> Void
    var onCancelDownload: () -> Void
    @State private var showingAbout = false

    var body: some View {
        Group {
            if let source = model.selected {
                spectrum(source)
            } else if case .opening(let stage, _) = model.document.state {
                ProgressView { Text(stage).font(.caption.monospaced()) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                empty
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                if let download { downloading(download) }
                problem
            }
        }
        .navigationTitle(model.selected?.title ?? String(localized: "Spec"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarItems }
        .sheet(isPresented: $showingAbout) { about }
    }

    // MARK: - Nothing open

    private var empty: some View {
        ContentUnavailableView {
            Label("No Spectrum Open", systemImage: "chart.xyaxis.line")
        } description: {
            Text("The spectra you open to review appear here: a FITS spectrum such as an _x1d, a one-dimensional image, or a CSV or ECSV table.")
        } actions: {
            Button("Open…", action: onOpen)
                .buttonStyle(.borderedProminent)
        }
    }

    // MARK: - The spectrum

    private func spectrum(_ source: SpecSource) -> some View {
        VStack(spacing: 0) {
            iOSSpecControls(model: model)
            Divider()
            switch model.plotState {
            case .ready(let plot) where plot.sourceID == source.id:
                SpectrumPlotView(model: model, data: plot, title: source.title)
                    .padding(.trailing, 4)
                    .frame(maxHeight: .infinity)
                Divider()
                SpectrumOverview(model: model, data: plot)
                Text("Pinch to zoom, drag to move along it, double-tap to see it whole; touch and hold to read it.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            case .unavailable(let why):
                ContentUnavailableView {
                    Label(why, systemImage: "chart.xyaxis.line")
                } actions: {
                    Button("Show as the File") { model.setSpectralUnit(nil); model.setFluxUnit(nil) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            default:
                ProgressView { Text("Preparing the plot…").font(.caption) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Over the screen

    /// A file coming down from storage: how far, and Cancel.
    @ViewBuilder
    private func downloading(_ inspection: FileInspection) -> some View {
        switch inspection.local {
        case .working:
            VStack(alignment: .leading, spacing: 6) {
                Text("Downloading \(inspection.file.name)").font(.callout).lineLimit(1).truncationMode(.middle)
                HStack {
                    ProgressView(value: inspection.progress)
                    Button("Cancel", role: .cancel, action: onCancelDownload)
                }
            }
            .padding(12)
            .background(.regularMaterial)
        case .failed(let problem, _):
            HStack(spacing: 10) {
                Label(problem.message, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.red)
                Spacer()
                Button("Try Again") { inspection.download() }
                Button("Dismiss", action: onCancelDownload)
            }
            .padding(12)
            .background(.regularMaterial)
        default:
            EmptyView()
        }
    }

    /// Why the last file did not open; Dismiss puts it away.
    @ViewBuilder
    private var problem: some View {
        if let problem = model.document.state.problem {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                Text(problem.message).font(.callout).lineLimit(4)
                Spacer()
                Button("Dismiss") { model.openRemedy = nil; model.document.send(.close) }
            }
            .padding(12)
            .background(.regularMaterial)
        }
    }

    // MARK: - The toolbar

    @ToolbarContentBuilder
    private var toolbarItems: some SwiftUI.ToolbarContent {
        if let source = model.selected {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Section("Open") {
                        ForEach(model.sources) { open in
                            Button {
                                model.selectedID = open.id
                            } label: {
                                if open.id == source.id {
                                    Label(open.title, systemImage: "checkmark")
                                } else {
                                    Text(open.title)
                                }
                            }
                        }
                    }
                    Button("Close This Spectrum", systemImage: "xmark") { model.close(source.id) }
                    if model.sources.count > 1 {
                        Button("Close All", systemImage: "xmark.circle", role: .destructive) {
                            for open in model.sources { model.close(open.id) }
                        }
                    }
                } label: {
                    Label("Spectra", systemImage: "list.bullet")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingAbout = true } label: { Label("About This Spectrum", systemImage: "info.circle") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    ShareLink(item: iOSSpecPicture(model: model),
                              preview: SharePreview(source.title, image: Image(systemName: "chart.xyaxis.line"))) {
                        Label("Figure of the View", systemImage: "chart.xyaxis.line")
                    }
                    .disabled(model.plot == nil)
                    ShareLink(item: iOSFileShare(url: source.url), preview: iOSFileShare.preview(source.url)) {
                        Label("The File", systemImage: "doc")
                    }
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(action: onOpen) { Label("Open…", systemImage: "folder") }
        }
    }

    // MARK: - What was read

    @ViewBuilder
    private var about: some View {
        NavigationStack {
            Group {
                if let source = model.selected {
                    SpecSourceDetail(source: source, choose: { model.choose($0, of: source.id) },
                                     say: { model.setFacts($0, of: source.id) }) { EmptyView() }
                } else {
                    ContentUnavailableView("No Spectrum Open", systemImage: "chart.xyaxis.line")
                }
            }
            .navigationTitle("About This Spectrum")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showingAbout = false }
                }
            }
        }
        .iosSheetChrome()
    }
}

/// The figure of the view, made when it is shared (plan 90): the plot as
/// the screen shows it — its stretch, units and line lists — on the plate
/// every viewer's figure has, saying what it is of and where it came from.
struct iOSSpecPicture: Transferable {
    let model: SpecViewerModel

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { picture in try await picture.png() }
    }

    @MainActor func png() throws -> Data {
        let figure = try SpecFigure.make(model: model, region: .view, marks: [],
                                         style: FigureStyle.stored(keys: .spec))
        let renderer = ImageRenderer(content: figure)
        renderer.scale = 2
        guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

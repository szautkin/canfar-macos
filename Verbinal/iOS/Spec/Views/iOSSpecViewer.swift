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
/// as the Mac's: what it reads, and how. Laid out as FITS and Cube are: the
/// title is the menu of what is open; Share, Adjust and ✕; a tap hides the bars.
struct iOSSpecViewer: View {
    @Bindable var model: SpecViewerModel
    /// A file on its way down from storage, to open once it is here.
    var download: FileInspection?
    var onOpen: () -> Void
    var onCancelDownload: () -> Void
    @State private var showControls = false
    @State private var controlsSection: iOSSpecControls.Section = .display
    @State private var chromeHidden = false
    /// The viewer's width, for the title in the bar.
    @State private var barWidth: CGFloat = 390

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
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        .navigationTitle(model.selected?.title ?? String(localized: "Spec"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarItems }
        .toolbar(chromeHidden ? .hidden : .automatic, for: .navigationBar)
        .toolbar(chromeHidden ? .hidden : .automatic, for: .tabBar)
        .statusBarHidden(chromeHidden)
        .sheet(isPresented: $showControls) {
            iOSSpecControls(model: model, section: $controlsSection)
                .presentationDetents([.fraction(0.45), .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.45)))
                .presentationDragIndicator(.visible)
        }
        // Nothing open, nothing to hide the bars over.
        .onChange(of: model.selected == nil) { _, none in if none { chromeHidden = false } }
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
            switch model.plotState {
            case .ready(let plot) where plot.sourceID == source.id:
                SpectrumPlotView(model: model, data: plot, title: source.title,
                                 onTap: { withAnimation(.easeInOut(duration: 0.2)) { chromeHidden.toggle() } })
                    .padding(.trailing, 4)
                    .frame(maxHeight: .infinity)
                Divider()
                SpectrumOverview(model: model, data: plot)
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
        // The bars hidden, the spectrum takes the screen, as the FITS image does.
        .ignoresSafeArea(edges: chromeHidden ? .all : [])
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

    /// As FITS and Cube have it (the person, 2026-11-29: "be consistent and
    /// make as for cube and FITS viewers"): the title is the menu of what is
    /// open; Share, Adjust, and ✕, which closes the spectrum shown — the last
    /// brings back Open.
    @ToolbarContentBuilder
    private var toolbarItems: some SwiftUI.ToolbarContent {
        if let source = model.selected {
            ToolbarItem(placement: .principal) {
                iOSViewerTitle(name: source.title, barWidth: barWidth) { titleMenu(source) }
            }
            ToolbarItem(placement: .topBarTrailing) {
                // A figure of the view, or the file as it is.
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
            ToolbarItem(placement: .topBarTrailing) {
                Button { controlsSection = .display; showControls = true } label: {
                    Label("Adjust", systemImage: "slider.horizontal.3")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { model.close(source.id) } label: { Label("Close", systemImage: "xmark") }
            }
        }
    }

    /// The spectra open, the one shown ticked; Open…; and the file's page —
    /// for a spectrum, Verify: what was read of it.
    @ViewBuilder
    private func titleMenu(_ source: SpecSource) -> some View {
        ForEach(model.sources) { open in
            Button {
                model.selectedID = open.id
            } label: {
                if open.id == source.id { Label(open.title, systemImage: "checkmark") } else { Text(open.title) }
            }
        }
        Divider()
        Button(action: onOpen) { Label("Open…", systemImage: "folder") }
        Button { controlsSection = .verify; showControls = true } label: {
            Label("File Page", systemImage: "doc.text.magnifyingglass")
        }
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

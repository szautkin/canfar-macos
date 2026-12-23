// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import UniformTypeIdentifiers
import VerbinalKit

/// Cube on iPhone and iPad: review a data cube, and verify it (plan 47 phase
/// 5). A channel's slice, the channels under the thumb, a spaxel's spectrum,
/// moment 0 for "did the line show up", and — where the device has the
/// memory — the volume, ray-marched by the Mac's renderer.
struct iOSCubeViewer: View {
    var host: CubeTabHostModel
    var onOpen: () -> Void
    var onShowFile: () -> Void
    /// The last open cube was closed.
    var onClosedAll: () -> Void

    enum Mode: String, CaseIterable, Identifiable {
        case slice, moment, volume
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .slice: return "Slice"
            case .moment: return "Moment 0"
            case .volume: return "Volume"
            }
        }
    }

    @State private var mode: Mode = .slice
    @State private var chromeHidden = false
    @State private var showControls = false
    @State private var controlsSection: iOSCubeControls.Section = .display
    /// Moment 0 of one load of one cube: its summed map, the picture of that
    /// map in the slice's stretch and colours, or why there is none.
    @State private var momentMap: (cube: String, values: [Float])?
    @State private var momentImage: (cube: String, image: CGImage)?
    @State private var momentFailure: (cube: String, message: String)?
    @State private var momentProgress: Double?
    /// The viewer's width, for the title in the bar.
    @State private var barWidth: CGFloat = 390

    /// The volume needs memory: an iPad, or an iPhone with 6 GB or more (decision D5).
    static var volumeAllowed: Bool {
        UIDevice.current.userInterfaceIdiom == .pad || ProcessInfo.processInfo.physicalMemory >= 5_500_000_000
    }

    /// Volume only for a cube with one to draw: not a streamed one.
    private func modes(for model: CubeViewerModel) -> [Mode] {
        Self.volumeAllowed && model.volumeData != nil ? Mode.allCases : [.slice, .moment]
    }

    /// The mode on screen: a cube with no volume shows its slice.
    private func shownMode(_ model: CubeViewerModel) -> Mode {
        mode == .volume && model.volumeData == nil ? .slice : mode
    }

    private func cubeKey(_ model: CubeViewerModel) -> String { "\(model.id) \(model.loadID)" }

    private func moment(of model: CubeViewerModel) -> CGImage? {
        momentImage.flatMap { $0.cube == cubeKey(model) ? $0.image : nil }
    }

    var body: some View {
        let model = host.activeTab
        let shown = shownMode(model)
        VStack(spacing: 0) {
            if !chromeHidden && model.hasData {
                Picker("", selection: Binding(get: { shown }, set: { mode = $0 })) {
                    ForEach(modes(for: model)) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 6)
            }
            ZStack {
                switch shown {
                case .volume:
                    iOSCubeVolumeView(model: model)
                        // A view of each cube's own: its renderer and gestures.
                        .id(model.id)
                        .overlay(alignment: .top) {
                            if let error = model.volumeRenderError {
                                Text(verbatim: error).font(.caption).padding(8).background(.regularMaterial, in: Capsule()).padding()
                            }
                        }
                default:
                    iOSCubeSliceCanvas(model: model,
                                       moment: shown == .moment ? moment(of: model) : nil,
                                       chromeHidden: $chromeHidden) {
                        controlsSection = .spectrum
                        showControls = true
                    }
                    if shown == .moment, moment(of: model) == nil {
                        momentStatus(model)
                    }
                }
            }
            // The bars hidden, the cube takes the screen, as the FITS image does (2026-11-29).
            .ignoresSafeArea(edges: chromeHidden ? .all : [])
            .overlay(alignment: .topTrailing) {
                if model.hasData { barsButton }
            }
            .overlay(alignment: .bottom) {
                if !chromeHidden, shown == .slice, let readout = model.skyReadout {
                    Text(verbatim: "\(readout.lon) \(readout.lat)  \(model.cursorValue)")
                        .font(.footnote.monospacedDigit())
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, 8)
                }
            }
            if !chromeHidden && model.hasData && shown != .moment {
                iOSChannelScrubber(model: model)
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(.bar)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        .navigationTitle(model.fileName.isEmpty ? String(localized: "Cube") : model.fileName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                iOSViewerTitle(name: model.fileName.isEmpty ? String(localized: "Cube") : model.fileName,
                               barWidth: barWidth) { titleMenu }
            }
            ToolbarItem(placement: .topBarTrailing) {
                // A picture of the slice or the moment map, or the file as it is (plan 49).
                Menu {
                    ShareLink(item: iOSCubePicture(model: model, moment: shown == .moment ? moment(of: model) : nil),
                              preview: SharePreview(model.fileName, image: Image(systemName: "cube"))) {
                        Label("Picture of the View", systemImage: "photo")
                    }
                    .disabled(model.sliceImage == nil)
                    if let url = model.fileURL {
                        ShareLink(item: iOSFileShare(url: url), preview: iOSFileShare.preview(url)) {
                            Label("The File", systemImage: "doc")
                        }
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
                Button { close() } label: { Label("Close", systemImage: "xmark") }
            }
        }
        .toolbar(chromeHidden ? .hidden : .automatic, for: .navigationBar)
        .toolbar(chromeHidden ? .hidden : .automatic, for: .tabBar)
        .statusBarHidden(chromeHidden)
        .sheet(isPresented: $showControls) {
            iOSCubeControls(model: model, section: $controlsSection)
                .presentationDetents([.fraction(0.45), .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.45)))
                .presentationDragIndicator(.visible)
        }
        // The cube on screen is told the mode on screen, after a tab switch too.
        .onChange(of: "\(model.id)-\(shown)", initial: true) { _, _ in
            model.viewMode = shown == .volume ? .volume : .slice
            if shown == .slice { model.requestSliceRender() }
        }
        .task(id: "\(cubeKey(model))-\(shown)-\(model.hasData)") {
            guard shown == .moment, model.hasData, momentMap?.cube != cubeKey(model) else { return }
            await sumMoment(model)
        }
        .task(id: "\(momentMap?.cube ?? "")-\(model.stretch)-\(model.colormap)") {
            await drawMoment(model)
        }
    }

    /// Hides the bars, the mode picker and the channel strip, and shows them
    /// again — in every mode: in Volume a tap picks the channel, so it cannot
    /// (the person, 2026-11-29: "the cube viewer info and toolbars and
    /// timeline/spectra area do not hide"). In Slice and Moment 0 a tap does it too.
    private var barsButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { chromeHidden.toggle() }
        } label: {
            Label(chromeHidden ? "Show the Bars" : "Hide the Bars",
                  systemImage: chromeHidden ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .labelStyle(.iconOnly)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(.black.opacity(0.45), in: Circle())
        }
        .padding(10)
    }

    // MARK: - Moment 0

    @ViewBuilder
    private func momentStatus(_ model: CubeViewerModel) -> some View {
        if let failure = momentFailure, failure.cube == cubeKey(model) {
            Label(failure.message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.white)
                .padding()
        } else {
            VStack(spacing: 8) {
                ProgressView(value: momentProgress ?? 0).frame(width: 180).tint(.white)
                Text("Summing the channels…").font(.caption).foregroundStyle(.white.opacity(0.8))
            }
        }
    }

    /// Sums the channels a plane at a time.
    private func sumMoment(_ model: CubeViewerModel) async {
        guard let cube = model.cube else { return }
        let key = cubeKey(model)
        momentFailure = nil
        momentProgress = 0
        do {
            let values = try await CubeMoment0.map(
                channels: model.nz, spaxels: model.nx * model.ny, channelWidth: model.wcs?.spectral.cdelt ?? 1,
                plane: { try await cube.plane($0) }, progress: { momentProgress = $0 })
            momentMap = (key, values)
        } catch {
            guard !Task.isCancelled else { return }
            momentFailure = (key, error.localizedDescription)
        }
        momentProgress = nil
    }

    /// Draws the summed map with the slice's stretch and colormap and a first-look cut.
    private func drawMoment(_ model: CubeViewerModel) async {
        let key = cubeKey(model)
        guard let map = momentMap, map.cube == key else { return }
        let values = map.values, width = model.nx, height = model.ny
        let colormap = model.colormap, stretch = model.stretch
        let image = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            let look = LinearCut.firstLook(samples: values)
            let cut = LinearCut.opened(lo: look.lo, hi: look.hi)
            return FITSRenderEngine.render(pixels: values, width: width, height: height,
                                           params: FITSRenderParams(minCut: cut.lo, maxCut: cut.hi, stretch: stretch, colormap: colormap))
        }.value
        guard !Task.isCancelled else { return }
        if let image {
            momentImage = (key, image)
        } else {
            momentFailure = (key, String(localized: "The image could not be drawn"))
        }
    }

    // MARK: - Files

    /// The file name's menu (in the bar's title): the open cubes, Open…, the file's page.
    @ViewBuilder
    private var titleMenu: some View {
        ForEach(Array(host.tabs.enumerated()), id: \.element.id) { index, tab in
            if tab.hasData {
                Button {
                    host.activeTabIndex = index
                } label: {
                    if index == host.activeTabIndex { Label(tab.fileName, systemImage: "checkmark") } else { Text(tab.fileName) }
                }
            }
        }
        Divider()
        Button { onOpen() } label: { Label("Open…", systemImage: "folder") }
        Button { onShowFile() } label: { Label("File Page", systemImage: "doc.text.magnifyingglass") }
    }

    /// Closes the cube shown: its tab goes, or — the host always keeps one —
    /// the last one is emptied, and the place shows Open again.
    private func close() {
        let model = host.activeTab
        model.stopPlayback()
        momentMap = nil
        momentImage = nil
        momentFailure = nil
        mode = .slice
        host.closeTab(at: host.activeTabIndex)
        // A cube still opening keeps its tab.
        if let index = host.tabs.firstIndex(where: \.hasData)
            ?? host.tabs.firstIndex(where: { $0.document.state.isOpening }) {
            host.activeTabIndex = index
        } else {
            host.tabs = [CubeViewerModel()]
            host.activeTabIndex = 0
            onClosedAll()
        }
    }
}

/// A picture of the slice (or the moment map) with its channel, made when it
/// is shared.
struct iOSCubePicture: Transferable {
    let model: CubeViewerModel
    let moment: CGImage?

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { picture in try await picture.png() }
    }

    @MainActor func png() throws -> Data {
        guard let image = moment ?? model.sliceImage else { throw CocoaError(.fileWriteUnknown) }
        let caption = moment != nil
            ? String(localized: "Moment 0")
            : [model.spectralReadout?.primary, model.spectralReadout?.secondary, "ch \(model.channel)"].compactMap { $0 }.joined(separator: " · ")
        let view = VStack(spacing: 0) {
            Image(decorative: image, scale: 1).resizable().interpolation(.none)
                .aspectRatio(CGFloat(image.width) / CGFloat(max(image.height, 1)), contentMode: .fit)
                .frame(width: 900)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: model.fileName).font(.caption.weight(.semibold))
                Text(verbatim: "\(caption) · \(model.stretch.rawValue) · \(model.colormap.rawValue) · Verbinal").font(.caption2)
            }
            .foregroundStyle(.white)
            .frame(width: 900, alignment: .leading)
            .padding(8)
        }
        .background(Color.black)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

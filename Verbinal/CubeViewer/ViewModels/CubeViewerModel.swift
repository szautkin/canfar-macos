// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import CoreGraphics
import os
import VerbinalKit
#if os(macOS)
import AppKit
import UniformTypeIdentifiers
#endif

/// Per-cube view model: owns one `CubeModel` (the VerbinalKit actor), drives
/// ingest, and holds all UI state shared by slice and volume modes. Slice
/// rendering reuses `FITSRenderEngine` (the same CPU renderer as the 2D FITS
/// viewer); volume rendering hands `VolumeData` to the Metal renderer. The two
/// modes share one window/stretch/colormap so they always agree.
@Observable
@MainActor
final class CubeViewerModel: Identifiable, PhaseOwner {
    private static let logger = Logger(subsystem: "com.codebg.Verbinal", category: "CubeViewer")
    let id = UUID()

    // MARK: Loading
    /// Empty, opening (its stage and progress), failed (why), or open (plan 38).
    let document = Machine<DocumentMachine>(.empty)
    var fileName = ""
    /// The file this tab shows; set when an open starts.
    private(set) var fileURL: URL?
    /// Counts the opens (and closes) of this tab: only the newest open lands,
    /// and the volume view uploads each load's texture once.
    private(set) var loadID = 0
    /// Another tab is on screen: playback and orbit wait for this one's turn.
    @ObservationIgnored var isHidden = false
    var toast: String?
    var showGuide = false

    // MARK: Data (valid after a successful open)
    private(set) var cube: CubeModel?
    private(set) var stats: CubeStats?
    private(set) var wcs: CubeWCS?
    private(set) var volumeData: VolumeData?
    private(set) var nx = 0
    private(set) var ny = 0
    private(set) var nz = 0
    private(set) var isStreamed = false
    /// Metal volume path failure (pipeline / texture). Nil when healthy.
    /// Wireframe may still draw; slice mode remains available.
    var volumeRenderError: String?
    var object = ""
    var telescope = ""
    var instrument = ""
    var bunit = ""
    var hasData: Bool { cube != nil }

    /// Set by the volume view so figure export can capture the GPU render.
    /// Not observed — it's a transport closure, not UI state.
    @ObservationIgnored var volumeSnapshot: ((Int, Int, SIMD4<Float>?) -> CGImage?)?

    /// Recently opened cubes, kept across launches.
    @ObservationIgnored var recentFiles = RecentFiles.cubes
    var recents: [RecentFile] { recentFiles.items }

    // MARK: View state (shared by both modes)
    var viewMode: CubeViewMode = .slice {
        // The slice only renders while it's visible; switching back to it brings
        // it current. Avoids wasted CPU slice renders during volume-mode scrubbing.
        didSet {
            guard viewMode != oldValue else { return }
            if viewMode == .slice { requestSliceRender() }
            updateAutoOrbitLoop()
        }
    }
    private(set) var channel = 0
    /// The slice's zoom (1 = fitted to the canvas) and pan in screen points.
    /// Kept here, not in the view, so a mark can be centred and the view
    /// survives a trip to volume mode.
    var sliceZoom: CGFloat = 1
    var slicePan: CGSize = .zero
    /// The slice canvas as last laid out.
    var sliceCanvasSize: CGSize = .zero
    static let sliceZoomRange: ClosedRange<CGFloat> = 1...20
    /// Window over the normalized [0,1] value, shared by slice cuts and the
    /// volume shader so the two modes display the same dynamic range.
    var windowLo: Float = 0
    var windowHi: Float = 1
    var stretch: FITSRenderParams.StretchMode = .linear
    var colormap: FITSRenderParams.ColormapType = .inferno
    var background: CubeBackground = .dark

    // MARK: Volume-only controls
    var density: Float = 1.0
    var spectralScale: Float = 1.5
    var mip = false
    var showSlicePlane = true
    var autoOrbit = false {
        didSet { updateAutoOrbitLoop() }
    }

    // Orbit camera — owned here so the axis-caption overlay can track the orbit.
    var cameraAzimuth: Float = 0.7
    var cameraElevation: Float = 0.5
    var cameraDistance: Float = 2.6
    private var lastCameraInteraction = Date()
    private var autoOrbitTask: Task<Void, Never>?
    /// Opacity transfer function: control points (value ∈ [0,1], alpha ∈ [0,1]).
    var transferFunction = CubeViewerModel.defaultTransferFunction
    static let defaultTransferFunction: [SIMD2<Float>] = [
        SIMD2(0.0, 0.0), SIMD2(0.45, 0.05), SIMD2(0.75, 0.45), SIMD2(1.0, 1.0),
    ]
    /// Ray-march step count (volume quality). Higher = sharper but slower.
    var volumeSteps: Float = 384

    // MARK: Playback
    private(set) var isPlaying = false
    var playbackFPS: Double = 12
    private var playbackTask: Task<Void, Never>?

    // MARK: Scrubber waveform (cube-mean per channel; RAM cubes only)
    private(set) var channelProfile: [Float]?

    // MARK: Slice render output
    /// The channel's picture, and whether it is being drawn again (plan 38):
    /// it stays on screen through a redraw, and only the newest lands.
    private(set) var slice: Phase<CGImage> = .idle
    var sliceImage: CGImage? { slice.value }
    var isRendering: Bool { slice.isWorking }

    // MARK: Readouts
    var spectralReadout: SpectralWCS.Readout?
    var skyReadout: CelestialWCS.SkyReadout?
    var cursorValue = ""

    // MARK: Spectrum probe
    private(set) var probeSpectrum: [Float]?
    private(set) var probePoint: (x: Int, y: Int)?
    var probeUnavailableReason: String?
    /// Controls the spectrum inspector requested by the toolbar or MCP.
    var showSpectrumPanel = false

    /// The newest cursor read and probe: an older one's answer is dropped.
    @ObservationIgnored private var cursorAsk = 0
    @ObservationIgnored private var probeAsk = 0
    private var renderRunning = false
    private var renderPending = false

    /// GPU 3D-texture edge cap. Metal's max `type3D` dimension is 2048; 512
    /// balances spectral/spatial detail against the volume's memory budget.
    private let max3D = CubeViewerModel.volumeEdge

    // MARK: - Opening

    func open(url: URL) async {
        stopPlayback()
        forgetCube()
        let load = loadID
        document.send(.begin)
        document.send(.stage("OPENING", progress: 0))
        fileName = url.lastPathComponent
        fileURL = url
        resetSliceView()
        Self.logger.info("Opening cube: \(url.lastPathComponent, privacy: .public)")

        let didScope = url.startAccessingSecurityScopedResource()
        defer { if didScope { url.stopAccessingSecurityScopedResource() } }

        do {
            // In a task of its own: reading stops when its task is cancelled, and
            // an open goes on whatever becomes of its caller (plan 38).
            let cube = try await Task { [max3D, weak self] in
                // Off the main actor: a gzip is uncompressed first (QA 76 V2).
                let source = try await Task.detached(priority: .userInitiated) { try LocalFileCubeSource(url: url) }.value
                let cube = try await CubeModel.open(source: source)
                try await cube.ingest(max3D: max3D) { [weak self] progress in
                    Task { @MainActor in
                        // A late one, after the cube opened, is refused and logged.
                        guard self?.loadID == load, self?.document.state.isOpening == true else { return }
                        self?.document.send(.stage(progress.stage, progress: progress.fraction))
                    }
                }
                return cube
            }.value

            let stats = await cube.stats
            let wcs = await cube.wcs
            let volume = await cube.volume
            let profile = await cube.channelMeans()
            let streamed = await cube.isStreamed
            // A newer open, or a close, has taken this one's place.
            guard load == loadID else { return }

            // `let` members of the actor are nonisolated; vars/computed need await.
            self.nx = cube.nx
            self.ny = cube.ny
            self.nz = cube.nz
            self.object = cube.object
            self.telescope = cube.telescope
            self.instrument = cube.instrument
            self.bunit = cube.bunit
            self.stats = stats
            (self.windowLo, self.windowHi) = firstLookWindow
            self.wcs = wcs
            self.volumeData = volume
            self.channelProfile = profile
            self.isStreamed = streamed
            self.cube = cube
            self.channel = nz / 2
            updateSpectralReadout()
            await renderSliceAsync()
            guard load == loadID else { return }
            addRecent(url)
            if isStreamed {
                toast = "Large cube — slices stream from disk; the spectrum probe needs a memory-resident cube."
            }
            document.send(.opened)
        } catch {
            guard load == loadID else { return }
            Self.logger.error("Cube open failed: \(error.localizedDescription, privacy: .public)")
            document.send(.failed(Problem(error)))
        }
    }

    /// Empties the tab: no file, no cube.
    func close() {
        stopPlayback()
        forgetCube()
        fileName = ""
        fileURL = nil
        document.send(.close)
    }

    /// Drops everything read from the last file, so nothing of it shows as the next one's.
    private func forgetCube() {
        loadID += 1
        cameraAnimationTask?.cancel()
        cube = nil
        stats = nil
        wcs = nil
        volumeData = nil
        volumeRenderError = nil
        channelProfile = nil
        (nx, ny, nz, channel) = (0, 0, 0, 0)
        (object, telescope, instrument, bunit) = ("", "", "", "")
        isStreamed = false
        slice = .idle
        spectralReadout = nil
        clearCursor()
        clearProbe()
    }

    /// Re-open a recent cube by resolving its security-scoped bookmark.
    func openRecent(_ recent: RecentFile) {
        guard let url = recentFiles.resolve(recent) else {
            toast = "“\(recent.name)” is no longer available."
            return
        }
        Task { await open(url: url) }
    }

    private func addRecent(_ url: URL) {
        recentFiles.add(url)
    }

    #if os(macOS)
    func openWithPicker() async {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = ["fits", "fit", "fts", "gz"].compactMap { UTType(filenameExtension: $0) }  // gz: a .fits.gz (QA 76 V2)
        panel.message = "Choose a FITS spectral cube"
        guard await UIPresentations.shared.runModal(panel, "Open Cube") == .OK, let url = panel.url else { return }
        await open(url: url)
    }
    #endif

    // MARK: - Channel scrubbing

    /// Set the active channel and re-render the slice (coalesced — slider-safe).
    func setChannel(_ value: Int) {
        let clamped = max(0, min(max(nz - 1, 0), value))
        guard clamped != channel else { return }
        channel = clamped
        updateSpectralReadout()
        requestSliceRender()
    }

    func stepChannel(_ delta: Int) { setChannel(channel + delta) }

    // MARK: - Slice view

    /// The slice on `canvasSize` (default: as last laid out); nil before a cube.
    func sliceFrame(canvasSize: CGSize? = nil) -> CubeSliceFrame? {
        CubeSliceFrame(nx: nx, ny: ny, canvas: canvasSize ?? sliceCanvasSize, zoom: sliceZoom, pan: slicePan)
    }

    func resetSliceView() {
        sliceZoom = 1
        slicePan = .zero
    }

    /// Zoom the slice, keeping the point under `anchor` (default: the
    /// canvas centre) still.
    func zoomSlice(to zoom: CGFloat, keeping anchor: CGPoint? = nil) {
        let zoom = min(max(zoom, Self.sliceZoomRange.lowerBound), Self.sliceZoomRange.upperBound)
        if let frame = sliceFrame() {
            let at = anchor ?? CGPoint(x: frame.canvas.width / 2, y: frame.canvas.height / 2)
            slicePan = zoom == 1 ? .zero : frame.panKeeping(at, atZoom: zoom)
        }
        sliceZoom = zoom
    }

    /// Show voxel (x, y) of `channel` in the middle of the slice.
    func centreSlice(onVoxel x: Double, _ y: Double, channel: Int) {
        viewMode = .slice
        setChannel(channel)
        if let frame = sliceFrame() { slicePan = frame.panCentring(voxel: x, y) }
    }

    // MARK: - Slice rendering (reuses FITSRenderEngine)

    /// Map the shared normalized window onto raw cut levels for the CPU renderer,
    /// so the slice honors the exact same [lo,hi]·stretch·colormap as the volume.
    var sliceRenderParams: FITSRenderParams {
        guard let stats else { return FITSRenderParams(stretch: stretch, colormap: colormap) }
        let r = statsRange
        return FITSRenderParams(
            minCut: stats.lo + windowLo * r,
            maxCut: stats.lo + windowHi * r,
            stretch: stretch,
            colormap: colormap
        )
    }

    /// Request a slice re-render. Single-flight + coalescing: rapid channel or
    /// window changes (scrubbing, playback) always converge to the *latest*
    /// frame instead of being dropped, so the slice never freezes during play.
    func requestSliceRender() {
        guard viewMode == .slice else { return }   // slice isn't visible in volume mode
        renderPending = true
        guard !renderRunning else { return }
        renderRunning = true
        Task { [weak self] in
            guard let self else { return }
            while self.renderPending {
                self.renderPending = false
                await self.renderSliceAsync()
            }
            self.renderRunning = false
        }
    }

    private func renderSliceAsync() async {
        guard let cube, nx > 0, ny > 0 else { return }
        let width = nx, height = ny, channel = channel
        let params = sliceRenderParams
        await run(\.slice) {
            let plane = try await cube.plane(channel)
            let image = await Task.detached(priority: .userInitiated) {
                FITSRenderEngine.render(pixels: plane, width: width, height: height, params: params)
            }.value
            // Nothing drawn: what was there stays.
            guard let image else { throw CancellationError() }
            return image
        }
    }

    // MARK: - Readouts & probe

    private func updateSpectralReadout() {
        spectralReadout = wcs?.spectral.format(channel: channel)
    }

    /// Update the cursor coordinate/value readout for image pixel (x, y):
    /// 0-based, continuous — a pixel's centre is a whole number.
    func updateCursor(x: Double, y: Double) async {
        cursorAsk += 1
        let ask = cursorAsk
        if let celestial = wcs?.celestial, let sky = celestial.pixelToSky(x: x, y: y) {
            skyReadout = celestial.formatSky(lon: sky.lon, lat: sky.lat)
        } else {
            skyReadout = nil
        }
        if let cube {
            // The voxel whose square the point is in (x - 0.5 ..< x + 0.5).
            let value = await cube.valueAt(x: Int((x + 0.5).rounded(.down)), y: Int((y + 0.5).rounded(.down)), z: channel)
            guard ask == cursorAsk else { return }
            cursorValue = value.isNaN ? "—" : String(format: "%.4g %@", value, bunit)
        }
    }

    func clearCursor() {
        cursorAsk += 1
        skyReadout = nil
        cursorValue = ""
    }

    /// Probe the spectrum through image pixel (x, y) — RAM cubes only. The
    /// spectrum probed, for a caller that must not read a later probe's.
    @discardableResult
    func probe(x: Int, y: Int) async -> [Float]? {
        guard let cube else { return nil }
        probeAsk += 1
        let ask = probeAsk
        if isStreamed {
            probeUnavailableReason = "Spectrum probe needs the whole cube in memory (this one is streamed)."
            probeSpectrum = nil
            probePoint = nil
            return nil
        }
        probeUnavailableReason = nil
        let spectrum = await cube.spectrum(x: x, y: y)
        guard ask == probeAsk else { return spectrum }
        probeSpectrum = spectrum
        probePoint = spectrum == nil ? nil : (x, y)
        return spectrum
    }

    func clearProbe() {
        probeAsk += 1
        probeSpectrum = nil
        probePoint = nil
        probeUnavailableReason = nil
    }

    // MARK: - Playback (animate through channels)

    func togglePlayback() {
        if isPlaying { stopPlayback() } else { startPlayback() }
    }

    func startPlayback() {
        guard nz > 1, !isPlaying else { return }
        isPlaying = true
        // Task created in a @MainActor method is main-actor-isolated, so the
        // property reads below are synchronous (no data race).
        playbackTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.isPlaying else { break }
                let interval = 1.0 / max(self.playbackFPS, 0.5)
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, self.isPlaying else { break }
                if self.isHidden { continue }
                self.setChannel(self.channel + 1 >= self.nz ? 0 : self.channel + 1)
            }
        }
    }

    func stopPlayback() {
        isPlaying = false
        playbackTask?.cancel()
        playbackTask = nil
    }

    // MARK: - Camera

    /// How far the camera tilts up or down: 80°, short of the pole (plan 30 N7).
    static let maxElevation: Float = 80 * .pi / 180
    static let distances: ClosedRange<Float> = 0.5...8

    /// The bounds every camera move keeps to — a drag, a zoom, an agent's move.
    static func clamped(elevation: Float) -> Float { min(max(elevation, -maxElevation), maxElevation) }
    static func clamped(distance: Float) -> Float { min(max(distance, distances.lowerBound), distances.upperBound) }

    func orbitCamera(dx: Float, dy: Float) {
        cameraAnimationTask?.cancel()   // the human's drag wins over an agent move
        cameraAzimuth -= dx * 0.01
        cameraElevation = Self.clamped(elevation: cameraElevation + dy * 0.01)
        lastCameraInteraction = Date()
    }

    func zoomCamera(_ delta: Float) {
        cameraAnimationTask?.cancel()
        cameraDistance = Self.clamped(distance: cameraDistance * exp(delta))
        lastCameraInteraction = Date()
    }

    private var cameraAnimationTask: Task<Void, Never>?

    /// Ease the camera to a target pose. Agent-driven moves ride this so
    /// the user sees motion they can follow instead of a hard cut; a
    /// user drag or zoom cancels it mid-flight (the human wins). Duration
    /// ≤ 0.05 s applies instantly (the Reduce-Motion path). Targets are
    /// clamped to the same bounds as the gesture handlers.
    func animateCamera(
        azimuth: Float? = nil,
        elevation: Float? = nil,
        distance: Float? = nil,
        duration: TimeInterval = 0.6
    ) {
        cameraAnimationTask?.cancel()
        lastCameraInteraction = Date()   // hold the idle auto-orbit off the move
        let start = SIMD3<Float>(cameraAzimuth, cameraElevation, cameraDistance)
        let target = SIMD3<Float>(
            azimuth ?? cameraAzimuth,
            Self.clamped(elevation: elevation ?? cameraElevation),
            Self.clamped(distance: distance ?? cameraDistance)
        )
        guard duration > 0.05 else {
            cameraAzimuth = target.x
            cameraElevation = target.y
            cameraDistance = target.z
            return
        }
        cameraAnimationTask = Task { [weak self] in
            let steps = max(2, Int(duration * 60))
            let stepMs = max(1, Int(duration * 1000) / steps)
            for i in 1...steps {
                guard let self, !Task.isCancelled else { return }
                let t = Float(i) / Float(steps)
                let eased = t * t * (3 - 2 * t)   // smoothstep ease-in-out
                let pose = start + (target - start) * eased
                self.cameraAzimuth = pose.x
                self.cameraElevation = pose.y
                self.cameraDistance = pose.z
                self.lastCameraInteraction = Date()
                try? await Task.sleep(for: .milliseconds(stepMs))
            }
        }
    }

    /// How long after a drag or a move the idle orbit starts again.
    private static let orbitIdleWait: TimeInterval = 6

    /// The loop runs only while there is a volume to orbit on screen.
    private func updateAutoOrbitLoop() {
        autoOrbitTask?.cancel()
        autoOrbitTask = nil
        guard autoOrbit, viewMode == .volume else { return }
        autoOrbitTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                let idle = Date().timeIntervalSince(self.lastCameraInteraction)
                var wait = max(Self.orbitIdleWait - idle, 0.033)
                if idle > Self.orbitIdleWait {
                    if self.hasData, !self.isHidden { self.cameraAzimuth += 0.0016 } else { wait = 0.5 }
                }
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }

    // MARK: - Volume shader inputs

    /// Stretch index matching `FITSRenderParams.StretchMode.allCases` order, fed
    /// to the Metal shader so volume and slice apply the identical stretch.
    var stretchIndex: Int32 {
        Int32(FITSRenderParams.StretchMode.allCases.firstIndex(of: stretch) ?? 0)
    }
}

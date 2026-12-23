// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

#if os(macOS)
import SwiftUI
import MetalKit
import simd
import VerbinalKit

/// SwiftUI host for the Metal volume renderer. Pushes live parameters from the
/// model into the renderer on every observed change, uploads the volume +
/// colormap + transfer-function textures once per cube, and routes orbit/zoom +
/// click-to-pick interaction.
struct CubeVolumeView: NSViewRepresentable {
    let model: CubeViewerModel

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> CubeMTKView {
        let view = CubeMTKView()
        let device = MTLCreateSystemDefaultDevice()
        view.device = device
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0.02, green: 0.03, blue: 0.06, alpha: 1)
        view.framebufferOnly = false
        // Drawn when something changed: a ray-march is too dear to repeat for
        // a picture that stands still.
        view.isPaused = true
        view.enableSetNeedsDisplay = true

        if let device, let renderer = CubeVolumeRenderer(device: device) {
            renderer.makePipeline(colorFormat: view.colorPixelFormat)
            view.delegate = renderer
            context.coordinator.renderer = renderer
            let model = self.model
            report(renderer.lastError)
            view.onOrbit = { dx, dy in MainActor.assumeIsolated { model.orbitCamera(dx: Float(dx), dy: Float(dy)) } }
            view.onZoom = { delta in MainActor.assumeIsolated { model.zoomCamera(Float(delta)) } }
            view.onInteractStart = { [weak view] in renderer.interacting = true; view?.needsDisplay = true }
            view.onInteractEnd = { [weak view] in renderer.interacting = false; view?.needsDisplay = true }
            view.onClickNDC = { [weak renderer] x, y in renderer?.pick(ndcX: Float(x), ndcY: Float(y)) }
            renderer.onPickChannel = { [weak model] channel in
                MainActor.assumeIsolated { model?.setChannel(channel) }
            }
            // Capture the renderer weakly: this transport closure is stored on the
            // model, so a strong capture would form a model↔renderer retain cycle
            // that keeps the 3D volume texture alive after leaving volume mode.
            model.volumeSnapshot = { [weak renderer] width, height, background in
                renderer?.snapshot(width: width, height: height, distanceScale: CubeViewerConstants.exportDistanceScale, background: background)
            }
        } else {
            report(String(localized: "No Metal GPU available for volume rendering. Use slice mode instead."))
        }
        return view
    }

    /// Told after the view update: observed state does not change during one.
    private func report(_ error: String?) {
        guard model.volumeRenderError != error else { return }
        let model = self.model
        Task { @MainActor in model.volumeRenderError = error }
    }

    func updateNSView(_ view: CubeMTKView, context: Context) {
        guard let renderer = context.coordinator.renderer else { return }
        let coordinator = context.coordinator

        // Upload the volume + textures once per load: two files can share a shape.
        let signature = "\(model.id) \(model.loadID)"
        if let volume = model.volumeData, coordinator.volumeSignature != signature {
            renderer.setVolume(volume)
            renderer.setColormap(FITSRenderEngine.colormapRGBA(model.colormap))
            renderer.setTransferFunction(model.transferFunction)
            coordinator.volumeSignature = signature
            coordinator.appliedColormap = model.colormap
            coordinator.appliedTransfer = model.transferFunction
            report(renderer.lastError)
        }

        // Push live render parameters.
        renderer.windowLo = model.windowLo
        renderer.windowHi = model.windowHi
        renderer.density = model.density
        renderer.stretch = model.stretchIndex
        renderer.mip = model.mip
        renderer.spectralScale = model.spectralScale
        renderer.baseSteps = model.volumeSteps
        renderer.showSlicePlane = model.showSlicePlane
        renderer.sliceFraction = model.nz > 1 ? Float(model.channel) / Float(model.nz - 1) : 0
        renderer.cameraAzimuth = model.cameraAzimuth
        renderer.cameraElevation = model.cameraElevation
        renderer.cameraDistance = model.cameraDistance

        let bg = model.background.rgba
        view.clearColor = MTLClearColor(red: Double(bg.x), green: Double(bg.y), blue: Double(bg.z), alpha: Double(bg.w))

        if coordinator.appliedColormap != model.colormap {
            renderer.setColormap(FITSRenderEngine.colormapRGBA(model.colormap))
            coordinator.appliedColormap = model.colormap
        }
        if coordinator.appliedTransfer != model.transferFunction {
            renderer.setTransferFunction(model.transferFunction)
            coordinator.appliedTransfer = model.transferFunction
        }
        view.needsDisplay = true
    }

    final class Coordinator {
        var renderer: CubeVolumeRenderer?
        var volumeSignature = ""
        var appliedColormap: FITSRenderParams.ColormapType?
        var appliedTransfer: [SIMD2<Float>] = []
    }
}

/// MTKView subclass that turns mouse/scroll/pinch into orbit + zoom + click-pick
/// callbacks — self-contained input capture for the volume view.
final class CubeMTKView: MTKView {
    var onOrbit: ((CGFloat, CGFloat) -> Void)?
    var onZoom: ((CGFloat) -> Void)?
    var onInteractStart: (() -> Void)?
    var onInteractEnd: (() -> Void)?
    var onClickNDC: ((CGFloat, CGFloat) -> Void)?

    private var lastDrag: NSPoint?
    private var dragDistance: CGFloat = 0

    override func mouseDown(with event: NSEvent) {
        lastDrag = event.locationInWindow
        dragDistance = 0
        onInteractStart?()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let last = lastDrag else { return }
        let point = event.locationInWindow
        dragDistance += abs(point.x - last.x) + abs(point.y - last.y)
        onOrbit?(point.x - last.x, point.y - last.y)
        lastDrag = point
    }

    override func mouseUp(with event: NSEvent) {
        if dragDistance < 4, bounds.width > 0, bounds.height > 0 {
            // NSView coords are y-up (origin bottom-left) → matches Metal NDC.
            let p = convert(event.locationInWindow, from: nil)
            onClickNDC?(2 * p.x / bounds.width - 1, 2 * p.y / bounds.height - 1)
        }
        lastDrag = nil
        onInteractEnd?()
    }

    override func scrollWheel(with event: NSEvent) {
        onZoom?(-event.scrollingDeltaY * 0.01)
    }

    override func magnify(with event: NSEvent) {
        onZoom?(-event.magnification)
    }
}

/// Axis captions for the volume box — projects RA/DEC/spectral axis names and
/// their endpoint values from the model's orbit camera (no Metal text needed).
/// The words are worked out here and placed by the layer, so an orbit, which
/// only moves the camera, does not word them again.
struct CubeAxisCaptions: View {
    let model: CubeViewerModel

    var body: some View {
        CubeAxisCaptionLayer(labels: CubeAxisLabels(model)) { model.camera(for: $0) }
    }
}

/// The captions' words and their places in the unit box.
struct CubeAxisLabels {
    struct Label { let text: String; let position: SIMD3<Float>; let accent: Bool }
    let labels: [Label]

    @MainActor
    init(_ model: CubeViewerModel) {
        guard model.nz > 0, max(model.nx, model.ny) > 0 else {
            labels = []
            return
        }
        let celestial = model.wcs?.celestial
        func sky(_ px: Int, _ py: Int) -> CelestialWCS.SkyReadout? {
            guard let celestial, let sky = celestial.pixelToSky(x: Double(px), y: Double(py)) else { return nil }
            return celestial.formatSky(lon: sky.lon, lat: sky.lat)
        }
        let spectral = model.wcs?.spectral
        func channel(_ ch: Int) -> String { spectral?.format(channel: ch).primary ?? "" }
        let frame = celestial?.frame
        labels = [
            Label(text: frame == .galactic ? "GLON" : "RA", position: SIMD3(0, -0.62, -0.62), accent: true),
            Label(text: sky(0, 0)?.lon ?? "", position: SIMD3(-0.5, -0.62, -0.62), accent: false),
            Label(text: sky(model.nx - 1, 0)?.lon ?? "", position: SIMD3(0.5, -0.62, -0.62), accent: false),
            Label(text: frame == .galactic ? "GLAT" : "DEC", position: SIMD3(-0.62, 0, -0.62), accent: true),
            Label(text: sky(0, 0)?.lat ?? "", position: SIMD3(-0.62, -0.5, -0.62), accent: false),
            Label(text: sky(0, model.ny - 1)?.lat ?? "", position: SIMD3(-0.62, 0.5, -0.62), accent: false),
            Label(text: spectral?.format(channel: model.channel).axisLabel ?? "CHANNEL", position: SIMD3(-0.62, -0.62, 0), accent: true),
            Label(text: channel(0), position: SIMD3(-0.62, -0.62, -0.5), accent: false),
            Label(text: channel(model.nz - 1), position: SIMD3(-0.62, -0.62, 0.5), accent: false),
        ]
    }
}

struct CubeAxisCaptionLayer: View {
    let labels: CubeAxisLabels
    let camera: (CGSize) -> CubeCamera?

    var body: some View {
        GeometryReader { geo in
            if let project = camera(geo.size)?.projection(in: geo.size) {
                // By place in the list, which is the same every frame.
                ForEach(Array(labels.labels.enumerated()), id: \.offset) { _, label in
                    if !label.text.isEmpty, let point = project(label.position) {
                        Text(label.text)
                            .font(.system(size: 11, weight: label.accent ? .semibold : .regular, design: .monospaced))
                            // Explicit colors (not .secondary) so they stay legible when
                            // ImageRenderer rasterizes in light mode for export.
                            .foregroundStyle(label.accent ? Color(red: 0.45, green: 0.85, blue: 1.0) : Color(white: 0.96))
                            .shadow(color: .black, radius: 3)
                            .shadow(color: .black, radius: 1)
                            .position(x: min(max(point.x, 8), geo.size.width - 8),
                                      y: min(max(point.y, 8), geo.size.height - 8))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

#endif

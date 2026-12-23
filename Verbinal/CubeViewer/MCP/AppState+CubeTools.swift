// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import Foundation
import VerbinalKit
import MCPCore

/// Cube viewer control.
extension AppState {
    private nonisolated static func closedCubeView() -> GetCubeViewTool.Output {
        GetCubeViewTool.Output(
            isOpen: false, fileName: nil, nx: nil, ny: nil, nz: nil, channel: nil,
            viewMode: nil, colormap: nil, stretch: nil, windowLo: nil, windowHi: nil,
            density: nil, maxIntensityProjection: nil, autoOrbit: nil, isPlaying: nil,
            background: nil, spectralScale: nil, quality: nil, showSlicePlane: nil,
            playbackFPS: nil, opacityCurve: nil, camera: nil)
    }

    func makeGetCubeImageTool() -> ViewerImageTool {
        ViewerImageTool.cube { [weak self] maxSide in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            return try await MainActor.run {
                let model = self.cubeViewer
                guard model.isLoaded else {
                    throw ToolFailureReason.notOpen("No cube is open in the Cube Viewer — open one first")
                }
                let marks = model.markTarget.map { self.marks.marks(on: $0) } ?? []
                guard let drawn = CubeViewPicture.render(model: model, marks: marks, maxSide: maxSide) else {
                    throw ToolFailureReason.backendError("the Cube Viewer has not drawn its \(model.viewMode.rawValue) yet")
                }
                return ViewerPicture(
                    image: AgentImageEncoding.fitting(drawn, maxSide: maxSide),
                    caption: [
                        "file": .string(model.fileURL?.path ?? model.fileName),
                        "viewMode": .string(model.viewMode.rawValue),
                        "channel": .int(model.channel),
                        "channels": .int(model.nz),
                        "colormap": .string(model.colormap.rawValue),
                        "background": .string(model.background.rawValue),
                        "marks": .int(marks.count),
                        "spectrumShown": .bool(CubeViewPicture.showsSpectrum(model)),
                    ])
            }
        }
    }

    func makeGetCubeViewTool() -> GetCubeViewTool {
        GetCubeViewTool(snapshot: { [weak self] in
            guard let self else { return Self.closedCubeView() }
            return await MainActor.run {
                let model = self.cubeViewer
                guard model.isLoaded else { return Self.closedCubeView().with(model.document.state, nothingOpen: GetCubeViewTool.Output.nothingOpen) }
                var answer = GetCubeViewTool.Output(
                    isOpen: true, state: "open",
                    fileName: model.fileName,
                    identity: model.fileURL.flatMap { FileOrigins.shared.sharedIdentity(of: $0) },
                    nx: model.nx, ny: model.ny, nz: model.nz,
                    channel: model.channel,
                    viewMode: model.viewMode == .slice ? "slice" : "volume",
                    colormap: model.colormap.rawValue,
                    stretch: model.stretch.rawValue,
                    windowLo: Double(model.windowLo),
                    windowHi: Double(model.windowHi),
                    density: Double(model.density),
                    maxIntensityProjection: model.mip,
                    autoOrbit: model.autoOrbit,
                    isPlaying: model.isPlaying,
                    background: model.background.rawValue,
                    spectralScale: Double(model.spectralScale),
                    quality: Double(model.volumeSteps),
                    showSlicePlane: model.showSlicePlane,
                    playbackFPS: model.playbackFPS,
                    opacityCurve: model.transferFunction.map { [Double($0.x), Double($0.y)] },
                    camera: .init(
                        azimuthDeg: Double(model.cameraAzimuth) * 180 / .pi,
                        elevationDeg: Double(model.cameraElevation) * 180 / .pi,
                        distance: Double(model.cameraDistance)))
                answer.sliceProblem = model.slice.problem?.message
                return answer
            }
        })
    }

    func makeSetCubeViewTool() -> SetCubeViewTool {
        let activity = agentsService.activityStore
        return SetCubeViewTool(apply: { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            try await MainActor.run {
                let model = self.cubeViewer
                guard model.isLoaded else { throw ToolFailureReason.notOpen("No cube is open in the Cube Viewer") }
                try CubeViewChange(args, on: model).apply(to: model)
                if args.reveal == true { self.navigateTo(.cubeViewer) }
                activity.append(.live(
                    kind: "set_cube_view", summary: "Adjusted the Cube view",
                    origin: .external(clientID: "set_cube_view")))
            }
        })
    }

    func makeSetCubeCameraTool() -> SetCubeCameraTool {
        let activity = agentsService.activityStore
        return SetCubeCameraTool(apply: { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            return try await MainActor.run {
                let model = self.cubeViewer
                guard model.isLoaded else { throw ToolFailureReason.notOpen("No cube is open in the Cube Viewer") }
                if let z = args.zoomFactor, z <= 0 { return .rejected("zoomFactor must be > 0") }

                let degToRad = Float.pi / 180
                var azimuth = args.azimuthDeg.map { Float($0) * degToRad } ?? model.cameraAzimuth
                var elevation = args.elevationDeg.map { Float($0) * degToRad } ?? model.cameraElevation
                var distance = args.distance.map(Float.init) ?? model.cameraDistance
                if let d = args.orbitByAzimuthDeg { azimuth += Float(d) * degToRad }
                if let d = args.orbitByElevationDeg { elevation += Float(d) * degToRad }
                if let z = args.zoomFactor { distance /= Float(z) }
                elevation = CubeViewerModel.clamped(elevation: elevation)
                distance = CubeViewerModel.clamped(distance: distance)
                // A number past Float's range is infinite, and two of them can cancel to NaN.
                guard azimuth.isFinite, elevation.isFinite, distance.isFinite else {
                    return .rejected("the camera angles and distance must be ordinary numbers")
                }

                // The camera only exists in volume mode — switch so the
                // user actually sees the move.
                if model.viewMode != .volume { model.viewMode = .volume }
                if args.reveal == true { self.navigateTo(.cubeViewer) }

                let duration = (self.reduceMotion || args.animated == false) ? 0 : 0.6
                model.animateCamera(
                    azimuth: azimuth, elevation: elevation, distance: distance,
                    duration: duration)

                activity.append(.live(
                    kind: "set_cube_camera", summary: "Moved the Cube camera",
                    origin: .external(clientID: "set_cube_camera")))
                // The target it moves to, as asked or held to the bounds — not
                // where the easing is now — to the hundredth (plan 30 N7).
                func rounded(_ value: Double) -> Double { (value * 100).rounded() / 100 }
                return .applied(SetCubeCameraTool.Pose(
                    azimuthDeg: rounded(Double(azimuth) * 180 / .pi),
                    elevationDeg: rounded(Double(elevation) * 180 / .pi),
                    distance: rounded(Double(distance))))
            }
        })
    }

    func makeProbeCubeSpectrumTool() -> ProbeCubeSpectrumTool {
        ProbeCubeSpectrumTool(probe: { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("appState gone") }
            return try await self.probeCubeSpectrum(args)
        })
    }

    func makeListRecentCubesTool() -> ListRecentFilesTool {
        ListRecentFilesTool.cubes { await RecentFiles.cubes.present().map { .init(name: $0.name, path: $0.path) } }
    }

    func makeShowCubeSpectrumTool() -> ShowCubeSpectrumTool {
        ShowCubeSpectrumTool(apply: { [weak self] visible in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            try await MainActor.run {
                guard self.cubeViewer.isLoaded else { throw ToolFailureReason.notOpen("No cube is open in the Cube Viewer") }
                self.cubeViewer.showSpectrumPanel = visible
                self.navigateTo(.cubeViewer)
            }
        })
    }

    func makeGetCubeChannelProfileTool() -> GetCubeChannelProfileTool {
        GetCubeChannelProfileTool(profile: { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            return try await MainActor.run {
                let cube = self.cubeViewer
                guard cube.isLoaded else { throw ToolFailureReason.notOpen("No cube is open in the Cube Viewer") }
                guard let means = cube.channelProfile, !means.isEmpty else {
                    throw ToolFailureReason.notOpen("This cube has no channel profile")
                }
                // The spectrum's binning, by default to at most `profilePoints` values (plan 30 P).
                let bin = args.bin ?? CubeSpectrumSlice.bin(toAtMost: CubeSpectrumSlice.profilePoints, count: means.count,
                                                            first: args.firstChannel, last: args.lastChannel)
                let part = try cube.spectrumPart(means, first: args.firstChannel, last: args.lastChannel, bin: bin)
                return GetCubeChannelProfileTool.Output(
                    channelCount: cube.nz, firstChannel: part.slice.first, lastChannel: part.slice.last, bin: part.slice.bin,
                    unit: part.unit, spectralAxis: part.spectralAxis, axis: part.slice.axis, means: part.slice.values,
                    blankedChannels: part.slice.blanked, truncated: part.slice.truncated)
            }
        })
    }

    func makeSetCubeTransferTool() -> SetCubeTransferTool {
        SetCubeTransferTool(apply: { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            try await MainActor.run {
                let cube = self.cubeViewer
                guard cube.isLoaded else { throw ToolFailureReason.notOpen("No cube is open in the Cube Viewer") }
                if args.reset == true {
                    cube.transferFunction = CubeViewerModel.defaultTransferFunction
                } else if let curve = args.opacityCurve {
                    if let error = SetCubeViewTool.validateOpacityCurve(curve) {
                        throw ToolFailureReason.invalidArgument(error)
                    }
                    cube.transferFunction = curve.map { SIMD2(Float($0[0]), Float($0[1])) }
                } else { throw ToolFailureReason.invalidArgument("Pass opacityCurve or reset: true") }
                self.navigateTo(.cubeViewer)
            }
        })
    }

    func makeSwitchCubeTabTool() -> SwitchCubeTabTool {
        SwitchCubeTabTool(apply: { [weak self] index in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            try await MainActor.run {
                guard self.cubeTabHost.tabs.indices.contains(index) else {
                    throw ToolFailureReason.invalidArgument("index \(index) out of range 0…\(max(0, self.cubeTabHost.tabs.count - 1))")
                }
                self.cubeTabHost.activeTabIndex = index
                self.navigateTo(.cubeViewer)
            }
        })
    }

    private func probeCubeSpectrum(_ args: ProbeCubeSpectrumTool.Args) async throws -> ProbeCubeSpectrumTool.Output {
        let (x, y) = (args.x, args.y)
        let model = cubeViewer
        guard model.isLoaded else {
            throw ToolFailureReason.notOpen(
                "No cube is open in the Cube Viewer — call navigate_to(mode: cubeViewer) after open_cube, or open a cube first.")
        }
        guard x >= 0, y >= 0, x < model.nx, y < model.ny else {
            throw ToolFailureReason.invalidArgument("pixel (\(x), \(y)) outside \(model.nx)×\(model.ny)")
        }
        if model.isStreamed {
            throw ToolFailureReason.invalidArgument(
                "Spectrum probe needs the whole cube in RAM. This cube is streamed (too large to load fully). Use get_cube_view / get_cube_channel_profile instead — do not request a full in-memory load (OOM risk).")
        }
        // Before the probe, which shows its spectrum on screen: a refused call leaves it as it was.
        if let problem = CubeSpectrumSlice.problem(count: model.nz, first: args.firstChannel,
                                                   last: args.lastChannel, bin: args.bin) {
            throw ToolFailureReason.invalidArgument(problem.message)
        }
        // This call's own spectrum: another probe may have replaced the model's by now.
        guard let spectrum = await model.probe(x: x, y: y) else {
            throw ToolFailureReason.backendError(model.probeUnavailableReason ?? "spectrum unavailable")
        }
        let part = try model.spectrumPart(spectrum, first: args.firstChannel, last: args.lastChannel, bin: args.bin)
        return ProbeCubeSpectrumTool.Output(
            x: x, y: y, channelCount: model.nz,
            firstChannel: part.slice.first, lastChannel: part.slice.last, bin: part.slice.bin,
            unit: part.unit, spectralAxis: part.spectralAxis,
            axis: part.slice.axis, spectrum: part.slice.values, blankedChannels: part.slice.blanked,
            truncated: part.slice.truncated)
    }
}

/// A `set_cube_view` call, checked whole before any of it is applied: a
/// refused call changes nothing.
@MainActor
private struct CubeViewChange {
    let args: SetCubeViewTool.Args
    private var viewMode: CubeViewMode?
    private var colormap: FITSRenderParams.ColormapType?
    private var stretch: FITSRenderParams.StretchMode?
    private var window: (lo: Float, hi: Float)?
    private var background: CubeBackground?

    init(_ args: SetCubeViewTool.Args, on model: CubeViewerModel) throws {
        self.args = args
        func refuse(_ message: String) -> ToolFailureReason { .invalidArgument(message) }
        if let mode = args.viewMode {
            switch mode {
            case "slice": viewMode = .slice
            case "volume": viewMode = .volume
            default: throw refuse("Unknown viewMode '\(mode)'")
            }
        }
        if let ch = args.channel, !(0..<model.nz).contains(ch) {
            throw refuse("channel \(ch) out of range 0…\(model.nz - 1)")
        }
        if let c = args.colormap {
            guard let map = FITSRenderParams.ColormapType(rawValue: c) else { throw refuse("Unknown colormap '\(c)'") }
            colormap = map
        }
        if let s = args.stretch {
            guard let mode = FITSRenderParams.StretchMode(rawValue: s) else { throw refuse("Unknown stretch '\(s)'") }
            stretch = mode
        }
        if args.windowLo != nil || args.windowHi != nil {
            let lo = args.windowLo.map(Float.init) ?? model.windowLo
            let hi = args.windowHi.map(Float.init) ?? model.windowHi
            guard lo < hi else { throw refuse("windowLo must be < windowHi") }
            // 0 and 1 are the p0.1 and p99.9; Full Range reaches the data's min and max past them.
            let bounds = model.windowBounds
            let (least, most) = (bounds.lowerBound, bounds.upperBound)
            guard lo >= least, hi <= most else {
                throw refuse(String(format: "windowLo and windowHi lie within %.4f…%.4f on this cube, its min and max; 0 and 1 are its p0.1 and p99.9",
                                    least, most))
            }
            window = (lo, hi)
        }
        if let d = args.density, !(d >= 0 && Float(d).isFinite) { throw refuse("density must be ≥ 0") }
        if let bg = args.background {
            guard let value = CubeBackground(rawValue: bg) else { throw refuse("Unknown background '\(bg)'") }
            background = value
        }
        if let scale = args.spectralScale, !(0.5...4).contains(scale) { throw refuse("spectralScale must be 0.5–4") }
        if let quality = args.quality, !(96...768).contains(quality) { throw refuse("quality must be 96–768") }
        if let fps = args.playbackFPS, !(0.5...60).contains(fps) { throw refuse("playbackFPS must be 0.5–60") }
        if let curve = args.opacityCurve, let error = SetCubeViewTool.validateOpacityCurve(curve) { throw refuse(error) }
        if let auto = args.autoWindow, !["auto", "percentile", "full"].contains(auto) {
            throw refuse("Unknown autoWindow '\(auto)' — use auto, percentile or full")
        }
    }

    func apply(to model: CubeViewerModel) {
        if let viewMode { model.viewMode = viewMode }
        if let channel = args.channel { model.setChannel(channel) }
        if let colormap { model.colormap = colormap }
        if let stretch { model.stretch = stretch }
        if let window { (model.windowLo, model.windowHi) = window }
        if let density = args.density { model.density = Float(density) }
        if let mip = args.maxIntensityProjection { model.mip = mip }
        if let orbit = args.autoOrbit { model.autoOrbit = orbit }
        if let playing = args.playing {
            if playing { model.startPlayback() } else { model.stopPlayback() }
        }
        if let background { model.background = background }
        if let scale = args.spectralScale { model.spectralScale = Float(scale) }
        if let quality = args.quality { model.volumeSteps = Float(quality) }
        if let marker = args.showSlicePlane { model.showSlicePlane = marker }
        if let fps = args.playbackFPS { model.playbackFPS = fps }
        if let curve = args.opacityCurve { model.transferFunction = curve.map { SIMD2(Float($0[0]), Float($0[1])) } }
        switch args.autoWindow {
        case "auto": model.autoWindow()
        case "percentile": model.autoWindowPercentile()
        case "full": model.autoWindowFullRange()
        default: break
        }
        // The UI's bindings request a slice re-render on every slice-affecting
        // change; tool-driven changes must too, or the slice pane goes stale.
        if colormap != nil || stretch != nil || window != nil { model.requestSliceRender() }
    }
}

private extension CubeViewerModel {
    /// Part of a spectrum of this cube, with its unit and spectral axis, as
    /// the spectrum probe and the channel profile answer it.
    func spectrumPart(_ spectrum: [Float], first: Int?, last: Int?, bin: Int?) throws
        -> (slice: CubeSpectrumSlice, unit: String?, spectralAxis: ProbeCubeSpectrumTool.Output.SpectralAxis?) {
        let spectral = wcs?.spectral
        let slice: CubeSpectrumSlice
        switch CubeSpectrumSlice.make(spectrum, first: first, last: last, bin: bin,
                                      axisValue: spectral.map { axis in { axis.value(atChannel: $0) } }) {
        case .success(let made): slice = made
        case .failure(let problem): throw ToolFailureReason.invalidArgument(problem.message)
        }
        let unit = bunit.trimmingCharacters(in: .whitespaces)
        return (slice, unit.isEmpty ? nil : unit, spectral.map { .init(type: $0.ctype, unit: $0.valueUnit) })
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import Observation
import VerbinalKit
#if os(macOS)
import AppKit
#endif
#if canImport(MetricKit)
import MetricKit
#endif

/// Opening a FITS file in the viewer it needs: the 2D viewer, the cube, or the person's choice.
extension AppState {
    /// Agent-facing copy when the "Open as…" sheet is showing. Shared by
    /// `get_current_view`, `open_local_file`, and `open_vospace_file`.
    nonisolated static func viewerChoiceAgentNote(filename: String) -> String {
        "An Open as… sheet is showing for \(filename). Call choose_viewer(viewer: \"fits\") for the 2D FITS Viewer, choose_viewer(viewer: \"cube\") for the 3D Cube Viewer, or choose_viewer(viewer: \"dismiss\") to close the sheet."
    }

    /// Agent-facing copy for an open still loading at the deadline. Shared
    /// by every tool that opens a file.
    nonisolated static func stillLoadingAgentNote(filename: String, viewer: AstronomyViewerChoice) -> String {
        let (name, read) = viewer == .fits
            ? ("FITS Viewer", "get_fits_view (isOpen)")
            : ("Cube Viewer", "get_cube_view")
        return "\(filename) is still loading in the \(name) — it is large, not failed. Do not open it again (a second open only switches to its tab); check \(read) or list_open_tabs until it is there."
    }

    /// Opens `url` in Spec Viewer and brings it up, showing the spectrum
    /// `choiceID` when the file offers it (a FITS table's `hdu<n>`) — from
    /// another viewer's button (plan 55 tier 1.5).
    #if os(macOS)
    @discardableResult
    func openInSpecViewer(_ url: URL, choiceID: String? = nil) -> Task<Void, Never> {
        navigateTo(.specViewer)
        return Task {
            guard let source = await specViewer.open(url), let choiceID,
                  source.choices.contains(where: { $0.id == choiceID }) else { return }
            specViewer.choose(choiceID, of: source.id)
        }
    }

    /// The Cube Viewer's spectrum probe, sent to Spec Viewer as a source of
    /// its own on the cube's spectral axis (plan 55 tier 1.5, Q6); why not,
    /// when there is no probe or the axis is no spectrum.
    func sendCubeSpectrumToSpecViewer() -> String? {
        let cube = cubeViewer
        guard let values = cube.probeSpectrum, let point = cube.probePoint, let url = cube.fileURL else {
            return String(localized: "Probe a pixel first: its spectrum is what is sent")
        }
        guard let axis = cube.wcs?.spectral else { return String(localized: "The cube has no spectral axis") }
        var observation = Spectrum1D.Observation()
        observation.object = cube.fileName
        let what = String(localized: "spaxel (\(point.x), \(point.y)) of \(url.lastPathComponent)")
        guard let spectrum = Spectrum1D.fromCube(values, axis: axis, bunit: cube.bunit, what: what, observation: observation) else {
            return String(localized: "The cube's third axis (\(axis.ctype)) is no spectral axis")
        }
        specViewer.add(spectrum, id: "spaxel-\(point.x)-\(point.y)",
                       name: String(localized: "Spaxel (\(point.x), \(point.y))"), from: url)
        navigateTo(.specViewer)
        return nil
    }
    #endif

    /// Where a file of the person's opens (plan 56): Spec Viewer, or one of
    /// the astronomy viewers.
    enum FileViewer: Equatable, Sendable {
        case astronomy(AstronomyViewerChoice)
        case spec
    }

    /// Opens a file of the person's in the viewer it is for — from Research,
    /// Storage, the file browser or the Open As sheet (plan 56): a spectrum in
    /// Spec Viewer, any other FITS file in the FITS Viewer, a cube in Cube
    /// Viewer once the person has chosen (the Open As sheet asks); `viewer`
    /// names one instead. The app runs the open on its own hosts, not a
    /// screen: a screen's task that cancelled itself left a tab with nothing
    /// in it (the person's report, 2026-11-05). A tab whose file will not
    /// load stays, with its error and Retry.
    @discardableResult
    func open(_ url: URL, in viewer: FileViewer? = nil) -> Task<Void, Never> {
        Task {
            let chosen: FileViewer?
            if let viewer { chosen = viewer } else { chosen = await fileViewer(for: url) }
            switch chosen {
            case .spec?:
                #if os(macOS)
                await openInSpecViewer(url).value
                #endif
            case .astronomy(.fits)?:
                #if os(macOS)
                navigateTo(.fitsViewer)
                await fitsTabHost.openFile(url: url)
                #else
                pendingFITSURL = url
                navigateTo(.fitsViewer)
                #endif
            case .astronomy(.cube)?:
                #if os(macOS)
                navigateTo(.cubeViewer)
                await cubeTabHost.openFile(url: url)
                #endif
            case nil:
                pendingViewerChoiceURL = url
            }
        }
    }

    /// The viewer `url`'s content is for, from its headers alone; nil when
    /// the person chooses (a cube may be read as images too).
    func fileViewer(for url: URL) async -> FileViewer? {
        #if os(macOS)
        let ext = url.pathExtension.lowercased()
        if !FileHelper.isFITS(ext), SpecViewerModel.fileExtensions.contains(ext) { return .spec }
        #endif
        switch await Self.fitsContent(url) {
        case .cube: return nil
        #if os(macOS)
        case .spectrum: return .spec
        #endif
        default: return .astronomy(.fits)
        }
    }

    /// Open a FITS file in the right viewer, by the router: what the screens'
    /// buttons call. MCP callers use `openAstronomyFITSAwaitingChoice`, which
    /// waits for the load and reports its failure instead.
    @discardableResult
    func openAstronomyFITS(url: URL, viewer: AstronomyViewerChoice? = nil) -> Task<Void, Never> {
        open(url, in: viewer.map(FileViewer.astronomy))
    }

    /// Which viewer a file opens in — decided once for the UI and the
    /// agent paths. Nil: ask (the "Open as…" sheet).
    func astronomyRoute(for url: URL, viewer: AstronomyViewerChoice?) async -> AstronomyViewerChoice? {
        if let viewer { return viewer }
        return await Self.fitsIsCube(url) ? nil : .fits
    }

    #if os(macOS)
    /// Agent path: shows the viewer, opens `url` there, and waits for the
    /// pixels — or until `agentOpenWait`, answering `.loading` while the
    /// load carries on. A failed load leaves no dead tab and throws.
    func loadForAgent(url: URL, in viewer: AstronomyViewerChoice) async throws -> AstronomyOpenOutcome {
        switch viewer {
        case .fits:
            return try await loadNow(url: url, in: fitsTabHost, mode: .fitsViewer, as: viewer)
        case .cube:
            return try await loadNow(url: url, in: cubeTabHost, mode: .cubeViewer, as: viewer)
        }
    }

    private enum LoadRace: Sendable {
        case finished(failure: String?)
        case stillLoading
    }

    func loadNow<Host: ViewerTabHosting>(
        url: URL, in host: Host, mode: AppMode, as viewer: AstronomyViewerChoice
    ) async throws -> AstronomyOpenOutcome {
        navigateTo(mode)
        let race = await withHardDeadline(
            seconds: agentOpenWait,
            cancelsWork: false,
            onDeadline: { LoadRace.stillLoading },
            work: { @MainActor in .finished(failure: await host.openFileDiscardingFailure(url: url)) })
        switch race {
        case .finished(nil): return .opened(viewer)
        case .finished(let failure?): throw AstronomyOpenError(message: failure)
        case .stillLoading: return .loading(viewer)
        }
    }
    #endif

    #if os(macOS)
    /// The assistants' `open(_:in:)` (plan 55 1.5): `url` in `viewer`, else in
    /// the viewer its content is for, as the person's Open takes it — waiting
    /// for the load as `loadForAgent` does. Answers what the assistant should
    /// know: the Open As sheet is asking, or the load carries on.
    func openForAgent(_ url: URL, in viewer: FileViewer?) async throws -> String? {
        let name = url.lastPathComponent
        let chosen: FileViewer?
        if let viewer { chosen = viewer } else { chosen = await fileViewer(for: url) }
        switch chosen {
        case .spec?:
            navigateTo(.specViewer)
            guard await specViewer.open(url) != nil else {
                throw AstronomyOpenError(message: specViewer.document.state.problem?.message
                                         ?? "\(name) holds no spectrum Spec Viewer reads")
            }
            return nil
        case .astronomy(let choice)?:
            switch try await loadForAgent(url: url, in: choice) {
            case .loading(let viewer): return Self.stillLoadingAgentNote(filename: name, viewer: viewer)
            case .opened, .awaitingViewerChoice: return nil
            }
        case nil:
            pendingViewerChoiceURL = url
            return Self.viewerChoiceAgentNote(filename: name)
        }
    }
    #endif

    /// Error from a viewer load that failed after the file was handed off.
    struct AstronomyOpenError: Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Same routing as `openAstronomyFITS`, but waits for the header-only
    /// cube detection so MCP tools can return `pendingViewerChoice`, and
    /// for the load (up to `agentOpenWait`) so `opened: true` is honest.
    @discardableResult
    func openAstronomyFITSAwaitingChoice(
        url: URL,
        viewer: AstronomyViewerChoice? = nil
    ) async throws -> AstronomyOpenOutcome {
        guard let viewer = await astronomyRoute(for: url, viewer: viewer) else {
            pendingViewerChoiceURL = url
            return .awaitingViewerChoice
        }
        #if os(macOS)
        return try await loadForAgent(url: url, in: viewer)
        #else
        dispatch(viewer == .fits ? .openFITS(url: url) : .openCube(url: url))
        return .opened(viewer)
        #endif
    }

    @discardableResult
    func openPendingViewerChoiceAsFITS() -> Task<Void, Never>? {
        guard let url = pendingViewerChoiceURL else { return nil }
        pendingViewerChoiceURL = nil
        return open(url, in: .astronomy(.fits))
    }

    @discardableResult
    func openPendingViewerChoiceAsCube() -> Task<Void, Never>? {
        guard let url = pendingViewerChoiceURL else { return nil }
        pendingViewerChoiceURL = nil
        return open(url, in: .astronomy(.cube))
    }

    /// What a FITS file holds, from its headers alone (plan 56), so Research
    /// names its button with the viewer the router will pick.
    nonisolated static func fitsContent(_ url: URL) async -> FITSContent {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let source = try? LocalFileCubeSource(url: url) else { return .nothing }
        return await FITSContent.of(source: source)
    }

    /// Whether a FITS file is a spectral cube (NAXIS≥3).
    nonisolated static func fitsIsCube(_ url: URL) async -> Bool {
        await fitsContent(url) == .cube
    }
}

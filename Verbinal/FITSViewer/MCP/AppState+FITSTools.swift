// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import AppKit
import Foundation
import VerbinalKit
import MCPCore

/// FITS viewer: header/WCS reads, view control, and the parity batch
/// (HDU, auto-cut, blink, tab sync, search at crosshair).
extension AppState {
    // MARK: - FITS domain

    func makeGetFITSHeaderTool(store: ObservationStore) -> GetFITSHeaderTool {
        GetFITSHeaderTool(resolve: { id, file in
            try await Self.resolveFITS(id: id, file: file, store: store)
        })
    }

    func makeGetFITSWCSTool(store: ObservationStore) -> GetFITSWCSTool {
        var tool = GetFITSWCSTool(resolve: { id, file in
            try await Self.resolveFITS(id: id, file: file, store: store)
        })
        tool.onScreenHDU = { [weak self] url in
            guard let self else { return nil }
            return await MainActor.run {
                self.fitsTabHost.tab(showing: url).flatMap { $0.isLoaded ? $0.selectedHDUIndex : nil }
            }
        }
        return tool
    }

    func makeGetFITSSpectrumTool(store: ObservationStore) -> GetFITSSpectrumTool {
        GetFITSSpectrumTool(read: { [weak self] id, file, hduIndex in
            if let id {
                let obs = try await MainActor.run { try store.recordForTool(id) }
                return try Self.withRecordFile(obs, named: file) { try Self.table(in: $0, hduIndex: hduIndex) }
            }
            if file != nil { throw ToolFailureReason.invalidArgument(Self.fileNeedsRecord) }
            guard let self else { throw ToolFailureReason.backendError("appState gone") }
            let tab = await MainActor.run { () -> (url: URL?, index: Int, table: FITSTableContent?) in
                let tab = self.fitsTabHost.activeTab
                return (tab?.fileURL, tab?.selectedHDUIndex ?? 0, tab?.table)
            }
            guard let url = tab.url else { throw ToolFailureReason.invalidArgument("No FITS tab is open — pass downloaded_observation_id") }
            if hduIndex == nil, let shown = tab.table {
                return .init(file: url.lastPathComponent, hduIndex: tab.index, content: shown)
            }
            let didStart = url.startAccessingSecurityScopedResource()
            defer { if didStart { url.stopAccessingSecurityScopedResource() } }
            return try Self.table(in: url, hduIndex: hduIndex)
        })
    }

    /// The table at `hduIndex` of the FITS file at `url`, or its first with a spectrum.
    nonisolated static func table(in url: URL, hduIndex: Int?) throws -> GetFITSSpectrumTool.Table {
        let data = try Gzip.mapped(url)
        let file = try FITSParser.parse(from: data, url: url)
        if let hduIndex {
            guard file.hdus.indices.contains(hduIndex) else {
                throw ToolFailureReason.invalidArgument("hduIndex \(hduIndex) out of range [0, \(file.hdus.count - 1)]")
            }
            guard let content = FITSTableContent.read(file.hdus[hduIndex], in: data) else {
                throw ToolFailureReason.invalidArgument("HDU \(hduIndex) is not a binary table")
            }
            return .init(file: url.lastPathComponent, hduIndex: hduIndex, content: content)
        }
        guard let first = FITSTableContent.first(of: file, in: data) else {
            throw ToolFailureReason.invalidArgument("\(url.lastPathComponent) has no binary table")
        }
        return .init(file: url.lastPathComponent, hduIndex: first.hdu.id, content: first.content)
    }

    /// Reads a downloaded observation's file, by name or its main one, and returns the snapshot.
    nonisolated private static func resolveFITS(id: String, file name: String?, store: ObservationStore) async throws -> ResolvedFITS? {
        let obs = try await MainActor.run { try store.recordForTool(id) }
        return try withRecordFile(obs, named: name) { try parsed($0, of: obs) }
    }

    // MARK: - FITS viewer control

    func makeGetFITSViewTool() -> GetFITSViewTool {
        GetFITSViewTool(snapshot: { [weak self] in
            guard let self else { return .notOpen() }
            return await self.fitsViewSnapshot()
        })
    }

    func makeSetFITSViewTool() -> SetFITSViewTool {
        SetFITSViewTool(apply: { [weak self] args in
            guard let self else { return "App state unavailable" }
            return await self.applyFITSView(args)
        })
    }

    func makeFITSGotoCoordinateTool() -> FITSGotoCoordinateTool {
        FITSGotoCoordinateTool(goTo: { [weak self] ra, dec in
            guard let self else { return nil }
            return await MainActor.run {
                guard let tab = self.fitsTabHost.activeTab, tab.wcs != nil,
                      let hdu = tab.selectedHDU else { return nil }
                switch tab.goToCoordinate(ra: ra, dec: dec) {
                case .centred:
                    return .centred
                case .offImage(let x, let y):
                    return .offImage(x: x, y: y, whereItFalls: FITSViewerModel.whereItFalls(
                        x: x, y: y, width: hdu.header.naxis1, height: hdu.header.naxis2))
                case .unplaceable:
                    return .unplaceable
                }
            }
        })
    }

    func makeGetFITSImageTool() -> ViewerImageTool {
        ViewerImageTool.fits { [weak self] maxSide in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            return try await MainActor.run {
                if self.fitsTabHost.activeTab?.table != nil {
                    throw ToolFailureReason.notOpen(GetFITSSpectrumTool.tableShown)
                }
                guard let tab = self.fitsTabHost.activeTab, tab.isLoaded, let hdu = tab.selectedHDU,
                      let rendered = tab.renderedImage, let viewport = tab.displayTransform(canvasSize: tab.lastCanvasSize) else {
                    throw ToolFailureReason.notOpen("No image is on screen in the FITS Viewer — open one first")
                }
                guard var snapshot = FITSViewSnapshot.make(
                    rendered: rendered, viewport: viewport, naxis2: hdu.header.naxis2,
                    crosshair: tab.crosshairPixel, maxSide: maxSide) else {
                    throw ToolFailureReason.backendError("the FITS view could not be drawn")
                }
                // The marks the person sees on it, drawn as the viewer draws them.
                let marks = tab.markTarget.map { self.marks.marks(on: $0) } ?? []
                if let projection = tab.markProjection(canvasSize: viewport.canvasSize) {
                    snapshot = snapshot.drawingMarks(marks, projection: projection, canvas: viewport.canvasSize)
                }
                var caption: [String: JSONValue] = [
                    "file": .string(tab.fileURL?.path ?? ""),
                    "hduIndex": .int(tab.selectedHDUIndex),
                    "fitsSize": .object(["naxis1": .int(hdu.header.naxis1), "naxis2": .int(hdu.header.naxis2)]),
                    "zoom": .double(tab.viewport.zoom),
                    "rotationDeg": .double(tab.viewport.rotation * 180 / .pi),
                    "flipX": .bool(tab.viewport.flipX),
                    "colormap": .string(tab.renderParams.colormap.rawValue),
                    "stretch": .string(tab.renderParams.stretch.rawValue),
                    "marks": .int(marks.count),
                ]
                let centre = snapshot.fitsPixel(u: Double(snapshot.image.width) / 2, v: Double(snapshot.image.height) / 2)
                var centreFacts: [String: JSONValue] = ["x": .double(centre.x), "y": .double(centre.y)]
                if let wcs = tab.wcs {
                    let sky = wcs.pixelToWorld(x: centre.x, y: centre.y)
                    centreFacts["raDeg"] = .double(sky.ra)
                    centreFacts["decDeg"] = .double(sky.dec)
                }
                caption["centre"] = .object(centreFacts)
                return ViewerPicture(image: snapshot.image, caption: caption, toFITSPixel: snapshot.toFITS)
            }
        }
    }

    func makeProbeFITSPixelTool() -> ProbeFITSPixelTool {
        ProbeFITSPixelTool(probe: { [weak self] x, y in
            guard let self else { throw ToolFailureReason.backendError("appState gone") }
            return try await MainActor.run {
                guard let tab = self.fitsTabHost.activeTab, let hdu = tab.selectedHDU else {
                    throw ToolFailureReason.notOpen("No FITS image is open in the viewer")
                }
                guard tab.table == nil else { throw ToolFailureReason.notOpen(GetFITSSpectrumTool.tableShown) }
                guard let result = tab.probePixel(x: x, y: y) else {
                    throw ToolFailureReason.invalidArgument(
                        "pixel (\(x), \(y)) outside \(hdu.header.naxis1)×\(hdu.header.naxis2)")
                }
                return ProbeFITSPixelTool.Output(
                    x: x, y: y, value: result.value, raDeg: result.ra, decDeg: result.dec)
            }
        })
    }

    func makeListFITSBookmarksTool() -> ListFITSBookmarksTool {
        ListFITSBookmarksTool(snapshot: { [weak self] in
            guard let self else { return [] }
            return await MainActor.run {
                return self.fitsBookmarks.bookmarks.map {
                    ListFITSBookmarksTool.Entry(
                        id: $0.id.uuidString, label: $0.label,
                        raDeg: $0.ra, decDeg: $0.dec,
                        sourceFilePath: $0.sourceFilePath,
                        savedAtISO: $0.savedAt.ISO8601Format())
                }
            }
        })
    }

    private func fitsViewSnapshot() -> GetFITSViewTool.Output {
        let host = fitsTabHost
        let paths = host.tabPaths
        guard let tab = host.activeTab, tab.isLoaded, let hdu = tab.selectedHDU else {
            return .notOpen(
                openTabPaths: paths,
                activeTabIndex: host.tabs.isEmpty ? nil : host.activeTabIndex)
                .with(host.activeTab?.document.state ?? .empty, nothingOpen: GetFITSViewTool.Output.nothingOpen)
        }
        var crosshair: GetFITSViewTool.Output.Crosshair?
        if let point = tab.crosshairPixel {
            // Same array indices `probe_fits_pixel` takes, so an agent can
            // probe the pixel under the crosshair without converting.
            let pixel = FITSViewerModel.arrayPixel(atDisplay: point, naxis2: hdu.header.naxis2)
            crosshair = .init(
                x: pixel.x, y: pixel.y,
                raDeg: tab.crosshairRADeg, decDeg: tab.crosshairDecDeg,
                value: tab.crosshairValue)
        }
        return GetFITSViewTool.Output(
            isOpen: true,
            filePath: tab.fileURL?.path,
            identity: tab.fileURL.flatMap { FileOrigins.shared.sharedIdentity(of: $0) },
            hduIndex: tab.selectedHDUIndex,
            imageWidth: tab.table == nil ? hdu.header.naxis1 : nil,
            imageHeight: tab.table == nil ? hdu.header.naxis2 : nil,
            stretch: tab.renderParams.stretch.rawValue,
            colormap: tab.renderParams.colormap.rawValue,
            minCut: Double(tab.renderParams.minCut),
            maxCut: Double(tab.renderParams.maxCut),
            zoom: tab.viewport.zoom,
            rotationRadians: tab.viewport.rotation,
            crosshair: crosshair,
            openTabPaths: paths,
            activeTabIndex: host.activeTabIndex,
            shows: tab.table.map { $0.spectrum == nil ? "table" : "spectrum" }, selectingArea: fitsMarkEditor.selectingArea ? true : nil,
            canvasTool: fitsMarkEditor.tool.rawValue).with(tab.document.state)
    }

    /// Everything is checked before anything changes: a refused call changes nothing.
    private func applyFITSView(_ args: SetFITSViewTool.Args) -> String? {
        let host = fitsTabHost
        if let idx = args.tabIndex, !host.tabs.indices.contains(idx) {
            return host.tabs.isEmpty ? "No FITS tabs are open"
                : "tabIndex \(idx) out of range 0…\(host.tabs.count - 1)"
        }
        guard let tab = args.tabIndex.map({ host.tabs[$0] }) ?? host.activeTab else { return "No FITS file is open in the viewer" }

        var mode: FITSRenderParams.StretchMode?
        if let s = args.stretch {
            guard let named = FITSRenderParams.StretchMode(rawValue: s) else { return "Unknown stretch '\(s)'" }
            mode = named
        }
        var map: FITSRenderParams.ColormapType?
        if let c = args.colormap {
            guard let named = FITSRenderParams.ColormapType(rawValue: c) else { return "Unknown colormap '\(c)'" }
            map = named
        }
        var cuts: (lo: Float, hi: Float)?
        if args.minCut != nil || args.maxCut != nil {
            let lo = args.minCut.map(Float.init) ?? tab.renderParams.minCut
            let hi = args.maxCut.map(Float.init) ?? tab.renderParams.maxCut
            guard lo.isFinite, hi.isFinite, lo < hi else { return "minCut must be < maxCut" }
            cuts = (lo, hi)
        }
        if let z = args.zoom, !(z > 0 && z.isFinite) { return "zoom must be > 0" }

        let needsRender = mode != nil || map != nil || cuts != nil
        if needsRender || args.zoom != nil || args.fitToWindow == true || args.northUp == true || args.selectArea == true {
            guard tab.isLoaded else { return "No FITS file is open in the viewer" }
            if tab.table != nil { return GetFITSSpectrumTool.tableShown }
        }
        if args.fitToWindow == true, !(tab.lastCanvasSize.width > 0 && tab.lastCanvasSize.height > 0) {
            return "The FITS viewer canvas hasn't been laid out yet — open the FITS Viewer first"
        }
        // The one refusal Select Area has of its own, asked before anything changes.
        if args.selectArea == true, let problem = MarkEditor.areaProblem(over: tab) { return problem }

        if let idx = args.tabIndex { host.activeTabIndex = idx }
        if let mode { tab.renderParams.stretch = mode }
        if let map { tab.renderParams.colormap = map }
        if let cuts { (tab.renderParams.minCut, tab.renderParams.maxCut) = cuts }
        if needsRender { tab.renderImage() }
        if let z = args.zoom { tab.setZoom(z) }
        if args.fitToWindow == true { tab.fitToWindow(canvasSize: tab.lastCanvasSize) }
        if args.northUp == true { tab.applyNorthUp() }
        if let on = args.selectArea, let problem = fitsMarkEditor.setSelectingArea(on, over: tab) { return problem }

        agentsService.activityStore.append(.live(
            kind: "set_fits_view", summary: "Adjusted the FITS view",
            origin: .external(clientID: "set_fits_view")))
        return nil
    }

    // MARK: - FITS viewer parity (HDU, auto-cut, blink, sync, export)

    func makeSelectHDUTool() -> SelectHDUTool {
        let activity = agentsService.activityStore
        return SelectHDUTool(select: { [weak self] index in
            guard let self else { return "App state unavailable" }
            // Validate on the main actor, then run the (async, main-actor)
            // HDU switch outside the synchronous run block.
            let validated: (tab: FITSViewerModel?, error: String?) = await MainActor.run {
                guard let tab = self.fitsTabHost.activeTab, let file = tab.file else {
                    return (nil, "No FITS file is open in the viewer")
                }
                guard file.hdus.indices.contains(index) else {
                    return (nil, "hduIndex \(index) out of range 0…\(file.hdus.count - 1)")
                }
                let hdu = file.hdus[index]
                guard hdu.isImage else {
                    let reader = hdu.isBinaryTable ? ": get_fits_spectrum reads its columns" : ""
                    return (nil, "HDU \(index) is \(hdu.whatItHolds), not an image\(reader)")
                }
                return (tab, nil)
            }
            if let message = validated.error { return message }
            guard let tab = validated.tab else { return "No FITS file is open in the viewer" }
            await tab.selectHDU(index)
            return await MainActor.run {
                // The switch says a read that failed on the tab, not by throwing.
                if let problem = tab.document.state.problem { return problem.message }
                activity.append(.live(
                    kind: "select_hdu",
                    summary: "Selected HDU \(index)",
                    origin: .external(clientID: "select_hdu")))
                return nil
            }
        })
    }

    func makeFITSAutoCutTool() -> FITSAutoCutTool {
        let activity = agentsService.activityStore
        return FITSAutoCutTool(autoCut: { [weak self] in
            guard let self else { return nil }
            let shown = await MainActor.run { () -> (tab: FITSViewerModel, pixels: [Float], version: Int)? in
                guard let tab = self.fitsTabHost.activeTab, !tab.pixels.isEmpty else { return nil }
                return (tab, tab.pixels, tab.pixelsVersion)
            }
            guard let shown else { return nil }
            // Off the main actor: it scans every pixel.
            let cuts = await Task.detached(priority: .userInitiated) { FITSParser.autoCut(pixels: shown.pixels) }.value
            return await MainActor.run {
                // Another tab or HDU by now: these cuts are not its.
                guard self.fitsTabHost.activeTab === shown.tab, shown.tab.pixelsVersion == shown.version else { return nil }
                shown.tab.renderParams.minCut = cuts.min
                shown.tab.renderParams.maxCut = cuts.max
                shown.tab.renderImage()
                activity.append(.live(
                    kind: "fits_auto_cut",
                    summary: "Auto-computed display cuts",
                    origin: .external(clientID: "fits_auto_cut")))
                return FITSAutoCutTool.Cuts(min: Double(cuts.min), max: Double(cuts.max))
            }
        })
    }

    func makeSwitchFITSTabTool() -> SwitchFITSTabTool {
        let activity = agentsService.activityStore
        return SwitchFITSTabTool(apply: { [weak self] index in
            guard let self else { return "App state unavailable" }
            return await MainActor.run {
                let host = self.fitsTabHost
                guard host.tabs.indices.contains(index) else {
                    return host.tabs.isEmpty ? "No FITS tabs are open" : "index \(index) out of range 0…\(host.tabs.count - 1)"
                }
                self.navigateTo(.fitsViewer)
                host.activeTabIndex = index
                activity.append(.live(kind: "switch_fits_tab", summary: "Switched to FITS tab \(index)",
                                      origin: .external(clientID: "switch_fits_tab")))
                return nil
            }
        })
    }

    func makeSetTabSyncTool() -> SetTabSyncTool {
        let activity = agentsService.activityStore
        return SetTabSyncTool(apply: { [weak self] args in
            guard let self else { return .rejected("App state unavailable") }
            return await MainActor.run {
                let host = self.fitsTabHost
                guard host.hasMultipleTabs else {
                    return .rejected("Tab sync needs at least 2 open FITS tabs")
                }
                if let link = args.linkCrosshair { host.setLinkCrosshair(link) }
                if let zoom = args.syncZoom { host.linkedState.linkZoom = zoom }
                activity.append(.live(
                    kind: "set_tab_sync",
                    summary: "Adjusted tab sync (crosshair: \(host.linkedState.linkCrosshair), zoom: \(host.linkedState.linkZoom))",
                    origin: .external(clientID: "set_tab_sync")))
                return .applied(.init(
                    linkCrosshair: host.linkedState.linkCrosshair,
                    syncZoom: host.linkedState.linkZoom,
                    impreciseWCS: host.tabsWithImpreciseWCS.map(\.displayName),
                    fieldsApart: host.fieldsApartFromActive.map(\.displayName)))
            }
        })
    }

    func makeSearchAtCrosshairTool() -> SearchAtCrosshairTool {
        let activity = agentsService.activityStore
        return SearchAtCrosshairTool(run: { [weak self] in
            guard let self else { return .rejected("App state unavailable") }
            return await MainActor.run {
                if let tab = self.fitsTabHost.activeTab, tab.isLoaded, tab.table == nil, tab.wcs == nil {
                    return .rejected("This image has no WCS, so no point of it has a sky position to search at")
                }
                guard let tab = self.fitsTabHost.activeTab,
                      let ra = tab.crosshairRADeg, let dec = tab.crosshairDecDeg else {
                    return .rejected("No crosshair with sky coordinates — place one with fits_goto_coordinate")
                }
                self.dispatch(.searchCoordinates(ra: ra, dec: dec))
                // It fills Search's form; the person, or search_observations, searches (76-F-1).
                activity.append(.live(
                    kind: "search_at_crosshair",
                    summary: String(format: "Search's target set to the crosshair (%.4f°, %+0.4f°)", ra, dec),
                    origin: .external(clientID: "search_at_crosshair")))
                return .applied(raDeg: ra, decDeg: dec)
            }
        })
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import VerbinalKit

/// What Spec Viewer's tools need of the app (plan 55 tier 1.6): its model,
/// the files an assistant may open, the window, and the activity feed.
extension AppState {
    func makeSpecViewerTools() -> [any AITool] {
        [makeOpenSpectrumTool(), makeGetSpecViewTool(), makeSetSpecViewTool(), makeGetSpectrumTool(), makeCloseSpectrumTool(),
         ExportSpectrumTool(), makeListLineListsTool(), makeGetSpecImageTool()] + makeSpecMarkTools() + makeSpecProjectTools()
            + makeComputeEnvTools() + makeAnalysisTools()
    }

    private func specSnapshot() -> SpecViewSnapshot {
        SpecViewSnapshot(specViewer, onScreen: currentMode == .specViewer, marks: specMarks)
    }

    /// The marks' actions, for an assistant: no undo — the person's ⌘Z is theirs.
    var specMarks: SpecMarkActions { SpecMarkActions(marks: marks, viewer: specViewer) }

    func logSpec(_ tool: String, _ summary: String) {
        agentsService.activityStore.append(.live(kind: tool, summary: summary, origin: .external(clientID: tool)))
    }

    func makeOpenSpectrumTool() -> LiveViewTool<SpecViewerTools.OpenArgs, SpecViewSnapshot> {
        let store = researchModel.observationStore
        return SpecViewerTools.open { [weak self] args in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            if let viewer = args.fromViewer { return await self.openSpectrum(fromViewer: viewer, mark: args.mark) }
            if args.mark != nil { return .failure(.invalidArgument("`mark` is a cube's: give fromViewer \"cube\" with it")) }
            let url: URL
            do { url = try await self.specFileURL(args, store: store) } catch let failure as ToolFailureReason {
                return .failure(failure)
            } catch { return .failure(.backendError("\(error)")) }
            await MainActor.run { self.navigateTo(.specViewer) }
            guard let item = await self.specViewer.openItem(url) else {
                let why = await MainActor.run { self.specViewer.document.state.problem?.message }
                return .failure(.invalidArgument(why ?? "\(url.lastPathComponent) holds no spectrum, image or photometry Spec Viewer can read"))
            }
            guard case .spectrum(let source) = item else {
                // An image or photometry (plan 55 2.10): listed beside the spectra.
                return await MainActor.run {
                    self.logSpec("open_spectrum", "Opened \(url.lastPathComponent) in Spec Viewer, as \(item.kind.said.one)")
                    return .success(self.specSnapshot())
                }
            }
            return await MainActor.run {
                if let choice = args.choice {
                    guard let match = Self.choice(choice, in: source) else {
                        return .failure(.invalidArgument("No spectrum “\(choice)” in \(url.lastPathComponent): \(source.choices.map(\.name).joined(separator: ", "))"))
                    }
                    self.specViewer.choose(match, of: source.id)
                }
                self.logSpec("open_spectrum", "Opened \(url.lastPathComponent) in Spec Viewer")
                return .success(self.specSnapshot())
            }
        }
    }

    /// `open_spectrum` from another viewer: the FITS Viewer's table on show,
    /// or the Cube Viewer's probe — what their buttons send.
    private func openSpectrum(fromViewer viewer: String, mark markID: String?) async -> Result<SpecViewSnapshot, ToolFailureReason> {
        if markID != nil, viewer != "cube" { return .failure(.invalidArgument("`mark` is a cube's: fromViewer \"cube\"")) }
        switch viewer {
        case "fits":
            guard let tab = fitsTabHost.activeTab, tab.table?.spectrum != nil, let url = tab.fileURL else {
                return .failure(.notOpen("The FITS Viewer shows no table with a spectrum"))
            }
            await openInSpecViewer(url, choiceID: "hdu\(tab.selectedHDUIndex)").value
            logSpec("open_spectrum", "Opened \(url.lastPathComponent) from the FITS Viewer in Spec Viewer")
        case "cube":
            var mark: Mark?
            if let markID {
                guard let target = cubeViewer.markTarget,
                      let found = cubeMarkEditor.marks(on: target).first(where: { $0.id == markID || $0.id.hasPrefix(markID) }) else {
                    return .failure(.unknownTarget("No mark “\(markID)” on the cube open: list_cube_annotations names them"))
                }
                mark = found
            }
            if let why = await sendCubeSpectrumToSpecViewer(mark: mark) { return .failure(.notOpen(why)) }
            logSpec("open_spectrum", mark == nil ? "Sent the Cube Viewer's spectrum probe to Spec Viewer"
                    : "Sent a cube region's mean spectrum to Spec Viewer")
        default:
            return .failure(.invalidArgument("fromViewer is \"fits\" or \"cube\""))
        }
        return .success(specSnapshot())
    }

    /// The file `args` names, readable here: a local path the app may read,
    /// or a Research record's file.
    private func specFileURL(_ args: SpecViewerTools.OpenArgs, store: ObservationStore) async throws -> URL {
        if args.file != nil, args.downloaded_observation_id == nil {
            throw ToolFailureReason.invalidArgument("`file` names one of a Research record's files: give downloaded_observation_id with it")
        }
        switch (args.path, args.downloaded_observation_id) {
        case (let path?, nil):
            let url = LocalFolderAccessStore.readableURL(for: path, directory: false)
                ?? LocalFolderAccessStore.resolveSandboxPath(URL(fileURLWithPath: LocalFolderAccessStore.expandedPath(path)))
            let shown = LocalFolderAccessStore.userFacingPath(for: url)
            guard FileManager.default.fileExists(atPath: url.path) else { throw ToolFailureReason.unknownTarget("No file at '\(shown)'") }
            guard localFolderAccess.hasAccess(to: url) else {
                throw ToolFailureReason.notReadable("'\(shown)' is outside the app sandbox — ask the person to grant its folder in Storage, or move it to ~/Downloads.")
            }
            return url
        case (nil, let id?):
            let record = try store.recordForTool(id)
            guard let name = args.file else { return try Self.resolveAccessibleFileURL(for: record).url }
            guard let file = record.openableFiles.first(where: { $0.name == name }), let url = record.readableURL(of: file) else {
                let names = record.openableFiles.map(\.name)
                throw ToolFailureReason.unknownTarget("The record keeps no file “\(name)” on this Mac. It has: \(names.isEmpty ? "none" : names.joined(separator: ", ")). download_observation `file` fetches one.")
            }
            return url
        default:
            throw ToolFailureReason.invalidArgument("Give `path`, `downloaded_observation_id` or `fromViewer`, one of them")
        }
    }

    func makeGetSpecViewTool() -> GetSpecViewTool {
        SpecViewerTools.get { [weak self] in
            let state = self
            return await MainActor.run { state?.specSnapshot() ?? SpecViewSnapshot(SpecViewerModel(), onScreen: false) }
        }
    }

    func makeSetSpecViewTool() -> LiveViewTool<SpecViewerTools.SetArgs, SpecViewSnapshot> {
        SpecViewerTools.set { [weak self] args in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            return await MainActor.run {
                if let problem = self.applySpecView(args) { return .failure(.invalidArgument(problem)) }
                if args.reveal == true { self.navigateTo(.specViewer) }
                self.logSpec("set_spec_view", "Changed Spec Viewer's view")
                return .success(self.specSnapshot())
            }
        }
    }

    /// Applies `args` to Spec Viewer; why not, when a value is not one it has.
    private func applySpecView(_ args: SpecViewerTools.SetArgs) -> String? {
        let model = specViewer
        if let text = args.tool {
            guard let tool = SpecViewerModel.PlotTool(rawValue: text) else { return "tool is move, band or line" }
            model.plotTool = tool
        }
        if let text = args.panel {
            guard let panel = SpecViewerModel.DetailPane(rawValue: text) else { return "panel is spectrum or analyses" }
            model.detailPane = panel
        }
        if args.clearMarkFilter == true { model.display.markFilter = SpecMarkFilter() }
        if let f = args.markFilter {
            var filter = SpecMarkFilter()
            filter.text = f.text ?? ""
            guard let kind = SpecMarkFilter.Kind(rawValue: f.kind ?? "all") else { return "markFilter.kind is all, lines, bands or labels" }
            guard let author = SpecMarkFilter.Author(rawValue: f.author ?? "anyone") else { return "markFilter.author is anyone, mine or assistant" }
            filter.kind = kind
            filter.author = author
            model.display.markFilter = filter
        }
        if let key = args.source {
            guard let found = Self.anySource(key, in: model) else {
                return "No source “\(key)” is open: \((model.sources.map(\.title) + model.images.map(\.title) + model.photometry.map(\.title)))"
            }
            model.selectedID = found.id
        }
        guard let source = model.selected else {
            return args.choice == nil && !hasSpecViewChange(args) ? nil : "No spectrum is open in Spec Viewer"
        }
        if let key = args.choice {
            guard let choice = Self.choice(key, in: source) else { return "No spectrum “\(key)”: \(source.choices.map(\.name).joined(separator: ", "))" }
            model.choose(choice, of: source.id)
        }
        if let text = args.spectralUnit {
            if Self.isFile(text) { model.setSpectralUnit(nil) } else {
                guard let unit = SpectralUnit.all.first(where: { $0.label == text }) ?? SpectralUnit.parse(text) else {
                    return "“\(text)” is no spectral unit: one of \(SpectralUnit.all.map(\.label).joined(separator: ", ")), or \"file\""
                }
                model.setSpectralUnit(unit)
            }
        }
        if let text = args.fluxUnit {
            if Self.isFile(text) { model.setFluxUnit(nil) } else {
                let choices = model.fluxUnitChoices
                guard let unit = choices.first(where: { $0.label == text }) ?? FluxUnit.parse(text).flatMap({ parsed in choices.first { $0 == parsed } })
                else { return "“\(text)” is not a unit this flux converts to: \(choices.map(\.label).joined(separator: ", "))" }
                model.setFluxUnit(unit == choices.first ? nil : unit)
            }
        }
        if args.fit == true { model.fit() }
        if let range = args.range {
            guard let r = Self.range(range) else { return "range is [low, high], low below high" }
            model.show(r)
        }
        if args.autoFlux == true { model.display.yRange = nil }
        if let range = args.fluxRange {
            guard let r = Self.range(range) else { return "fluxRange is [low, high], low below high" }
            model.display.yRange = r
        }
        if args.clearBand == true { model.display.band = nil }
        if let band = args.band {
            guard let r = Self.range(band) else { return "band is [low, high], low below high" }
            model.display.band = r
        }
        if let show = args.showUncertainty { model.display.showUncertainty = show }
        switch args.zoom {
        case nil: break
        case "in": model.zoomIn()
        case "out": model.zoomOut()
        default: return "zoom is in or out"
        }
        if let lists = args.lineLists {
            let unknown = lists.filter { SpectralLineLists.list(id: $0) == nil }
            guard unknown.isEmpty else {
                return "No line list \(unknown.joined(separator: ", ")): \(SpectralLineLists.all.map(\.id).joined(separator: ", "))"
            }
            model.display.lineLists = lists
        }
        if let z = args.redshift {
            guard z.isFinite, (-0.5...15).contains(z) else { return "redshift is from -0.5 to 15" }
            model.display.redshift = z
        }
        switch args.lineMedium {
        case nil: break
        case "air": model.display.lineMedium = .air
        case "vacuum": model.display.lineMedium = .vacuum
        case "file": model.display.lineMedium = nil
        default: return "lineMedium is air, vacuum or file"
        }
        if let step = args.stepMark {
            guard step == "next" || step == "previous" else { return "stepMark is next or previous" }
            guard specMarks.step(forward: step == "next") != nil else {
                return model.display.markFilter.isActive ? "No mark on \(source.title) matches the filter" : "\(source.title) has no marks"
            }
        }
        return nil
    }

    func makeListLineListsTool() -> ListLineListsTool {
        ListLineListsTool { [weak self] in
            let state = self
            return await MainActor.run { state?.specViewer.display.lineLists ?? [] }
        }
    }

    private func hasSpecViewChange(_ a: SpecViewerTools.SetArgs) -> Bool {
        [a.spectralUnit, a.fluxUnit, a.zoom, a.stepMark].contains { $0 != nil } || [a.range, a.fluxRange, a.band].contains { $0 != nil }
            || [a.fit, a.autoFlux, a.clearBand, a.showUncertainty].contains { $0 != nil }
    }

    func makeGetSpectrumTool() -> GetSpectrumTool {
        GetSpectrumTool { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            return try await MainActor.run {
                let model = self.specViewer
                guard let source = args.source.map({ Self.source($0, in: model) }) ?? model.selected else {
                    throw ToolFailureReason.notOpen(args.source.map { "No source “\($0)” is open" } ?? "No spectrum is open in Spec Viewer")
                }
                guard var spectrum = source.spectrum else { throw ToolFailureReason.notOpen("\(source.title) holds no spectrum") }
                if args.units != "file", source.id == model.selected?.id, let plot = model.plot, plot.sourceID == source.id {
                    spectrum = plot.spectrum
                }
                let range = try args.range.map { values -> ClosedRange<Double> in
                    guard let r = Self.range(values) else { throw ToolFailureReason.invalidArgument("range is [low, high], low below high") }
                    return r
                }
                let maxPoints = min(5000, max(1, args.maxPoints ?? 500))
                let bins = spectrum.binned(maxPoints: maxPoints, over: range)
                let points = bins.joined().reduce(0) { $0 + $1.points }
                return .init(source: source.id.uuidString, title: source.title, spectralUnit: spectrum.spectralUnit.label,
                             fluxUnit: spectrum.fluxUnit.label, points: points, segments: bins,
                             binned: bins.joined().contains { $0.points > 1 })
            }
        }
    }

    func makeCloseSpectrumTool() -> LiveViewTool<SpecViewerTools.SourceArgs, SpecViewSnapshot> {
        SpecViewerTools.close { [weak self] args in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            return await MainActor.run {
                let model = self.specViewer
                let selected = (model.selectedImage?.id ?? model.selectedPhotometry?.id ?? model.selected?.id).map { id in
                    (id: id, title: model.selectedImage?.title ?? model.selectedPhotometry?.title ?? model.selected?.title ?? "")
                }
                guard let source = args.source.map({ Self.anySource($0, in: model) }) ?? selected else {
                    return .failure(.notOpen(args.source.map { "No source “\($0)” is open" } ?? "Nothing is open in Spec Viewer"))
                }
                model.close(source.id)
                self.logSpec("close_spectrum", "Closed \(source.title) in Spec Viewer")
                return .success(self.specSnapshot())
            }
        }
    }

    // MARK: - Naming things

    static func source(_ key: String, in model: SpecViewerModel) -> SpecSource? {
        let k = key.trimmingCharacters(in: .whitespaces)
        if let index = Int(k), model.sources.indices.contains(index) { return model.sources[index] }
        return model.sources.first { $0.id.uuidString.lowercased().hasPrefix(k.lowercased()) && k.count >= 4 }
            ?? model.sources.first { $0.title.caseInsensitiveCompare(k) == .orderedSame }
            ?? model.sources.first { $0.url.lastPathComponent.caseInsensitiveCompare(k) == .orderedSame }
    }

    /// A source of any kind (plan 55 2.10) by id, title or file name — a
    /// spectrum also by its index — as `source` names spectra.
    static func anySource(_ key: String, in model: SpecViewerModel) -> (id: UUID, title: String)? {
        if let spectrum = source(key, in: model) { return (spectrum.id, spectrum.title) }
        let k = key.trimmingCharacters(in: .whitespaces)
        let others: [(id: UUID, title: String, file: String)] = model.images.map { ($0.id, $0.title, $0.url.lastPathComponent) }
            + model.photometry.map { ($0.id, $0.title, $0.url.lastPathComponent) }
        let found = others.first { $0.id.uuidString.lowercased().hasPrefix(k.lowercased()) && k.count >= 4 }
            ?? others.first { $0.title.caseInsensitiveCompare(k) == .orderedSame }
            ?? others.first { $0.file.caseInsensitiveCompare(k) == .orderedSame }
        return found.map { ($0.id, $0.title) }
    }

    private static func choice(_ key: String, in source: SpecSource) -> String? {
        source.choices.first { $0.id == key }?.id
            ?? source.choices.first { $0.name.caseInsensitiveCompare(key) == .orderedSame }?.id
    }

    private static func isFile(_ text: String) -> Bool { ["file", "own", "as the file"].contains(text.lowercased()) }

    private static func range(_ values: [Double]) -> ClosedRange<Double>? {
        guard values.count == 2, values.allSatisfy(\.isFinite), values[0] < values[1] else { return nil }
        return values[0]...values[1]
    }
}

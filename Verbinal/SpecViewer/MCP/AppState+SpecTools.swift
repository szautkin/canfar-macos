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
         makeSetSpectrumFactsTool(),
         ExportSpectrumTool(), makeListLineListsTool(), makeGetSpecImageTool()] + makeSpecMarkTools() + makeSpecProjectTools()
            + makeProjectMemberTools()
            + makeComputeEnvTools() + makeAnalysisTools() + makeAnalysisViewTools()
    }

    func specSnapshot() -> SpecViewSnapshot { snapshot(of: specScreen) }

    /// What `screen` shows, as its view tool answers (plan 69: one answer for
    /// both screens) — its panes when it has them.
    func snapshot(of screen: WorkspaceScreen) -> SpecViewSnapshot {
        SpecViewSnapshot(screen.workspace, onScreen: currentMode == screen.mode, marks: marks(of: screen),
                         panel: screen.tile?.detailPane, analysesPart: screen.tile == nil ? nil : analyses.inspector.part)
    }

    /// The marks' actions, for an assistant: no undo — the person's ⌘Z is theirs.
    var specMarks: SpecMarkActions { marks(of: specScreen) }

    func marks(of screen: WorkspaceScreen) -> SpecMarkActions { SpecMarkActions(marks: marks, viewer: screen.workspace) }

    func logSpec(_ tool: String, _ summary: String) {
        agentsService.activityStore.append(.live(kind: tool, summary: summary, origin: .external(clientID: tool)))
    }

    func makeOpenSpectrumTool() -> LiveViewTool<SpecViewerTools.OpenArgs, SpecViewSnapshot> {
        let store = researchModel.observationStore
        return SpecViewerTools.open { [weak self] args in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            if let viewer = args.fromViewer { return await self.openSpectrum(fromViewer: viewer, mark: args.mark, add: args.addToProject) }
            if args.mark != nil { return .failure(.invalidArgument("`mark` is a cube's: give fromViewer \"cube\" with it")) }
            let url: URL
            do {
                if let run = args.run {
                    url = try await self.productFile(run: run, product: args.product)
                } else {
                    url = try await self.specFileURL(path: args.path, record: args.downloaded_observation_id, file: args.file, store: store)
                }
            } catch let failure as ToolFailureReason {
                return .failure(failure)
            } catch { return .failure(.backendError("\(error)")) }
            let said: SourceFacts
            do throws(SourceFacts.Problem) { said = try SourceFacts().changing(args.facts.changes) } catch {
                return .failure(.invalidArgument(error.english))
            }
            await MainActor.run { self.navigateTo(.specViewer) }
            if let refused = await self.readRefusal(url, said: said) { return .failure(refused) }
            guard let item = await self.specViewer.openItem(url, said: said, by: .assistant) else {
                let why = await MainActor.run { self.specViewer.document.state.problem?.message }
                return .failure(.invalidArgument(why ?? "\(url.lastPathComponent) holds no spectrum, image or photometry Spec Viewer can read"))
            }
            // A file open already keeps its facts until said: say them now. One said of the wrong kind is refused, it open.
            if !args.facts.isEmpty, let problem = await MainActor.run(body: { self.sayFacts(args.facts, of: item.id) }) {
                return .failure(problem)
            }
            if case .spectrum(let source) = item, let choice = args.choice {
                let unknown: ToolFailureReason? = await MainActor.run {
                    guard let match = Self.choice(choice, in: source) else {
                        return .invalidArgument("No spectrum “\(choice)” in \(url.lastPathComponent): \(source.choices.map(\.name).joined(separator: ", "))")
                    }
                    self.specViewer.choose(match, of: source.id)
                    return nil
                }
                if let unknown { return .failure(unknown) }
            }
            // Into Remote Analysis's project too — the file, what was said of it, the spectrum chosen — as Spec
            // Viewer's Add to Project (plan 69); one in it already stays.
            if args.addToProject == true, let file = await MainActor.run(body: { self.specViewer.sourceFile(item.id) }),
               await MainActor.run(body: { !self.projectSession.workspace.isOpen(url) }) {
                do throws(AddToProjectRefusal) {
                    let added = try await self.addToProject(file, by: .assistant)
                    await MainActor.run { self.saidAdded(added.id, url.lastPathComponent) }
                } catch {
                    return .failure(.invalidArgument(error.message))
                }
            }
            return await MainActor.run {
                // An image or photometry (plan 55 2.10): listed beside the spectra.
                if case .spectrum = item {
                    self.logSpec("open_spectrum", "Opened \(url.lastPathComponent) in Spec Viewer")
                } else {
                    self.logSpec("open_spectrum", "Opened \(url.lastPathComponent) in Spec Viewer, as \(item.kind.said.one)")
                }
                return .success(self.specSnapshot())
            }
        }
    }

    /// Why `url` would not open, as a tool says it — with the fact that
    /// would open it, when there is one — or nil when it would.
    /// `model`: the workspace it would open in — Spec Viewer's, or Remote Analysis's for a project.
    func readRefusal(_ url: URL, said: SourceFacts, in model: SpecViewerModel? = nil) async -> ToolFailureReason? {
        let model = model ?? specViewer
        guard await MainActor.run(body: { !model.sources.contains { $0.url == url } && !model.photometry.contains { $0.url == url } }),
              case .failure(let refused) = await SpecViewerModel.readItem(url, said: said) else { return nil }
        guard refused.remedy?.magnitudes == .ab else { return nil }
        // Its way out first: a tool's message is clipped at 200 characters.
        return .invalidArgument("\(url.lastPathComponent)'s magnitudes do not say their system: call open_spectrum again with magnitudes \"AB\" if the person says they are AB. Vega magnitudes are not taken.")
    }

    /// The bar says an assistant added `id` to the project open.
    func saidAdded(_ id: UUID, _ name: String) {
        guard projectSession.projects.open != nil else { return }
        projectSession.assistantNote = .init(what: .added(id), name: name)
    }

    /// `open_spectrum` from another viewer: the FITS Viewer's table on show,
    /// or the Cube Viewer's probe — what their buttons send.
    private func openSpectrum(fromViewer viewer: String, mark markID: String?, add: Bool?) async -> Result<SpecViewSnapshot, ToolFailureReason> {
        if markID != nil, viewer != "cube" { return .failure(.invalidArgument("`mark` is a cube's: fromViewer \"cube\"")) }
        let before = Set(specViewer.sources.map(\.id))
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
        // Into Remote Analysis's project too, as Spec Viewer's Add to Project (plan 69): the file and the spectrum sent.
        if add == true, let sent = specViewer.selected, let file = specViewer.sourceFile(sent.id), !before.contains(sent.id) {
            do throws(AddToProjectRefusal) {
                let added = try await addToProject(file, by: .assistant)
                saidAdded(added.id, sent.title)
            } catch {
                return .failure(.invalidArgument(error.message))
            }
        }
        return .success(specSnapshot())
    }

    /// Run `id`'s product that is a spectrum, as a file here (plan 66 piece
    /// 0): `product` by its name or its file's, else its one spectrum product.
    func productFile(run id: String, product: String?) async throws -> URL {
        guard let open = projectSession.projects.open else {
            throw ToolFailureReason.notOpen("No project is open: a run's products are its project's (open_project)")
        }
        guard let run = await projectSession.projects.run(id: id) else {
            throw ToolFailureReason.invalidArgument("No run \(id) in “\(open.project.title)”: list_analysis_runs lists them")
        }
        let products = run.envelope.products.sorted { $0.key < $1.key }
        let spectra = products.filter { !productSpectra($0.key, of: run).isEmpty }
        let named = product.map { wanted in products.first { $0.key == wanted || ($0.value as NSString).lastPathComponent == wanted } }
        guard let chosen = named ?? (spectra.count == 1 ? spectra.first : nil) else {
            let all = products.map { "\($0.key) (\(($0.value as NSString).lastPathComponent))" }.joined(separator: ", ")
            throw ToolFailureReason.invalidArgument(products.isEmpty ? "Run \(id) kept no product"
                : "Run \(id)'s products: \(all) — `product` names the one to open")
        }
        guard !productSpectra(chosen.key, of: run).isEmpty else {
            throw ToolFailureReason.invalidArgument("\((chosen.value as NSString).lastPathComponent) holds no spectrum: a table of values (get_analysis_run gives them)")
        }
        do { return try await productFile(chosen.value, of: run) } catch { throw ToolFailureReason.invalidArgument(Problem(error).message) }
    }

    /// The file named, readable here: a local path the app may read, or a
    /// Research record's file — its main one, or `file` by name.
    func specFileURL(path: String?, record id: String?, file: String?, store: ObservationStore) async throws -> URL {
        if file != nil, id == nil {
            throw ToolFailureReason.invalidArgument(Self.fileNeedsRecord)
        }
        switch (path, id) {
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
            guard let name = file else {
                // The FITS tools' rule (plan 61 T4): seen live, this said observationNotFound instead.
                try Self.requireMainFile(record)
                return try Self.resolveAccessibleFileURL(for: record).url
            }
            guard let file = record.openableFiles.first(where: { $0.name == name }), let url = record.readableURL(of: file) else {
                throw ToolFailureReason.unknownTarget(Self.noSuchFile(name, in: record))
            }
            return url
        default:
            throw ToolFailureReason.invalidArgument("Give `path`, `downloaded_observation_id` or `fromViewer`, one of them")
        }
    }

    func makeGetSpecViewTool() -> GetSpecViewTool { makeGetView(GetSpecViewTool.specDefinition) { $0.specScreen } }

    func makeSetSpecViewTool() -> LiveViewTool<SpecViewerTools.SetArgs, SpecViewSnapshot> {
        makeSetView(SpecViewerTools.setDefinition) { $0.specScreen }
    }

    /// A view tool of `screen`'s: what it shows (plan 69: twins, one implementation).
    func makeGetView(_ definition: AIToolDefinition, _ screen: @escaping @MainActor (AppState) -> WorkspaceScreen) -> GetSpecViewTool {
        GetSpecViewTool(definition: definition) { [weak self] in
            let state = self
            return await MainActor.run { state.map { $0.snapshot(of: screen($0)) } ?? SpecViewSnapshot(SpecViewerModel(), onScreen: false) }
        }
    }

    /// A view tool of `screen`'s: it steers it as the person does.
    func makeSetView(_ definition: AIToolDefinition, _ screen: @escaping @MainActor (AppState) -> WorkspaceScreen)
        -> LiveViewTool<SpecViewerTools.SetArgs, SpecViewSnapshot> {
        LiveViewTool(definition: definition) { [weak self] args in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            let (problem, steered): (String?, WorkspaceScreen) = await MainActor.run {
                let steered = screen(self)
                if let problem = self.applyView(args, on: steered) { return (problem, steered) }
                if args.reveal == true { self.navigateTo(steered.mode) }
                self.logSpec(definition.name, "Changed \(steered.name)'s view")
                return (nil, steered)
            }
            if let problem { return .failure(.invalidArgument(problem)) }
            // Answered once what it changed is drawn: a picture taken straight after shows it (live, 2026-11-14).
            await steered.workspace.plotDrawn()
            return await MainActor.run { .success(self.snapshot(of: steered)) }
        }
    }

    /// Applies `args` to `screen`, all or nothing (plan 59 3.6, Q8): every
    /// argument is checked against the state it would meet — the source it
    /// selects, that source's units — and only then does anything change, one
    /// argument group after another. Why not, when a value is not one it has.
    private func applyView(_ args: SpecViewerTools.SetArgs, on screen: WorkspaceScreen) -> String? {
        let model = screen.workspace
        let tile = screen.tile
        var changes: [@MainActor () -> Void] = []

        if let text = args.tool {
            guard let tool = SpecPlotTool(rawValue: text) else { return "tool is move, band or line" }
            changes.append { model.plotTool = tool }
        }
        // The side pane and the Analyses part are Remote Analysis's (plan 69): Spec Viewer has neither.
        if args.panel != nil || args.analysesPart != nil, tile == nil {
            return "panel and analysesPart are Remote Analysis's: set_analysis_view steers them"
        }
        if let text = args.panel, let tile {
            guard let panel = RemoteAnalysisModel.DetailPane(rawValue: text) else { return "panel is spectrum, analyses or project" }
            if panel == .project, projectSession.projects.open == nil { return "No project is open: the project panel shows the one open" }
            changes.append { tile.detailPane = panel }
        }
        if let text = args.analysesPart {
            guard let part = AnalysisInspectorModel.Part(rawValue: text) else { return "analysesPart is analysis, result or runs" }
            let inspector = analyses.inspector
            changes.append { inspector.part = part }
        }
        if args.clearMarkFilter == true { changes.append { model.display.markFilter = SpecMarkFilter() } }
        if let f = args.markFilter {
            var filter = SpecMarkFilter()
            filter.text = f.text ?? ""
            guard let kind = SpecMarkFilter.Kind(rawValue: f.kind ?? "all") else { return "markFilter.kind is all, lines, bands or labels" }
            guard let author = SpecMarkFilter.Author(rawValue: f.author ?? "anyone") else { return "markFilter.author is anyone, mine or assistant" }
            filter.kind = kind
            filter.author = author
            changes.append { model.display.markFilter = filter }
        }
        // The source the rest meets: the one named, else the one selected.
        var target = model.selected
        if let key = args.source {
            let found: (id: UUID, title: String, kind: SourceKind)
            do throws(ToolFailureReason) { found = try model.source(named: key) } catch { return error.message }
            target = model.sources.first { $0.id == found.id }
            changes.append { model.selectedID = found.id }
        }
        guard let source = target else {
            guard args.choice == nil, !hasSpecViewChange(args) else { return "No spectrum is open in Spec Viewer" }
            changes.forEach { $0() }
            return nil
        }
        if let key = args.choice {
            guard let choice = Self.choice(key, in: source) else { return "No spectrum “\(key)”: \(source.choices.map(\.name).joined(separator: ", "))" }
            changes.append { model.choose(choice, of: source.id) }
        }
        if let text = args.spectralUnit {
            if Self.isFile(text) { changes.append { model.setSpectralUnit(nil) } } else if let velocity = Self.velocityWords(text) {
                // A velocity axis, by its words (plan 64): of those the spectrum offers.
                // As the menu offers them for the source shown, a marked line's too; another's from its file.
                let offered = source.id == model.selected?.id ? model.velocityChoices
                    : source.spectrum.map { SpectralUnit.velocityChoices(for: $0) } ?? []
                guard let unit = offered.first(where: { velocity.matches($0) }) else {
                    return offered.isEmpty ? "\(source.title) offers no velocity axis: its file names no rest, or its wavelengths are in air"
                        : "No velocity axis “\(text)”: \(offered.map(SpecViewSnapshot.velocityName).joined(separator: ", "))"
                }
                changes.append { model.setSpectralUnit(unit) }
            } else {
                guard let unit = SpectralUnit.all.first(where: { $0.label == text }) ?? SpectralUnit.parse(text) else {
                    return "“\(text)” is no spectral unit: one of \(SpectralUnit.all.map(\.label).joined(separator: ", ")), a velocity axis (get_spec_view's velocityAxes), or \"file\""
                }
                changes.append { model.setSpectralUnit(unit) }
            }
        }
        // A velocity axis from a line mark (plan 65), where the unit is set: a range in the
        // same call is on it (seen live: it was taken in nm). The marks are known once the
        // source is; one not found puts everything back, below.
        var velocityRefused: String?
        if let key = args.velocityFrom {
            guard args.spectralUnit == nil else { return "velocityFrom and spectralUnit each choose the axis: give one" }
            changes.append { [screenMarks = marks(of: screen)] in
                let lines = screenMarks.list.all.filter { $0.kind == .line }
                let wanted = key.trimmingCharacters(in: .whitespaces)
                if let mark = lines.first(where: { $0.id == wanted }) ?? lines.first(where: { $0.text.caseInsensitiveCompare(wanted) == .orderedSame }),
                   model.useVelocity(from: mark) { return }
                let names = lines.map { $0.text.isEmpty ? $0.id : "\($0.text) (\($0.id))" }
                velocityRefused = names.isEmpty ? "\(source.title) has no line mark: mark the line first (annotate_spectrum)"
                    : "No line mark “\(key)” on \(source.title): \(names.joined(separator: ", "))"
            }
        }
        if let text = args.fluxUnit {
            if Self.isFile(text) { changes.append { model.setFluxUnit(nil) } } else {
                let choices = SpecDisplay.fluxUnitChoices(of: source.spectrum)
                guard let unit = choices.first(where: { $0.label == text }) ?? FluxUnit.parse(text).flatMap({ parsed in choices.first { $0 == parsed } })
                else { return "“\(text)” is not a unit this flux converts to: \(choices.map(\.label).joined(separator: ", "))" }
                changes.append { model.setFluxUnit(unit == choices.first ? nil : unit) }
            }
        }
        if args.fit == true { changes.append { model.fit() } }
        if let range = args.range {
            guard let r = Self.range(range) else { return "range is [low, high], low below high" }
            changes.append { model.show(r) }
        }
        if args.autoFlux == true { changes.append { model.display.yRange = nil } }
        if let range = args.fluxRange {
            guard let r = Self.range(range) else { return "fluxRange is [low, high], low below high" }
            changes.append { model.display.yRange = r }
        }
        if args.clearBand == true { changes.append { model.display.band = nil } }
        if let band = args.band {
            guard let r = Self.range(band) else { return "band is [low, high], low below high" }
            changes.append { model.display.band = r }
        }
        if let show = args.showUncertainty { changes.append { model.display.showUncertainty = show } }
        if let id = args.smooth {
            guard let smoothing = SpectrumSmoothing(id: id) else {
                return "smooth is one of \(SpectrumSmoothing.offered.map(\.id).joined(separator: ", "))"
            }
            changes.append { model.setSmoothing(smoothing) }
        }
        switch args.zoom {
        case nil: break
        case "in": changes.append { model.zoomIn() }
        case "out": changes.append { model.zoomOut() }
        default: return "zoom is in or out"
        }
        if let lists = args.lineLists {
            let unknown = lists.filter { SpectralLineLists.list(id: $0) == nil }
            guard unknown.isEmpty else {
                return "No line list \(unknown.joined(separator: ", ")): \(SpectralLineLists.all.map(\.id).joined(separator: ", "))"
            }
            changes.append { model.display.lineLists = lists }
        }
        if let z = args.redshift {
            guard z.isFinite, (-0.5...15).contains(z) else { return "redshift is from -0.5 to 15" }
            changes.append { model.display.redshift = z }
        }
        switch args.lineMedium {
        case nil: break
        case "air": changes.append { model.display.lineMedium = .air }
        case "vacuum": changes.append { model.display.lineMedium = .vacuum }
        case "file": changes.append { model.display.lineMedium = nil }
        default: return "lineMedium is air, vacuum or file"
        }
        if let step = args.stepMark, step != "next", step != "previous" { return "stepMark is next or previous" }

        // Every argument holds: apply them, in order. A mark to step to is only
        // known once the source and the filter are what they will be; none, and
        // all is put back as it was.
        let before = (selected: model.selectedID, display: model.display, tool: model.plotTool, pane: tile?.detailPane,
                      chosen: source.chosen, part: analyses.inspector.part)
        changes.forEach { $0() }
        func putBack() {
            model.selectedID = before.selected
            model.choose(before.chosen, of: source.id)
            model.display = before.display
            model.plotTool = before.tool
            if let pane = before.pane { tile?.detailPane = pane }
            analyses.inspector.part = before.part
            model.refreshPlot()
        }
        if let refused = velocityRefused {
            putBack()
            return refused
        }
        if let step = args.stepMark, marks(of: screen).step(forward: step == "next") == nil {
            putBack()
            return model.display.markFilter.isActive || args.markFilter != nil ? "No mark on \(source.title) matches the filter" : "\(source.title) has no marks"
        }
        return nil
    }

    func makeListLineListsTool() -> ListLineListsTool {
        ListLineListsTool { [weak self] in
            let state = self
            return await MainActor.run { state?.specViewer.display.lineLists ?? [] }
        }
    }

    /// A velocity axis named by its words — "km/s radio LSRK", or a velocity
    /// unit's id — what each word asks of it; nil for any other unit.
    struct VelocityWords {
        let id: String?
        let words: Set<String>

        func matches(_ unit: SpectralUnit) -> Bool {
            guard let v = unit.velocity else { return false }
            if let id { return unit.id == id }
            let known: Set<String> = [v.convention.rawValue, v.frame.lowercased()]
            return words.isSubset(of: known)
        }
    }

    static func velocityWords(_ text: String) -> VelocityWords? {
        if SpectralUnit.unit(withID: text)?.velocity != nil { return VelocityWords(id: text, words: []) }
        let lower = text.lowercased()
        guard lower.contains("km/s") || lower.contains("velocity") else { return nil }
        let words = lower.split(whereSeparator: { " ,;·—-".contains($0) }).map(String.init)
            .filter { !["km/s", "velocity", "in", "the"].contains($0) }
        return VelocityWords(id: nil, words: Set(words))
    }

    private func hasSpecViewChange(_ a: SpecViewerTools.SetArgs) -> Bool {
        [a.spectralUnit, a.fluxUnit, a.zoom, a.stepMark, a.velocityFrom, a.smooth].contains { $0 != nil } || [a.range, a.fluxRange, a.band].contains { $0 != nil }
            || [a.fit, a.autoFlux, a.clearBand, a.showUncertainty].contains { $0 != nil }
    }

    func makeGetSpectrumTool() -> GetSpectrumTool {
        GetSpectrumTool { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            return try await MainActor.run {
                let model = self.specViewer
                guard let source = try args.source.map({ key throws(ToolFailureReason) in try model.spectrum(named: key) }) ?? model.selected else {
                    throw ToolFailureReason.notOpen("No spectrum is open in Spec Viewer")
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
                let binned = spectrum.binned(maxPoints: maxPoints, over: range)
                let bins = binned.segments
                let points = bins.joined().reduce(0) { $0 + $1.points }
                return .init(source: source.id.uuidString, title: source.title, spectralUnit: spectrum.spectralUnit.label,
                             fluxUnit: spectrum.fluxUnit.label, points: points, segments: bins,
                             binned: bins.joined().contains { $0.points > 1 }, merged: binned.merged)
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
                var named: (id: UUID, title: String)?
                if let key = args.source {
                    do throws(ToolFailureReason) {
                        let found = try model.source(named: key)
                        named = (found.id, found.title)
                    } catch {
                        return .failure(error)
                    }
                }
                guard let source = named ?? selected else { return .failure(.notOpen("Nothing is open in Spec Viewer")) }
                model.close(source.id)
                self.logSpec("close_spectrum", "Closed \(source.title) in Spec Viewer")
                return .success(self.specSnapshot())
            }
        }
    }

    // MARK: - Naming things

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

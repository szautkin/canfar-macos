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
         ExportSpectrumTool(), makeListLineListsTool(), makeGetSpecImageTool()] + makeSpecMarkTools()
    }

    func specSnapshot() -> SpecViewSnapshot { snapshot(of: specScreen) }

    /// What `screen` shows, as its view tool answers (plan 69: one answer for
    /// both screens; a screen's own parts its twin lays beside it).
    func snapshot(of screen: WorkspaceScreen) -> SpecViewSnapshot {
        SpecViewSnapshot(screen.workspace, onScreen: currentMode == screen.mode, marks: marks(of: screen),
                         nothingOpen: screen.nothingOpen)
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
            if let viewer = args.fromViewer { return await self.openSpectrum(fromViewer: viewer, mark: args.mark) }
            if args.mark != nil { return .failure(.invalidArgument("`mark` is a cube's: give fromViewer \"cube\" with it")) }
            let url: URL
            do {
                url = try await self.specFileURL(path: args.path, record: args.downloaded_observation_id, file: args.file, store: store)
            } catch let failure as ToolFailureReason {
                return .failure(failure)
            } catch { return .failure(.backendError(errorWords(error))) }
            let said: SourceFacts
            do throws(SourceFacts.Problem) { said = try SourceFacts().changing(args.facts.changes) } catch {
                return .failure(.invalidArgument(error.english))
            }
            guard let item = await self.specViewer.openItem(url, said: said, by: .assistant) else {
                return .failure(await MainActor.run { self.openRefusal(url) })
            }
            // Only once it opened: a refusal leaves the person where they are.
            await MainActor.run { self.navigateTo(.specViewer) }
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
        guard await MainActor.run(body: { model.item(at: url) == nil }),
              case .failure(let refused) = await SpecViewerModel.readItem(url, said: said) else { return nil }
        guard refused.remedy?.magnitudes == .ab else { return nil }
        return Self.magnitudesUnsaid(url)
    }

    /// Why `url` just did not open in Spec Viewer, as `open_spectrum` says it.
    private func openRefusal(_ url: URL) -> ToolFailureReason {
        if let remedy = specViewer.openRemedy, remedy.url == url, remedy.facts.magnitudes == .ab { return Self.magnitudesUnsaid(url) }
        return .invalidArgument(specViewer.document.state.problem?.message
            ?? "\(url.lastPathComponent) holds no spectrum, image or photometry Spec Viewer can read")
    }

    private static func magnitudesUnsaid(_ url: URL) -> ToolFailureReason {
        // Its way out first: a tool's message is clipped at 200 characters.
        .invalidArgument("\(url.lastPathComponent)'s magnitudes do not say their system: call open_spectrum with magnitudes \"AB\" if the person says they are AB. Vega magnitudes are not taken.")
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
                      let found = cubeMarkEditor.marks(on: target).first(where: { $0.id == markID }) else {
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
                if let stored = FileOrigins.storagePath(FileOrigins.shared.identity(of: url)) {
                    throw ToolFailureReason.notReadable("open_vospace_file with path “\(stored)” and viewer \"spec\" opens this file in Spec Viewer: '\(shown)' is Verbinal's copy of it from the person's storage")
                }
                throw ToolFailureReason.notReadable("'\(shown)' is outside the app sandbox — ask the person to grant its folder in Storage, or move it to ~/Downloads.")
            }
            return url
        case (nil, let id?):
            // The FITS tools' rule (plan 61 T4): seen live, this said observationNotFound instead.
            return try Self.recordFileURL(store.recordForTool(id), file: file)
        default:
            throw ToolFailureReason.invalidArgument("Give `path`, `downloaded_observation_id` or `fromViewer`, one of them")
        }
    }

    func makeGetSpecViewTool() -> GetViewTool<SpecViewSnapshot> {
        makeGetView(SpecViewerTools.getDefinition) { $0.snapshot(of: $0.specScreen) }
    }

    func makeSetSpecViewTool() -> LiveViewTool<SpecViewerTools.SetArgs, SpecViewSnapshot> {
        makeSetView(SpecViewerTools.setDefinition, { $0.specScreen }, view: { $0 }, answer: { $0.snapshot(of: $1) })
    }

    /// A view tool of a screen's: what it shows, `answer` (plan 69: twins, one implementation).
    func makeGetView<Answer: Encodable & Sendable>(_ definition: AIToolDefinition,
                                                   _ answer: @escaping @MainActor (AppState) -> Answer) -> GetViewTool<Answer> {
        GetViewTool(definition: definition) { [weak self] in
            let state = self
            guard let answered = await MainActor.run(body: { state.map(answer) }) else {
                throw ToolFailureReason.backendError("App state unavailable")
            }
            return answered
        }
    }

    /// A view tool of `screen`'s: it steers it as the person does (plan 69: twins, one
    /// implementation). `view`: what of its arguments the workspace takes; `more`: what
    /// its screen has beyond the workspace, checked before anything changes — why not, or
    /// nil; `answer`: what it answers. (An argument its schema does not have the router refuses, first.)
    func makeSetView<Args: Decodable & Sendable, Answer: Encodable & Sendable>(
        _ definition: AIToolDefinition, _ screen: @escaping @MainActor (AppState) -> WorkspaceScreen,
        view: @escaping @Sendable (Args) -> SpecViewerTools.SetArgs,
        more: @escaping @MainActor (AppState, Args, inout ScreenChange) -> String? = { _, _, _ in nil },
        answer: @escaping @MainActor (AppState, WorkspaceScreen) -> Answer
    ) -> LiveViewTool<Args, Answer> {
        LiveViewTool(definition: definition) { [weak self] called in
            guard let self else { return .failure(.backendError("App state unavailable")) }
            let args = view(called)
            let (problem, steered): (ToolFailureReason?, WorkspaceScreen) = await MainActor.run {
                let steered = screen(self)
                var extra = ScreenChange()
                if let problem = more(self, called, &extra) { return (.invalidArgument(problem), steered) }
                if let problem = self.applyView(args, on: steered, more: extra) { return (problem, steered) }
                if args.reveal == true { self.navigateTo(steered.mode) }
                self.logSpec(definition.name, "Changed \(steered.name)'s view")
                return (nil, steered)
            }
            if let problem { return .failure(problem) }
            // Answered once what it changed is drawn: a picture taken straight after shows it (live, 2026-11-14).
            await steered.workspace.plotDrawn()
            return await MainActor.run { .success(answer(self, steered)) }
        }
    }

    func makeListLineListsTool() -> ListLineListsTool {
        ListLineListsTool { [weak self] in
            let state = self
            return await MainActor.run { state?.specViewer.display.lineLists ?? [] }
        }
    }

    func makeGetSpectrumTool() -> GetSpectrumTool { makeGetSpectrum(GetSpectrumTool.specDefinition) { $0.specScreen } }

    /// A source's values, of `screen`'s workspace (plan 69: twins, one implementation).
    func makeGetSpectrum(_ definition: AIToolDefinition, _ screen: @escaping @MainActor (AppState) -> WorkspaceScreen) -> GetSpectrumTool {
        GetSpectrumTool(definition: definition) { [weak self] args in
            guard let self else { throw ToolFailureReason.backendError("App state unavailable") }
            let (source, spectrum): (SpecSource, Spectrum1D) = try await MainActor.run {
                let read = screen(self)
                let model = read.workspace
                guard let source = try args.source.map({ key throws(ToolFailureReason) in try model.spectrum(named: key) }) ?? model.selected else {
                    throw ToolFailureReason.notOpen(read.nothingOpen)
                }
                guard var spectrum = source.spectrum else { throw ToolFailureReason.notOpen("\(source.title) holds no spectrum") }
                if args.units != "file", source.id == model.selected?.id, let plot = model.plot, plot.sourceID == source.id {
                    spectrum = plot.spectrum
                }
                return (source, spectrum)
            }
            let range = try args.range.map { values -> ClosedRange<Double> in
                guard let r = Self.range(values) else { throw ToolFailureReason.invalidArgument("range is [low, high], low below high") }
                return r
            }
            // Off the main actor: binning an echelle's samples would hold the screen.
            let maxPoints = min(5000, max(1, args.maxPoints ?? 500))
            let binned = spectrum.binned(maxPoints: maxPoints, over: range)
            let bins = binned.segments
            let points = bins.joined().reduce(0) { $0 + $1.points }
            return .init(source: source.id.uuidString, title: source.title, spectralUnit: spectrum.spectralUnit.label,
                         fluxUnit: spectrum.fluxUnit.label, points: points, segments: bins,
                         binned: bins.joined().contains { $0.points > 1 }, merged: binned.merged)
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
}

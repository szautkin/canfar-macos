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
import UniformTypeIdentifiers
#endif

/// What Spec Viewer shows: the sources open in it, the one selected, and
/// how a file is being read (plan 55 tier 1). App-owned, like the other
/// viewers' models, so it survives leaving the screen and the tools steer
/// the same state the person sees.
@Observable
@MainActor
final class SpecViewerModel {
    private(set) var sources: [SpecSource] = [] {
        didSet { projectMayHaveChanged() }
    }
    /// The images open (plan 55 2.10): sources of the photometry analyses.
    private(set) var images: [SpecImage] = [] {
        didSet { projectMayHaveChanged() }
    }
    /// The photometry tables open: SEDs' flux points.
    private(set) var photometry: [SpecPhotometry] = [] {
        didSet { projectMayHaveChanged() }
    }
    var selectedID: SpecSource.ID? {
        didSet {
            if selectedID != oldValue {
                display.xRange = nil; display.yRange = nil; display.band = nil
                display.velocityLine = nil
                // A velocity is of one spectrum's rest: not shown on another it is not of (plan 64).
                if let unit = display.spectralUnit, unit.dimension == .velocity, !velocityChoices.contains(unit) { display.spectralUnit = nil }
                refreshPlot()
            }
            projectMayHaveChanged()
        }
    }
    /// The file being read now: one at a time, as the viewers do.
    let document = Machine<DocumentMachine>(.empty)
    /// How the selected spectrum is shown.
    var display = SpecDisplay() {
        didSet { projectMayHaveChanged() }
    }
    /// The projects, and the one open (plan 55 tier 1.3).
    let projects: SpecProjectStore
    /// Sources of the open project this Mac could not open: kept in it.
    var projectMissing: [SpecProject.Source] = []
    /// New Project… is showing — the person's menu, or an assistant's `open_ui`.
    var newProjectPresented = false
    /// Get Ready for Analyses is showing — from the CANFAR chip or Settings (plan 55 2.4).
    var getReadyPresented = false
    /// A file another screen would add to the open project: the person is
    /// asked first (plan 67 4b decision 3).
    var pendingAdd: PendingAdd?
    /// What Delete Project… would remove, while the person is asked (plan 67 D2).
    var deletionAsked: SpecProjectStore.Deletion?
    /// A file's Delete…, while the person is asked: who deletes it, and the other projects that refer to it.
    var fileDeletionAsked: FileDeletion?
    /// Sends a file to the Trash: the Finder's, or a test's own.
    @ObservationIgnored var trashFile: @MainActor (URL) async throws -> Void = { try await SpecViewerModel.moveToTrash($0) }
    /// The last source an assistant added to the open project or took out
    /// of it: the bar says so, with the way back.
    var assistantNote: AssistantNote?
    /// Each source's id in the open project.
    @ObservationIgnored var projectSourceIDs: [SpecSource.ID: String] = [:]
    /// The save waiting for the edits to settle; a project being opened is not saved.
    @ObservationIgnored var projectSave: Task<Void, Never>?
    @ObservationIgnored var loadingProject = false
    /// The selected spectrum on its way to the plot (plan 38: one state,
    /// never "preparing" and failed at once, never preparing for ever).
    enum PlotState: Equatable {
        case none
        case preparing
        case ready(SpecPlotData)
        /// It cannot be drawn in the units shown, and why.
        case unavailable(String)

        static func == (a: PlotState, b: PlotState) -> Bool {
            switch (a, b) {
            case (.none, .none), (.preparing, .preparing): true
            case (.ready(let x), .ready(let y)): x.token == y.token
            case (.unavailable(let x), .unavailable(let y)): x == y
            default: false
            }
        }
    }

    private(set) var plotState: PlotState = .none
    /// The selected spectrum ready to draw in the display's units, when it is.
    var plot: SpecPlotData? { if case .ready(let plot) = plotState { plot } else { nil } }
    /// The latest preparation: an older one that finishes later is dropped.
    @ObservationIgnored private var plotGeneration = 0
    @ObservationIgnored let recentFiles: RecentFiles
    /// A file a word from the person would open, and that word (plan 59
    /// 1.5): the failure's banner shows it as a button.
    var openRemedy: (url: URL, facts: SourceFacts)?
    /// Says which file a source is, for marks, projects and tools.
    @ObservationIgnored private let identity: @MainActor (URL) -> String

    /// `recentFiles` nil: the viewer's own list. (A default argument is read
    /// outside the main actor, where `RecentFiles.spectra` is not.)
    init(recentFiles: RecentFiles? = nil,
         identity: (@MainActor (URL) -> String)? = nil,
         projects: SpecProjectStore? = nil) {
        self.recentFiles = recentFiles ?? .spectra
        self.identity = identity ?? { FileOrigins.shared.identity(of: $0) }
        self.projects = projects ?? SpecProjectStore()
    }

    /// The spectrum shown: the one selected — none while an image or
    /// photometry is — else the first.
    var selected: SpecSource? {
        if selectedImage != nil || selectedPhotometry != nil { return nil }
        return sources.first { $0.id == selectedID } ?? sources.first
    }
    var selectedImage: SpecImage? { images.first { $0.id == selectedID } }
    var selectedPhotometry: SpecPhotometry? { photometry.first { $0.id == selectedID } }

    /// Nothing is open, of any kind.
    var isEmpty: Bool { sources.isEmpty && images.isEmpty && photometry.isEmpty }

    /// Files Spec Viewer offers to open.
    static let fileExtensions = SpectrumFile.fileExtensions

    // MARK: - Opening

    /// Reads `url` and adds what it holds; answers the spectrum, or nil
    /// when the file holds none — an image or photometry it opens all the
    /// same (`openItem`).
    @discardableResult
    func open(_ url: URL) async -> SpecSource? {
        if case .spectrum(let source)? = await openItem(url) { return source }
        return nil
    }

    /// Reads `url` off the main actor and adds what it holds — a spectrum,
    /// an image or photometry (plan 55 2.10) — with what the person says of
    /// it (`said`, plan 59 M4); a file open already is selected. Nil when it
    /// holds none of them: the document says why, and, when a word from the
    /// person would open it, `openRemedy` holds that word.
    @discardableResult
    func openItem(_ url: URL, said: SourceFacts = SourceFacts(), by: MadeBy = .person) async -> SpecItem? {
        openRemedy = nil
        let file = url.standardizedFileURL
        if let open = sources.first(where: { $0.url.standardizedFileURL == file }) {
            selectedID = open.id
            return .spectrum(open)
        }
        if let open = images.first(where: { $0.url.standardizedFileURL == file }) {
            selectedID = open.id
            return .image(open)
        }
        if let open = photometry.first(where: { $0.url.standardizedFileURL == file }) {
            selectedID = open.id
            return .photometry(open)
        }
        document.send(.begin)
        document.send(.stage(String(localized: "Reading \(url.lastPathComponent)")))
        let item: SpecItem
        switch await Self.readItem(url, said: said) {
        case .failure(let refused):
            openRemedy = refused.remedy.map { (url, said.merging($0)) }
            document.send(.failed(refused.problem))
            return nil
        case .success(.spectra(let choices)):
            var source = SpecSource(url: url, identity: identity(url), choices: choices,
                                    facts: SourceFacts(medium: said.medium, spectralUnit: said.spectralUnit, frame: said.frame))
            source.factsBy = SourceFacts.authors([:], from: SourceFacts(), to: source.facts, by: by)
            sources.append(source)
            item = .spectrum(source)
        case .success(.image(let facts)):
            let image = SpecImage(url: url, identity: identity(url), facts: facts)
            images.append(image)
            item = .image(image)
        case .success(.photometry(let table)):
            var points = SpecPhotometry(url: url, identity: identity(url), table: table,
                                        facts: SourceFacts(magnitudes: table.magnitudes == .said ? said.magnitudes : nil))
            points.factsBy = SourceFacts.authors([:], from: SourceFacts(), to: points.facts, by: by)
            photometry.append(points)
            item = .photometry(points)
        }
        selectedID = item.id
        recentFiles.add(url)
        document.send(.opened)
        return item
    }

    /// What a file holds, of what Spec Viewer opens.
    enum Read {
        case spectra([SpectrumChoice])
        case image(FITSImageFacts)
        case photometry(PhotometryTable)
    }

    /// Why a file did not open, and what the person could say for it to.
    struct ReadRefusal: Error {
        let problem: Problem
        /// A fact that would open it: "these magnitudes are AB" (plan 59 1.5).
        var remedy: SourceFacts?
        /// The English, as a tool says it.
        var english: String
    }

    /// What `url` holds, read where the main actor is not: a table laid out
    /// as photometry (a band column, or magnitudes) is photometry — read with
    /// what the person said of it; else the spectra in it; else, a FITS
    /// file's image.
    nonisolated static func readItem(_ url: URL, said: SourceFacts = SourceFacts()) async -> Result<Read, ReadRefusal> {
        await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
                return .failure(ReadRefusal(problem: Problem(.other, String(localized: "Could not read \(url.lastPathComponent)")),
                                            english: "Could not read \(url.lastPathComponent)"))
            }
            let isFITS = data.prefix(9) == Data("SIMPLE  =".utf8)
            if !isFITS, PhotometryTable.looksLikePhotometry(String(decoding: data.prefix(65_536), as: UTF8.self)) {
                do throws(PhotometryTable.Problem) {
                    return .success(.photometry(try PhotometryTable.read(text: String(decoding: data, as: UTF8.self), said: said)))
                } catch {
                    return .failure(ReadRefusal(
                        problem: Problem(.refused, String(localized: "\(url.lastPathComponent) looks like photometry, but: \(error.said)"), retry: false),
                        remedy: error.remedy, english: "\(url.lastPathComponent) looks like photometry, but: \(error.english)"))
                }
            }
            let choices = SpectrumFile.read(data: data, url: url)
            if !choices.isEmpty { return .success(.spectra(choices)) }
            // A spectrum in a shape no reader takes yet is said, not opened as an image that says nothing of it (plan 61 T4).
            if let shape = SpectrumFile.shapeNotRead(data: data, url: url) {
                return .failure(ReadRefusal(problem: Problem(.refused, String(localized: "\(url.lastPathComponent): \(shape.said)"), retry: false),
                                            english: "\(url.lastPathComponent): \(shape.english)"))
            }
            if isFITS, let file = try? FITSParser.parse(from: data, url: url), let facts = FITSImageFacts(file) {
                return .success(.image(facts))
            }
            if let why = SpectrumFile.whyNot(data: data, url: url) {
                return .failure(ReadRefusal(problem: Problem(.refused, String(localized: "\(url.lastPathComponent) holds no spectrum Spec Viewer can read: \(why.said)"), retry: false),
                                            english: "\(url.lastPathComponent) holds no spectrum Spec Viewer can read: \(why.english)"))
            }
            return .failure(ReadRefusal(
                problem: Problem(.other, String(localized: "\(url.lastPathComponent) holds no spectrum, image or photometry Spec Viewer can read")),
                english: "\(url.lastPathComponent) holds no spectrum, image or photometry Spec Viewer can read"))
        }.value
    }

    /// The spectra in the file, read where the main actor is not.
    nonisolated static func read(_ url: URL) async -> Result<[SpectrumChoice], Problem> {
        await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
                return .failure(Problem(.other, String(localized: "Could not read \(url.lastPathComponent)")))
            }
            let choices = SpectrumFile.read(data: data, url: url)
            guard !choices.isEmpty else {
                return .failure(Problem(.other, String(localized: "\(url.lastPathComponent) holds no spectrum Spec Viewer can read")))
            }
            return .success(choices)
        }.value
    }

    /// Adds a spectrum made from part of a file — a cube's spaxel — as a
    /// source of its own, or selects it when it is open already.
    @discardableResult
    func add(_ spectrum: Spectrum1D, id choiceID: String, name: String, from url: URL) -> SpecSource {
        if let open = sources.first(where: { $0.url == url && $0.choices.contains { $0.id == choiceID } }) {
            selectedID = open.id
            return open
        }
        let source = SpecSource(url: url, identity: identity(url),
                                choices: [SpectrumChoice(id: choiceID, name: name, spectrum: spectrum)])
        sources.append(source)
        selectedID = source.id
        if !document.state.isOpen { document.send(.begin); document.send(.opened) }
        return source
    }

    func openRecent(_ recent: RecentFile) {
        guard let url = recentFiles.resolve(recent) else {
            document.send(.begin)
            document.send(.failed(Problem(.other, String(localized: "“\(recent.name)” is no longer available."))))
            return
        }
        Task { await open(url) }
    }

    #if os(macOS)
    func openWithPicker() async {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = Self.fileExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.message = String(localized: "Choose a spectrum, an image or photometry: a FITS file, or a CSV or ECSV table")
        guard await UIPresentations.shared.runModal(panel, "Open in Spec Viewer") == .OK, let url = panel.url else { return }
        await open(url)
    }
    #endif

    // MARK: - Sources

    /// Shows another of a source's spectra (an ESPaDOnS variant).
    func choose(_ choiceID: String, of sourceID: SpecSource.ID) {
        guard let index = sources.firstIndex(where: { $0.id == sourceID }),
              sources[index].choices.contains(where: { $0.id == choiceID }) else { return }
        sources[index].chosen = choiceID
        if sourceID == selected?.id { refreshPlot() }
    }

    /// Replaces what is said of the source `id` (plan 59 M4), said `by` the
    /// person or an assistant: a fact that changes is its sayer's. A spectral
    /// unit said or unsaid moves the numbers to another place on the axis:
    /// what was in view and the band selected are let go, and the plot is
    /// made again.
    func setFacts(_ facts: SourceFacts, of id: UUID, by: MadeBy = .person) {
        if let index = sources.firstIndex(where: { $0.id == id }) {
            setFacts(facts, of: id, authors: SourceFacts.authors(sources[index].factsBy, from: sources[index].facts, to: facts, by: by))
        } else if let index = photometry.firstIndex(where: { $0.id == id }) {
            setFacts(facts, of: id, authors: SourceFacts.authors(photometry[index].factsBy, from: photometry[index].facts, to: facts, by: by))
        }
    }

    /// The facts of the source `id`, and who said each, as they are kept.
    func setFacts(_ facts: SourceFacts, of id: UUID, authors: [SourceFacts.Name: MadeBy]) {
        if let index = sources.firstIndex(where: { $0.id == id }) {
            sources[index].factsBy = authors
            guard sources[index].facts != facts else { return }
            let unitChanged = sources[index].facts.spectralUnit != facts.spectralUnit
            sources[index].facts = facts
            guard id == selected?.id else { return }
            if unitChanged {
                display.xRange = nil
                display.band = nil
            }
            replot()
        } else if let index = photometry.firstIndex(where: { $0.id == id }) {
            photometry[index].facts = facts
            photometry[index].factsBy = authors
        }
    }

    /// Closes a source of any kind.
    func close(_ sourceID: SpecSource.ID) {
        sources.removeAll { $0.id == sourceID }
        images.removeAll { $0.id == sourceID }
        photometry.removeAll { $0.id == sourceID }
        if selectedID == sourceID { selectedID = sources.last?.id ?? images.last?.id ?? photometry.last?.id }
        if isEmpty { document.send(.close) }
        refreshPlot()
    }

    // MARK: - The plot

    /// What a drag on the plot does (plan 55 tier 1.4).
    var plotTool = SpecPlotTool.move

    /// What the side pane shows: the source and its marks, the analyses (plan
    /// 55 2.6), or the project open — its title, notes and place (plan 67 4b).
    enum DetailPane: String, CaseIterable, Sendable { case spectrum, analyses, project }
    var detailPane = DetailPane.spectrum

    /// The selected source's spectrum, as read: what the chart shows (plan 69).
    var selectedSpectrum: Spectrum1D? { selected?.spectrum }

    /// The band selected, as a run takes it: in the unit runs are set up in.
    var selectedBand: AnalysisBand? {
        guard let band = display.band, let range = inRunUnit(band), let unit = runSpectralUnit else { return nil }
        return AnalysisBand(lower: range.lowerBound, upper: range.upperBound, unit: unit.machine)
    }

    /// The unit a run is set up in — its band, its spectral parameters, the
    /// form's fields: the unit shown, but on a velocity axis the spectrum's
    /// own, as a velocity is of one rest and a run keeps no rest (plan 64 D6).
    var runSpectralUnit: SpectralUnit? {
        guard let shown = shownSpectralUnit else { return nil }
        return shown.dimension == .velocity ? selected?.spectrum?.spectralUnit : shown
    }

    /// `range` of the axis shown, in the unit runs are set up in.
    func inRunUnit(_ range: ClosedRange<Double>) -> ClosedRange<Double>? {
        guard let shown = shownSpectralUnit, let unit = runSpectralUnit else { return nil }
        guard let a = SpectralUnit.convert(range.lowerBound, from: shown, to: unit),
              let b = SpectralUnit.convert(range.upperBound, from: shown, to: unit) else { return nil }
        return min(a, b)...max(a, b)
    }

    /// Where the selected source's marks are kept: with its file (`MarkStore`).
    var markTarget: MarkStore.Target? { selected.map { MarkStore.Target(file: $0.url, hdu: nil) } }

    /// Prepares the selected spectrum again even in the same units: what it
    /// is has changed — a fact said of it (plan 59 M4).
    func replot() {
        plotState = .none
        refreshPlot()
    }

    /// Prepares the selected spectrum in the display's units, off the main actor.
    func refreshPlot() {
        plotGeneration += 1
        let generation = plotGeneration
        guard let source = selected, let spectrum = source.spectrum,
              let spectral = shownSpectralUnit, let flux = shownFluxUnit else {
            plotState = .none
            return
        }
        let same = plot.map { $0.sourceID == source.id && $0.choiceID == source.chosen
            && $0.spectrum.spectralUnit == spectral && $0.spectrum.fluxUnit == flux } ?? false
        if same, plot?.smoothing == display.smoothing { return }
        let (sourceID, choiceID, smoothing) = (source.id, source.chosen, display.smoothing)
        // Smoothed otherwise, the plot on show stays until the new one is drawn: compared, never blanked.
        if !same { plotState = .preparing }
        Task {
            let made = await Task.detached(priority: .userInitiated) {
                SpecPlotData.make(spectrum, sourceID: sourceID, choiceID: choiceID, spectral: spectral, flux: flux,
                                  smoothing: smoothing)
            }.value
            guard generation == plotGeneration else { return }
            plotState = made.map(PlotState.ready)
                ?? .unavailable(String(localized: "This spectrum cannot be shown in \(spectral.label) and \(flux.label)."))
        }
    }
}

/// The viewer shows its selected spectrum in the shared chart (plan 69):
/// the axis, the zoom and the pan are the chart's.
extension SpecViewerModel: SpectrumChartModel {}

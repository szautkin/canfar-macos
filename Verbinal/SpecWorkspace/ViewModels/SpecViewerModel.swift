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
        didSet { changed() }
    }
    /// The images open (plan 55 2.10): sources of the photometry analyses.
    private(set) var images: [SpecImage] = [] {
        didSet { changed() }
    }
    /// The photometry tables open: SEDs' flux points.
    private(set) var photometry: [SpecPhotometry] = [] {
        didSet { changed() }
    }
    var selectedID: SpecSource.ID? {
        didSet {
            guard selectedID != oldValue else { return }
            if let selectedID { used.use(selectedID) }
            showAfresh()
        }
    }
    /// What was shown before what is: closing one brings the last back (plan 99).
    @ObservationIgnored private var used = RecentlyUsed<SpecSource.ID>()
    /// Another spectrum is shown: what was in view of the last one is let go.
    /// Told once, not once a field.
    private func showAfresh() {
        var next = display
        next.xRange = nil; next.yRange = nil; next.band = nil
        next.velocityLine = nil
        // A velocity is of one spectrum's rest: not shown on another it is not of (plan 64).
        if let unit = next.spectralUnit, unit.dimension == .velocity,
           !(selectedSpectrum.map { SpectralUnit.velocityChoices(for: $0) } ?? []).contains(unit) { next.spectralUnit = nil }
        display = next
        refreshPlot()
    }
    /// The file being read now: one at a time, as the viewers do.
    let document = Machine<DocumentMachine>(.empty)
    /// How the selected spectrum is shown.
    var display = SpecDisplay() {
        didSet { changed() }
    }
    /// Told of every change to what is open, selected or shown: whoever
    /// keeps them — a project — listens (plan 69). The workspace knows no one.
    @ObservationIgnored var changed: @MainActor () -> Void = {}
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

    /// The screen that shows it and the tool that lists its sources, as a
    /// tool's refusal names them (plan 69): Spec Viewer's, or Remote Analysis's.
    struct Names: Sendable {
        let screen: String
        let viewTool: String
        /// The tool that marks its spectra.
        let markTool: String
        static let specViewer = Names(screen: "Spec Viewer", viewTool: "get_spec_view", markTool: "annotate_spectrum")
    }
    let names: Names

    /// `recentFiles` nil: the viewer's own list. (A default argument is read
    /// outside the main actor, where `RecentFiles.spectra` is not.)
    init(recentFiles: RecentFiles? = nil,
         identity: (@MainActor (URL) -> String)? = nil, names: Names = .specViewer) {
        self.recentFiles = recentFiles ?? .spectra
        self.identity = identity ?? { FileOrigins.shared.identity(of: $0) }
        self.names = names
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
    /// person would open it, `openRemedy` holds that word. `id`, when given,
    /// is the one it had before: Put It Back (QA 79, 79-P-6).
    @discardableResult
    func openItem(_ url: URL, said: SourceFacts = SourceFacts(), by: MadeBy = .person, id: UUID = UUID()) async -> SpecItem? {
        openRemedy = nil
        if let open = item(at: url) {
            selectedID = open.id
            return open
        }
        document.send(.begin)
        document.send(.stage(String(localized: "Reading \(url.lastPathComponent)")))
        let read = await Self.readItem(url, said: said)
        // Asked for twice while being read: the first to finish added it.
        if let open = item(at: url) {
            selectedID = open.id
            document.send(.opened)
            return open
        }
        let item: SpecItem
        switch read {
        case .failure(let refused):
            openRemedy = refused.remedy.map { (url, said.merging($0)) }
            document.send(.failed(refused.problem))
            return nil
        case .success(.spectra(let choices)):
            var source = SpecSource(url: url, identity: identity(url), choices: choices,
                                    facts: SourceFacts(medium: said.medium, spectralUnit: said.spectralUnit, frame: said.frame), id: id)
            source.factsBy = SourceFacts.authors([:], from: SourceFacts(), to: source.facts, by: by)
            sources.append(source)
            item = .spectrum(source)
        case .success(.image(let facts)):
            let image = SpecImage(url: url, identity: identity(url), facts: facts, id: id)
            images.append(image)
            item = .image(image)
        case .success(.photometry(let table)):
            var points = SpecPhotometry(url: url, identity: identity(url), table: table,
                                        facts: SourceFacts(magnitudes: table.magnitudes == .said ? said.magnitudes : nil), id: id)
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
            let data: Data
            switch bytes(of: url) {
            case .success(let read): data = read
            case .failure(let refusal): return .failure(refusal)
            }
            let isFITS = data.prefix(9) == Data("SIMPLE  =".utf8)
            // Parsed once for all that is asked of it.
            let file = SpectrumFile.fits(data: data, url: url)
            if !isFITS, PhotometryTable.looksLikePhotometry(String(decoding: data.prefix(65_536), as: UTF8.self)) {
                do throws(PhotometryTable.Problem) {
                    return .success(.photometry(try PhotometryTable.read(text: String(decoding: data, as: UTF8.self), said: said)))
                } catch {
                    return .failure(ReadRefusal(
                        problem: Problem(.refused, String(localized: "\(url.lastPathComponent) looks like photometry, but: \(error.said)"), retry: false),
                        remedy: error.remedy, english: "\(url.lastPathComponent) looks like photometry, but: \(error.english)"))
                }
            }
            let choices = file.map { SpectrumFile.read($0, data: data) } ?? SpectrumFile.read(data: data, url: url)
            if !choices.isEmpty { return .success(.spectra(choices)) }
            // A spectrum in a shape no reader takes yet is said, not opened as an image that says nothing of it (plan 61 T4).
            if let shape = file.flatMap(SpectrumFile.shapeHeld) {
                return .failure(ReadRefusal(problem: Problem(.refused, String(localized: "\(url.lastPathComponent): \(shape.said)"), retry: false),
                                            english: "\(url.lastPathComponent): \(shape.english)"))
            }
            if isFITS, let facts = file.flatMap(FITSImageFacts.init) {
                return .success(.image(facts))
            }
            if let why = file.flatMap(SpectrumFile.whyNot) {
                return .failure(ReadRefusal(problem: Problem(.refused, String(localized: "\(url.lastPathComponent) holds no spectrum Spec Viewer can read: \(why.said)"), retry: false),
                                            english: "\(url.lastPathComponent) holds no spectrum Spec Viewer can read: \(why.english)"))
            }
            return .failure(ReadRefusal(
                problem: Problem(.other, String(localized: "\(url.lastPathComponent) holds no spectrum, image or photometry Spec Viewer can read")),
                english: "\(url.lastPathComponent) holds no spectrum, image or photometry Spec Viewer can read"))
        }.value
    }

    /// The file's bytes, mapped: a gzip's uncompressed, whatever its name —
    /// CADC keeps an ESPaDOnS product gzip-compressed as `1941103i.fits`
    /// (QA 76 V2). Why not, in the person's words and in English.
    nonisolated static func bytes(of url: URL) -> Result<Data, ReadRefusal> {
        do {
            return .success(try Gzip.mapped(url))
        } catch let gzip as Gzip.Problem {
            return .failure(ReadRefusal(problem: Problem(gzip), english: gzip.localizedDescription))
        } catch {
            return .failure(ReadRefusal(problem: Problem(.other, String(localized: "Could not read \(url.lastPathComponent)")),
                                        english: "Could not read \(url.lastPathComponent)"))
        }
    }

    /// Adds a spectrum made from part of a file — a cube's spaxel — as a
    /// source of its own, or selects it when it is open already.
    @discardableResult
    func add(_ spectrum: Spectrum1D, id choiceID: String, name: String, from url: URL) -> SpecSource {
        if let index = sources.firstIndex(where: { $0.url == url && $0.choices.contains { $0.id == choiceID } }),
           let choice = sources[index].choices.firstIndex(where: { $0.id == choiceID }) {
            // Sent again, it may be of another region: the new values are shown.
            sources[index].choices[choice] = SpectrumChoice(id: choiceID, name: name, spectrum: spectrum)
            let id = sources[index].id
            if selectedID == id { replot() } else { selectedID = id }
            return sources[index]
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
        panel.allowedContentTypes = (Self.fileExtensions + ["gz"]).compactMap { UTType(filenameExtension: $0) }  // a gzip of one (QA 76 V2)
        panel.message = String(localized: "Choose a spectrum, an image or photometry: a FITS file, or a CSV or ECSV table")
        guard await UIPresentations.shared.runModal(panel, "Open in Spec Viewer") == .OK, let url = panel.url else { return }
        await open(url)
    }
    #endif

    // MARK: - Sources

    /// Whether the file at `url` is open here now.
    func isOpen(_ url: URL) -> Bool { item(at: url) != nil }

    /// What is open here of the file at `url`: that file, or the same file
    /// by its identity — each read of a storage file is a new copy here, and
    /// every copy is the one file there (`vos:`).
    func item(at url: URL) -> SpecItem? {
        let file = url.standardizedFileURL
        return item { open, _ in open.standardizedFileURL == file } ?? item(identified: identity(url))
    }

    /// What is open here of the file `identity` names.
    func item(identified identity: String) -> SpecItem? { item { _, open in open == identity } }

    /// The first open, of every kind, whose file (its URL here, its identity) `matches`.
    private func item(where matches: (_ url: URL, _ identity: String) -> Bool) -> SpecItem? {
        if let open = sources.first(where: { matches($0.url, $0.identity) }) { return .spectrum(open) }
        if let open = images.first(where: { matches($0.url, $0.identity) }) { return .image(open) }
        if let open = photometry.first(where: { matches($0.url, $0.identity) }) { return .photometry(open) }
        return nil
    }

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
        let shownBefore = selected?.id
        sources.removeAll { $0.id == sourceID }
        images.removeAll { $0.id == sourceID }
        photometry.removeAll { $0.id == sourceID }
        used.forget(sourceID)
        if selectedID == sourceID {
            selectedID = used.latest ?? sources.last?.id ?? images.last?.id ?? photometry.last?.id
        } else if selected?.id != shownBefore {
            showAfresh()
        }
        if isEmpty { document.send(.close) }
    }

    // MARK: - The plot

    /// What a drag on the plot does (plan 55 tier 1.4).
    var plotTool = SpecPlotTool.move

    /// The selected source's spectrum, as read: what the chart shows (plan 69).
    var selectedSpectrum: Spectrum1D? { selected?.spectrum }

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

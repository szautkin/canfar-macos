// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import CryptoKit
import Foundation
import MCPCore
import VerbinalKit

/// A run as set up, before it is sent (plan 59 0.1): which analysis, its
/// sources as they are open, its band and the parameters set. The
/// Inspector's form and an analysis tool's arguments each come to one;
/// from here the request, the cautions and the arguments a tool would be
/// called with are made alike, so the person and an assistant run the same
/// thing by the same words.
struct AnalysisSetup: Equatable {
    let descriptor: AnalysisDescriptor
    let sources: [AppState.OpenSource]
    let band: AnalysisBand?
    /// Only what was set; the rest are their defaults.
    let parameters: [String: JSONValue]
    /// The unit the spectral parameters are given in: the unit runs are set up in (plan 68 T1).
    /// A run with no band carries it, so its line windows reach the recipe in the data's unit.
    var parametersUnit: String?
    /// The band selected in the viewer, which a run on the whole spectrum
    /// leaves aside: said before the run (plan 59 2.8).
    var selected: AnalysisBand?

    init(descriptor: AnalysisDescriptor, sources: [AppState.OpenSource], band: AnalysisBand?,
         parameters: [String: JSONValue], selected: AnalysisBand? = nil, parametersUnit: String? = nil) {
        self.descriptor = descriptor
        self.sources = sources
        self.band = band
        self.parameters = parameters
        self.selected = selected
        self.parametersUnit = parametersUnit
    }

    /// The sources as the cautions read them: each spectrum as it would be
    /// sent, the person's facts laid over it.
    var cautionSources: [AnalysisCautions.Source] {
        sources.map { AnalysisCautions.Source(identity: $0.identity, name: $0.said, spectrum: $0.spectrum) }
    }

    /// What can be known before the run, with its remedies (M2): the same
    /// list in the form, from `check_analysis` and in a tool's answer.
    var cautions: [AnalysisCaution] {
        AnalysisCautions.cautions(for: descriptor, sources: cautionSources, band: band, parameters: parameters, selected: selected)
    }

    /// What stops it before anything is sent (plan 65): a band that holds
    /// none of a source's points, a spectrum its library cannot reach.
    var refusals: [AnalysisCaution] {
        AnalysisCautions.refusals(for: descriptor, sources: cautionSources, band: band, parameters: parameters,
                                  parametersUnit: spectralParametersUnit)
    }

    /// The input a refusal is about, as a run's failure names it.
    static func input(of refusal: AnalysisCaution, _ descriptor: AnalysisDescriptor) -> String {
        switch refusal.code {
        case "bandMissesSource": return "band"
        case "valueNotOnAxis":
            if case .string(let name)? = refusal.args["parameter"] { return name }
            return "parameters"
        case "windowsMissSource":
            return descriptor.parameters.first { if case .ranges(.spectral, _) = $0.kind { true } else { false } }?.name ?? "parameters"
        default: return "sources"
        }
    }

    /// The parameters' unit a run with no band carries: only when a parameter on the spectral axis is
    /// given (the runner keeps it on the same rule).
    var spectralParametersUnit: String? {
        band == nil && descriptor.givesSpectralValues(parameters) ? parametersUnit : nil
    }

    /// The unit its spectral parameters are in: its band's, else the one it says.
    var parametersSpectralUnit: SpectralUnit? {
        (band?.unit ?? parametersUnit).flatMap(SpectralUnit.written)
    }

    /// `given`, typed in the unit shown — the form's and the tools' (plan 68
    /// D2), km/s too — with its values on the spectral axis in the unit runs
    /// are set up in: the spectrum's own on a velocity axis (plan 64 D6).
    @MainActor
    static func inRunUnit(_ given: [String: JSONValue], of descriptor: AnalysisDescriptor,
                          viewer: SpecViewerModel) -> [String: JSONValue] {
        guard let shown = viewer.shownSpectralUnit, let unit = viewer.runSpectralUnit else { return given }
        return descriptor.spectralValues(given, from: shown, to: unit)
    }

    /// `values` of a run or a setup, on the spectral axis in the unit runs
    /// are set up in (`unit`), in the unit shown: what the form shows and a
    /// tool takes. As they are when either unit is not known.
    @MainActor
    static func inShownUnit(_ values: [String: JSONValue], of descriptor: AnalysisDescriptor, from unit: SpectralUnit?,
                            viewer: SpecViewerModel) -> [String: JSONValue] {
        guard let unit, let shown = viewer.shownSpectralUnit else { return values }
        return descriptor.spectralValues(values, from: unit, to: shown)
    }
}

extension AppState {
    /// A source open in Remote Analysis, of any kind, as a run takes it.
    struct OpenSource: Identifiable, Equatable {
        let id: UUID
        let identity: String
        let url: URL
        let title: String
        /// A spectrum's choice shown.
        let choice: String?
        /// What tells it from others of its kind: the list's line under its title.
        let detail: String
        /// What the person said of it (M4).
        let facts: SourceFacts
        /// A spectrum as it is sent — its facts laid over it; nil for an image or photometry.
        let spectrum: Spectrum1D?

        /// How the person tells it from the others: "Betelgeuse · 2012-09-26".
        var said: String { detail.isEmpty ? title : "\(title) · \(detail)" }
    }

    /// The sources of `kind` open in Remote Analysis, in the list's order.
    static func openSources(of kind: AnalysisDescriptor.DataKind, in viewer: SpecViewerModel) -> [OpenSource] {
        switch kind {
        case .spectrum: viewer.sources.map {
            OpenSource(id: $0.id, identity: $0.identity, url: $0.url, title: $0.title, choice: $0.chosen, detail: $0.listDetail,
                       facts: $0.facts, spectrum: $0.spectrum)
        }
        case .image: viewer.images.map {
            OpenSource(id: $0.id, identity: $0.identity, url: $0.url, title: $0.title, choice: nil, detail: $0.listDetail,
                       facts: SourceFacts(), spectrum: nil)
        }
        case .photometry: viewer.photometry.map {
            OpenSource(id: $0.id, identity: $0.identity, url: $0.url, title: $0.title, choice: nil, detail: $0.listDetail,
                       facts: $0.facts, spectrum: nil)
        }
        }
    }

    // MARK: - The typed core

    /// `setup` as the request a run sends — each source with its file's
    /// checksum and the facts said of it — checked against its descriptor,
    /// and refused when it cannot run now. The core under the Inspector's
    /// Run and every analysis tool: it speaks neither's vocabulary, and
    /// throws only `AnalysisFailure`, which each says its own way.
    func analysisRequest(_ setup: AnalysisSetup) async throws(AnalysisFailure) -> AnalysisRequest {
        var inputs = setup.sources.map {
            AnalysisInput(identity: $0.identity, name: $0.url.lastPathComponent, choice: $0.choice, facts: $0.facts)
        }
        var request = AnalysisRequest(analysis: setup.descriptor.id, inputs: inputs, band: setup.band, parameters: setup.parameters,
                                      parametersUnit: setup.spectralParametersUnit)
        let runner = analyses.runner
        _ = try runner.call(for: request)
        // What can find nothing is said before signing in or a session is asked for.
        if let refusal = setup.refusals.first {
            throw .invalidInput(input: AnalysisSetup.input(of: refusal, setup.descriptor), why: refusal.text)
        }
        // A run is kept in the open project, and none is made for it (plan 67 D3).
        if projectSession.projects.open == nil { throw .invalidInput(input: "project", why: await noProjectSaid(setup)) }
        if case .blocked(let block) = await runner.availability(of: setup.descriptor) { throw .blocked(block) }
        // Last: it reads each file whole, for a run that can go.
        for (index, source) in setup.sources.enumerated() { inputs[index].checksum = await Self.checksum(of: source.url) }
        request.inputs = inputs
        return request
    }

    /// Why a run cannot go with no project open, and where it could go: the
    /// projects that hold its sources (plan 67 D3), as a tool says it.
    func noProjectSaid(_ setup: AnalysisSetup) async -> String {
        let store = projectSession.projects
        await store.refresh()
        let holding = await store.entries(holding: setup.sources.map(\.identity))
        var said = "No project is open: a run is kept in one, and none is made for it."
        if !holding.isEmpty {
            let names = holding.map { "“\($0.name)”" }.joined(separator: ", ")
            said += " \(names) \(holding.count == 1 ? "holds" : "hold") this source: open_project opens it."
        }
        // With addOpen: a new project starts empty, and what is open would close (plan 67 4b decision 1).
        return said + " create_project with addOpen true makes one holding what is open; in Remote Analysis, the person chooses New Project… or Open Project…."
    }

    /// The SHA-256 of a source's file, read off the main actor: what makes
    /// an earlier run with the same data reusable.
    static func checksum(of url: URL) async -> String? {
        let reading = Task.detached(priority: .utility) { () -> String? in
            guard let file = try? FileHandle(forReadingFrom: url) else { return nil }
            defer { try? file.close() }
            // In pieces: an image is up to 2 GB, and a run given up stops reading it.
            var hash = SHA256()
            var more = true
            while more {
                if Task.isCancelled { return nil }
                do {
                    more = try autoreleasepool {
                        guard let piece = try file.read(upToCount: 1 << 20), !piece.isEmpty else { return false }
                        hash.update(data: piece)
                        return true
                    }
                } catch {
                    return nil
                }
            }
            return "sha256:" + hash.finalize().map { String(format: "%02x", $0) }.joined()
        }
        return await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
    }
}

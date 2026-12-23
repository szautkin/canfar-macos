// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// What the form suggests: a line's starting centres from the band's
/// strongest peaks, following the band, the spectrum and the count; a
/// baseline's line windows from the spectrum's band marks (plan 68 T7); and
/// the values an earlier run of the same source answered — Baseline's rms
/// and channels for Line moments (plan 68 T5). All in the unit shown.
extension AnalysisInspector {
    /// What a suggestion depends on: the analysis, the spectrum, the band,
    /// whether the run is on it, the unit shown, the count it follows, the
    /// marks and the project's runs.
    struct SuggestionKey: Hashable {
        let analysis: String
        let source: UUID?
        let choice: String?
        let band: [Double]?
        let onBand: Bool
        let unit: String?
        let counts: [Int?]
        let marks: [String]
        let runs: [String]
    }

    static func suggestionKey(_ descriptor: AnalysisDescriptor, _ viewer: SpecViewerModel,
                              _ model: AnalysisInspectorModel, projects: SpecProjectStore, marks: [Mark] = []) -> SuggestionKey {
        let counts: [Int?] = descriptor.parameters.compactMap { parameter in
            guard case .bandPeaks(let countFrom?)? = parameter.suggested, let counting = descriptor.parameter(countFrom) else { return nil }
            return AnalysisParameterField.integer(model.value(of: counting, in: descriptor.id))
        }
        let bands = marks.filter { $0.kind == .band }.map { "\($0.id)|\($0.anchor.x)|\($0.extent?.halfWidth ?? 0)" }
        return SuggestionKey(analysis: descriptor.id, source: viewer.selected?.id, choice: viewer.selected?.chosen,
                             band: viewer.display.band.map { [$0.lowerBound, $0.upperBound] },
                             onBand: model.usesBand(descriptor), unit: viewer.shownSpectralUnit?.id, counts: counts,
                             marks: bands, runs: projects.open?.project.runs.map(\.id) ?? [])
    }

    /// Fills each parameter its descriptor says can be suggested from what
    /// is on screen — a line's starting centres from the band's strongest
    /// peaks, by the recipe's own rule; a baseline's windows from the band
    /// marks (`marks`: the selected spectrum's) — in the unit shown; the
    /// person's own values stay.
    static func suggest(_ descriptor: AnalysisDescriptor, _ viewer: SpecViewerModel, _ model: AnalysisInspectorModel,
                        marks: [Mark] = []) {
        model.follow(viewer.shownSpectralUnit)
        for parameter in descriptor.parameters {
            switch parameter.suggested {
            case .bandPeaks(let countFrom)?:
                let count = countFrom.flatMap { descriptor.parameter($0) }
                    .flatMap { AnalysisParameterField.integer(model.value(of: $0, in: descriptor.id)) } ?? 1
                model.suggest(peaks(viewer, count: count).map { .array($0.map { .double($0) }) }, for: parameter, in: descriptor.id)
            case .bandMarks?:
                let inside = model.usesBand(descriptor) ? viewer.display.band : nil
                model.suggest(bandMarks(marks, in: viewer, inside: inside).map { windows in
                    .array(windows.map { .array([.double($0.lowerBound), .double($0.upperBound)]) })
                }, for: parameter, in: descriptor.id)
            case .fromRun?, nil:
                break
            }
        }
    }

    /// The band's strongest departures, in the unit shown; nil without a
    /// spectrum and a band.
    static func peaks(_ viewer: SpecViewerModel, count: Int) -> [Double]? {
        // The form is in the unit shown, km/s too (plan 68 D2): the run's setup converts.
        guard let spectrum = viewer.selected?.spectrum, let band = viewer.selectedBand, let unit = viewer.shownSpectralUnit,
              let range = try? CanfarEngine.range(of: band, in: spectrum.spectralUnit) else { return nil }
        let found = spectrum.strongestDepartures(in: range, count: count).compactMap {
            SpectralUnit.convert($0, from: spectrum.spectralUnit, to: unit)
        }
        return found.isEmpty ? nil : found
    }

    /// The band marks of `marks`, as ranges in the unit shown, along the
    /// axis — those inside `inside` (the band, in the unit shown) when the run
    /// is on it; nil when there are none.
    static func bandMarks(_ marks: [Mark], in viewer: SpecViewerModel, inside: ClosedRange<Double>?) -> [ClosedRange<Double>]? {
        guard let unit = viewer.shownSpectralUnit else { return nil }
        // A mark is kept as wavelengths: in any unit shown, a velocity axis's too.
        let windows = marks.filter { $0.kind == .band }.compactMap { SpectralMarks.span(of: $0, in: unit) }
        .filter { window in inside.map { $0.contains(window.lowerBound) && $0.contains(window.upperBound) } ?? true }
        .sorted { $0.lowerBound < $1.lowerBound }
        return windows.isEmpty ? nil : Array(windows.prefix(8))
    }

    // MARK: - From an earlier run (plan 68 T5)

    /// A value taken from an earlier run: which parameter, the value, and the run.
    struct FromRun: Equatable {
        let parameter: String
        let value: JSONValue
        let run: String
    }

    /// Fills each parameter suggested from a run with that run's value, for
    /// the selected spectrum (`fromRuns`); clears one that has none now.
    static func suggestFromRuns(_ descriptor: AnalysisDescriptor, _ viewer: SpecViewerModel, _ model: AnalysisInspectorModel,
                                projects: SpecProjectStore) async {
        let found = await fromRuns(descriptor, for: viewer.selected, band: viewer.selectedBand, in: projects)
        // Overtaken — another spectrum, band or project: what was found is not for the form now.
        guard !Task.isCancelled else { return }
        for parameter in descriptor.parameters {
            guard case .fromRun? = parameter.suggested else { continue }
            let taken = found.first { $0.parameter == parameter.name }
            model.suggest(taken?.value, for: parameter, in: descriptor.id, from: taken?.run)
        }
    }

    /// The values `descriptor`'s parameters take from earlier runs for
    /// `source` over `band`, each by its rule (`RunValueRule`): the run that
    /// made it, when it is that analysis's product, else — for a value of a
    /// spectrum without usable errors only — the latest run of that analysis
    /// in the open project on it, by identity and choice. Never another
    /// source's. What the form fills, and an analysis tool takes when not given.
    static func fromRuns(_ descriptor: AnalysisDescriptor, for source: SpecSource?, band: AnalysisBand?,
                         in projects: SpecProjectStore) async -> [FromRun] {
        guard let source, let spectrum = source.spectrum else { return [] }
        var runs: [String: (run: AnalysisRun, made: Bool)?] = [:]
        var found: [FromRun] = []
        for parameter in descriptor.parameters {
            guard case .fromRun(let analysis, let key, let rule)? = parameter.suggested else { continue }
            if runs[analysis] == nil { runs[analysis] = .some(await suggestingRun(of: analysis, for: source, in: projects)) }
            guard let (run, made) = runs[analysis] ?? nil, let measured = run.envelope.values[key] else { continue }
            switch rule {
            case .onItsProduct:
                guard made else { continue }
            case .withoutErrors:
                guard !spectrum.hasUsableErrors(over: band.flatMap { $0.range(in: spectrum.spectralUnit) }) else { continue }
            }
            let value: JSONValue
            if case .integer = parameter.kind {
                guard let whole = Int(exactly: measured.value.rounded()) else { continue }
                value = .int(whole)
            } else {
                value = .double(measured.value)
            }
            found.append(FromRun(parameter: parameter.name, value: value, run: run.id))
        }
        return found
    }

    /// The run of `analysis` a value is taken from for `source`, and whether
    /// it made `source`; nil when there is none for it.
    static func suggestingRun(of analysis: String, for source: SpecSource, in projects: SpecProjectStore) async -> (run: AnalysisRun, made: Bool)? {
        guard let project = projects.open?.project else { return nil }
        // Another analysis's product has runs of its own, looked for below.
        if let product = source.spectrum?.provenance.run, product.analysis == analysis {
            return await projects.run(id: product.run).map { ($0, true) }
        }
        let entries = project.runs.filter { $0.analysis == analysis && $0.failure == nil && $0.sources == [source.identity] }
            .sorted { $0.finishedAt > $1.finishedAt }
        for entry in entries {
            guard let run = await projects.run(id: entry.id) else { continue }
            if run.inputs.first?.choice == source.chosen { return (run, false) }
        }
        return nil
    }

    // MARK: - Form readiness, setup and run

    /// What the form still lacks, said; nil when it can run.
    static func missing(_ descriptor: AnalysisDescriptor, _ viewer: SpecViewerModel, _ model: AnalysisInspectorModel,
                        _ problems: [String: AnalysisParameter.Problem], projects: SpecProjectStore) -> String? {
        let inputs = descriptor.inputs
        if inputs.data == .spectrum, inputs.count.upperBound == 1 {
            if viewer.selected == nil { return String(localized: "Open a spectrum to run it on.") }
        } else {
            let ids = AppState.openSources(of: inputs.data, in: viewer).map(\.id)
            let chosen = model.sources(of: descriptor.id, among: ids, upTo: inputs.count.upperBound,
                                       defaults: Self.defaultSources(for: descriptor, in: viewer))
            if !inputs.count.contains(chosen.count) {
                return String(localized: "Tick the sources to run it on: \(Self.takes(inputs).lowercased()).")
            }
        }
        // A run is kept in a project, and none is made for it (plan 67 D3): Run waits for one.
        if projects.open == nil { return String(localized: "Create or open a project to keep this run in.") }
        if descriptor.inputs.band == .required, viewer.display.band == nil {
            return String(localized: "Select the band to work in: drag with Select Band, or ⌘-drag.")
        }
        if !problems.isEmpty { return String(localized: "Some values are not ones it takes: see above.") }
        return nil
    }

    /// What the form sets up (plan 59 0.1): the spectrum selected, or the
    /// sources ticked; the band selected; the values set — typed, never as a
    /// tool's arguments.
    static func setup(_ descriptor: AnalysisDescriptor, _ state: AppState) -> AnalysisSetup {
        let viewer = state.analysisWorkspace
        let model = state.analyses.inspector
        let inputs = descriptor.inputs
        let open = AppState.openSources(of: inputs.data, in: viewer)
        let sources: [AppState.OpenSource]
        if inputs.data == .spectrum, inputs.count.upperBound == 1 {
            sources = open.filter { $0.id == viewer.selected?.id }
        } else {
            sources = model.sources(of: descriptor.id, among: open.map(\.id), upTo: inputs.count.upperBound,
                                    defaults: Self.defaultSources(for: descriptor, in: viewer))
                .compactMap { id in open.first { $0.id == id } }
        }
        // Typed in the unit shown, set up in the unit runs are (plan 68 D2): the tools' one rule.
        return AnalysisSetup(descriptor: descriptor, sources: sources,
                             band: model.usesBand(descriptor) ? viewer.selectedBand : nil,
                             parameters: AnalysisSetup.inRunUnit(model.parameters(of: descriptor.id, in: viewer.shownSpectralUnit),
                                                                 of: descriptor, viewer: viewer),
                             selected: viewer.selectedBand, parametersUnit: viewer.runSpectralUnit?.machine)
    }

    /// Pressed, Run always runs (the person, 2026-11-10: it showed an earlier
    /// result instead, and looked as if nothing happened); earlier runs are
    /// in the runs table. An assistant's call may reuse one.
    static let runsAgain = true

    /// What Run sends, or why it cannot, said as the form says it: what the
    /// form lacks, else the core's refusal.
    static func request(_ descriptor: AnalysisDescriptor, _ state: AppState) async throws -> AnalysisRequest {
        let model = state.analyses.inspector
        if let missing = missing(descriptor, state.analysisWorkspace, model, model.problems(of: descriptor), projects: state.projectSession.projects) ?? refused(setup(descriptor, state), in: model) {
            throw Problem(.refused, missing, retry: false)
        }
        return try await state.analysisRequest(setup(descriptor, state))
    }

    /// Why the run, as `setup` has it, can find nothing (plan 65), in the
    /// person's words; nil when it can run.
    static func refused(_ setup: AnalysisSetup, in model: AnalysisInspectorModel) -> String? {
        model.refusals(of: setup).first.map { Analyses.said($0, analysis: setup.descriptor.id) }
    }

    /// Smart default selection for multi-source spectrum analyses (U1b):
    /// keeps sources compatible with the selected spectrum's axis kind (never
    /// mixing velocity with wavelength/frequency), excludes derived baseline
    /// products unless one is selected, and prefers same-object spectra when
    /// at least `count.lowerBound` match.
    static func defaultSources(for descriptor: AnalysisDescriptor, in viewer: SpecViewerModel) -> [UUID]? {
        guard descriptor.inputs.data == .spectrum, descriptor.inputs.count.upperBound > 1 else { return nil }
        // One still loading, or that could not be read, has no axis to match.
        let open = viewer.sources.filter { $0.spectrum != nil }
        guard let selected = viewer.selected, selected.spectrum != nil else { return open.map(\.id) }
        let wantVelocity = selected.spectrum?.spectralUnit.dimension == .velocity
        let selectedIsDerived = selected.spectrum?.provenance.run != nil
        let axisCompatible = open.filter { ($0.spectrum?.spectralUnit.dimension == .velocity) == wantVelocity }
        let rawCompatible = selectedIsDerived ? axisCompatible : axisCompatible.filter { $0.spectrum?.provenance.run == nil }
        let pool = rawCompatible.count >= descriptor.inputs.count.lowerBound ? rawCompatible : axisCompatible
        let sameTitle = pool.filter { $0.title == selected.title }
        if sameTitle.count >= descriptor.inputs.count.lowerBound {
            return sameTitle.map(\.id)
        }
        // Fewer than it takes: the form asks for more, rather than mix axes.
        return pool.map(\.id)
    }

    /// Run, as pressed: the form's request, run again even when kept.
    static func run(_ descriptor: AnalysisDescriptor, in state: AppState) {
        state.analyses.inspector.start {
            let request = try await Self.request(descriptor, state)
            return try await state.analyses.run(request, rerun: Self.runsAgain)
        }
    }
}

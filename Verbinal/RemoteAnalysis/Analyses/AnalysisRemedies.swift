// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// A tool call, as an answer gives it for an assistant to make.
struct AnalysisToolCall: Codable, Equatable, Sendable {
    let tool: String
    let arguments: [String: JSONValue]
    /// The unit its `band` and spectral values are written in: the one
    /// Remote Analysis shows now, as the tool takes them. A radio line's
    /// band read 1300268–1300550 with nothing saying nm (QA 79, 79-P-5).
    var unit: String? = nil

    /// What `unit` says of a call with `arguments`: the unit shown, when it
    /// gives a band or a value on the spectral axis.
    @MainActor
    static func unit(of arguments: [String: JSONValue], _ descriptor: AnalysisDescriptor, in viewer: SpecViewerModel) -> String? {
        guard arguments["band"] != nil || descriptor.givesSpectralValues(arguments) else { return nil }
        return viewer.shownSpectralUnit?.label
    }
}

/// A remedy as the person presses it and as an assistant is told to make it
/// (plan 59 M3): one reading of each kind of change, in two forms — applied
/// to the Inspector's form, or given as the calls that apply it. The parity
/// guardrail holds both to every kind (`AnalysisRemedy.Kind`).
@MainActor
enum AnalysisRemedies {
    /// Applies `remedy` to `descriptor`'s form in `state`: the parameters,
    /// the band, the facts said, the sources ticked. Answers whether it runs
    /// again at once, which the caller then does.
    @discardableResult
    static func apply(_ remedy: AnalysisRemedy, to descriptor: AnalysisDescriptor, in state: AppState) -> Bool {
        let model = state.analyses.inspector
        let viewer = state.analysisWorkspace
        model.follow(viewer.shownSpectralUnit)
        for (name, value) in (remedy.set ?? [:]).sorted(by: { $0.key < $1.key }) {
            guard let parameter = descriptor.parameter(name) else { continue }
            model.set(value, for: parameter, in: descriptor.id)
        }
        switch remedy.band {
        case nil: break
        case .whole:
            // The whole spectrum by the band row's choice; the band stays selected on the plot (plan 59 2.8).
            model.setUsesBand(false, in: descriptor.id)
        case .band(let band):
            // One that cannot be shown is not run on whatever band is selected instead.
            if let unit = viewer.shownSpectralUnit, let range = band.range(in: unit) {
                viewer.display.band = range
                model.setUsesBand(true, in: descriptor.id)
            }
        }
        for change in remedy.facts ?? [] {
            if let id = viewer.sourceID(identity: change.source) { viewer.say(change.facts, of: id) }
        }
        if let left = remedy.leaveOut, !left.isEmpty {
            let open = AppState.openSources(of: descriptor.inputs.data, in: viewer)
            let most = descriptor.inputs.count.upperBound
            let defaults = AnalysisInspector.defaultSources(for: descriptor, in: viewer)
            for source in open where left.contains(source.identity) {
                model.tick(source.id, false, in: descriptor.id, among: open.map(\.id), upTo: most, defaults: defaults)
            }
        }
        model.chosen = descriptor.id
        return remedy.run
    }

    /// The calls that apply `remedy` to `setup`, as an assistant makes them:
    /// what is said of a source first (`set_analysis_source_facts`), then the
    /// analysis itself with its arguments changed — which runs it. The whole
    /// spectrum is no band given (plan 59 A9).
    static func calls(_ remedy: AnalysisRemedy, for setup: AnalysisSetup, in viewer: SpecViewerModel) -> [AnalysisToolCall] {
        var calls: [AnalysisToolCall] = []
        for change in remedy.facts ?? [] {
            guard let id = viewer.sourceID(identity: change.source) else { continue }
            calls.append(AnalysisToolCall(tool: AnalysisViewTools.setFacts.name,
                                          arguments: SetSpectrumFactsTool.arguments(source: id, change.facts)))
        }
        var arguments = setup.toolArguments(in: viewer)
        for (name, value) in remedy.set ?? [:] { arguments[name] = value }
        switch remedy.band {
        case nil: break
        case .whole:
            arguments["band"] = nil
        case .band(let band):
            arguments["band"] = AnalysisSetup.toolBand(band, in: viewer)
        }
        if let left = remedy.leaveOut, !left.isEmpty {
            let kept = setup.sources.filter { !left.contains($0.identity) }.map { JSONValue.string($0.id.uuidString) }
            arguments["sources"] = .array(kept)
        }
        calls.append(AnalysisToolCall(tool: setup.descriptor.id, arguments: arguments,
                                      unit: AnalysisToolCall.unit(of: arguments, setup.descriptor, in: viewer)))
        return calls
    }
}

extension SpectralUnit {
    /// A unit as a run keeps it: by its name, or by its id.
    static func written(_ text: String) -> SpectralUnit? { parse(text) ?? unit(withID: text) }
}

extension AnalysisSetup {
    /// The arguments an analysis tool would be called with for this setup:
    /// its sources by id, its band in the unit Remote Analysis shows, and what
    /// was set — "Change and run again" and every remedy's tool form.
    @MainActor
    func toolArguments(in viewer: SpecViewerModel) -> [String: JSONValue] {
        Self.toolArguments(parameters, of: descriptor, from: parametersSpectralUnit ?? viewer.runSpectralUnit,
                           sources: sources.map(\.id.uuidString), band: band, viewer: viewer)
    }

    /// A tool's arguments: `values`, on the spectral axis in `unit`, the sources by their keys and the band.
    @MainActor
    static func toolArguments(_ values: [String: JSONValue], of descriptor: AnalysisDescriptor, from unit: SpectralUnit?,
                              sources: [String], band: AnalysisBand?, viewer: SpecViewerModel) -> [String: JSONValue] {
        // A tool takes its spectral values in the unit shown, as the form does (plan 68 D2).
        var arguments = inShownUnit(values, of: descriptor, from: unit, viewer: viewer)
        let inputs = descriptor.inputs
        if inputs.data == .spectrum, inputs.count.upperBound == 1 {
            if let source = sources.first { arguments["source"] = .string(source) }
        } else {
            arguments["sources"] = .array(sources.map { .string($0) })
        }
        if let band { arguments["band"] = toolBand(band, in: viewer) }
        return arguments
    }

    /// `band` as a tool gives it: `[from, to]` in the unit Remote Analysis shows.
    @MainActor
    static func toolBand(_ band: AnalysisBand, in viewer: SpecViewerModel) -> JSONValue {
        let shown = viewer.shownSpectralUnit
        let from = SpectralUnit.written(band.unit)
        if let shown, let from, shown != from,
           let a = SpectralUnit.convert(band.lower, from: from, to: shown), let b = SpectralUnit.convert(band.upper, from: from, to: shown) {
            return .array([.double(min(a, b)), .double(max(a, b))])
        }
        return .array([.double(band.lower), .double(band.upper)])
    }
}

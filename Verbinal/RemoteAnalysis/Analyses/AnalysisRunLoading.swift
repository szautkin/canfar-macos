// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Foundation
import MCPCore
import VerbinalKit

/// A finished run back in the form (plan 59 2.4), to amend and run again —
/// what a result's "Change and Run Again", its warnings' remedies and an
/// earlier run in the list start from: its sources (those still open), its
/// band, the parameters it ran with that differ from their defaults.
@MainActor
enum AnalysisRunLoading {
    /// What of `run` could not come back: its sources no longer open.
    struct Loaded: Equatable {
        let missing: [String]

        /// The missing ones as the person is told of them; nil with none.
        var message: String? {
            missing.isEmpty ? nil : String(localized: "Not open, so not in the form: \(missing.joined(separator: ", ")).")
        }
    }

    /// `input` among the sources open: the same spectrum of its file, else the file.
    static func source(of input: AnalysisInput, among open: [AppState.OpenSource]) -> AppState.OpenSource? {
        open.first { $0.identity == input.identity && (input.choice == nil || $0.choice == input.choice) }
            ?? open.first { $0.identity == input.identity }
    }

    /// Puts `run` in `state`'s Inspector: chosen, its values set, its sources
    /// selected or ticked, its band selected — in the unit shown.
    @discardableResult
    static func load(_ run: AnalysisRun, into state: AppState) -> Loaded? {
        load(run.analysis, inputs: run.inputs, band: run.band, parameters: run.parameters, unit: run.spectralParametersUnit, into: state)
    }

    /// A failed run's request, back in the form (plan 59 2.6).
    @discardableResult
    static func load(_ entry: SpecProject.Run, into state: AppState) -> Loaded? {
        guard let request = entry.request else { return nil }
        let inputs = entry.sources.enumerated().map { index, identity in
            AnalysisInput(identity: identity, name: entry.names?[safe: index] ?? identity,
                          choice: request.choices.indices.contains(index) ? request.choices[index] : nil)
        }
        return load(entry.analysis, inputs: inputs, band: request.band, parameters: request.parameters,
                    unit: request.band?.unit ?? request.parametersUnit, into: state)
    }

    /// `unit`: the unit the run's spectral values are in — its band's, else
    /// the one its record says; they go in the form in the unit shown (plan
    /// 68 T7). A run kept before plan 68 without a band says none: as kept.
    private static func load(_ analysis: String, inputs: [AnalysisInput], band: AnalysisBand?, parameters: [String: JSONValue],
                             unit: String?, into state: AppState) -> Loaded? {
        guard let descriptor = state.analyses.runner.catalog[analysis] else { return nil }
        let viewer = state.analysisWorkspace
        let open = AppState.openSources(of: descriptor.inputs.data, in: viewer)
        let found = inputs.compactMap { source(of: $0, among: open) }
        let missing = inputs.filter { input in !found.contains { $0.identity == input.identity } }.map(\.name)
        let single = descriptor.inputs.data == .spectrum && descriptor.inputs.count.upperBound == 1
        if single, let source = found.first {
            viewer.selectedID = source.id
            if let choice = inputs.first?.choice { viewer.choose(choice, of: source.id) }
        }
        // Selecting clears the band: set it after. With none of its sources open, what is
        // selected is another's, and keeps its own band and ticks.
        if descriptor.inputs.band != .none, !found.isEmpty {
            viewer.display.band = band.flatMap { band in viewer.shownSpectralUnit.flatMap { band.range(in: $0) } }
        }
        let kept = unit.flatMap(SpectralUnit.written)
        let shown = AnalysisSetup.inShownUnit(changed(parameters, of: descriptor), of: descriptor, from: kept, viewer: viewer)
        state.analyses.inspector.load(shown, ticking: single || found.isEmpty ? nil : found.map(\.id),
                                      band: descriptor.inputs.band == .optional ? band != nil : nil, in: descriptor.id,
                                      unit: viewer.shownSpectralUnit)
        return Loaded(missing: missing)
    }

    /// `run`'s setup among the sources open now: what its remedies' tool
    /// forms are made from.
    static func setup(_ run: AnalysisRun, of descriptor: AnalysisDescriptor, in viewer: SpecViewerModel) -> AnalysisSetup {
        let open = AppState.openSources(of: descriptor.inputs.data, in: viewer)
        let sources = run.inputs.compactMap { source(of: $0, among: open) }
        return AnalysisSetup(descriptor: descriptor, sources: sources, band: run.band,
                             parameters: changed(run.parameters, of: descriptor), parametersUnit: run.parametersUnit)
    }

    /// The values that differ from their defaults: what the person had set.
    static func changed(_ parameters: [String: JSONValue], of descriptor: AnalysisDescriptor) -> [String: JSONValue] {
        // Null is an optional left empty (plan 66: moments' rms): not given, so not set.
        parameters.filter { name, value in value != .null && (descriptor.parameter(name).map { $0.defaultValue != value } ?? false) }
    }

    /// `run` as an analysis tool would be called to make it again: its
    /// sources by identity (the one key rule takes them), its band, the
    /// values that differ from their defaults.
    static func toolCall(_ run: AnalysisRun, of descriptor: AnalysisDescriptor, in viewer: SpecViewerModel) -> AnalysisToolCall {
        let arguments = AnalysisSetup.toolArguments(changed(run.parameters, of: descriptor), of: descriptor,
                                                    from: run.spectralParametersUnit.flatMap(SpectralUnit.written),
                                                    sources: run.inputs.map(\.identity), band: run.band, viewer: viewer)
        return AnalysisToolCall(tool: descriptor.id, arguments: arguments,
                                unit: AnalysisToolCall.unit(of: arguments, descriptor, in: viewer))
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

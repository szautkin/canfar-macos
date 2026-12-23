// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import MCPCore
import SwiftUI
import VerbinalKit

/// What a result is of (plan 59 2.2, U3): its sources as the person tells
/// them apart, its band or the whole spectrum, the values set that differ
/// from their defaults, and what the person said of a source. The form above
/// may show another band by now; this says the run's own.
struct AnalysisResultOf: View {
    let run: AnalysisRun
    let descriptor: AnalysisDescriptor
    let names: [String]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 3) {
            row(String(localized: "Of"), names.joined(separator: "; "))
            if descriptor.inputs.band != .none { row(String(localized: "Band"), Self.band(run.band)) }
            let set = Self.set(run, descriptor)
            if !set.isEmpty { row(String(localized: "Set"), set) }
            let said = Self.said(run, names: names)
            if !said.isEmpty { row(String(localized: "You said"), said) }
        }
        .font(.caption)
        .textSelection(.enabled)
        .accessibilityElement(children: .combine)
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(value).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The run's sources as the person tells them apart: an open one by its
    /// title and its list line, another by its file's name.
    @MainActor
    static func names(_ run: AnalysisRun, in viewer: SpecViewerModel) -> [String] {
        let open = AnalysisDescriptor.DataKind.allCases.flatMap { AppState.openSources(of: $0, in: viewer) }
        return run.inputs.map { input in
            AnalysisRunLoading.source(of: input, among: open)?.said ?? input.name
        }
    }

    /// "6550–6570 Å", or the whole spectrum.
    static func band(_ band: AnalysisBand?) -> String {
        guard let band else { return String(localized: "The whole spectrum") }
        return "\(MeasuredText.said(band.lower, sigma: nil))–\(MeasuredText.said(band.upper, sigma: nil)) \(MeasuredText.unit(band.unit))"
    }

    /// The values set that differ from their defaults: "Components 2 · Profile Voigt"; one on the
    /// spectral axis with the unit the run was set up in — "Leave out 6545 – 6560 Å" — as a run with
    /// no band says it nowhere else (plan 68 T1).
    static func set(_ run: AnalysisRun, _ descriptor: AnalysisDescriptor) -> String {
        let changed = AnalysisRunLoading.changed(run.parameters, of: descriptor)
        let unit = MeasuredText.unit(run.spectralParametersUnit)
        return descriptor.parameters.compactMap { parameter -> String? in
            guard let value = changed[parameter.name] else { return nil }
            let said = "\(Analyses.said(parameter.title)) \(Self.value(value, of: parameter))"
            let written = if case .fixed(let fixed) = Self.unit(of: parameter) { fixed } else { parameter.isSpectral ? unit : "" }
            return written.isEmpty ? said : "\(said) \(written)"
        }.joined(separator: " · ")
    }

    private static func unit(of parameter: AnalysisParameter) -> AnalysisParameter.Unit {
        switch parameter.kind {
        case .number(let unit, _, _), .numbers(let unit, _), .ranges(let unit, _): unit
        case .integer, .choice, .flag: .none
        }
    }

    static func value(_ value: JSONValue, of parameter: AnalysisParameter) -> String {
        switch (parameter.kind, value) {
        case (.choice(let options, _), .string(let id)): options.first { $0.id == id }.map { Analyses.said($0.title) } ?? id
        case (.flag, .bool(let on)): on ? String(localized: "on") : String(localized: "off")
        default: AnalysisParameterField.text(value)
        }
    }

    /// What the person said of each source the run took (plan 59 M4).
    static func said(_ run: AnalysisRun, names: [String]) -> String {
        zip(run.inputs, names).compactMap { input, name -> String? in
            guard let facts = input.facts, !facts.isEmpty else { return nil }
            var words: [String] = []
            if let medium = facts.medium { words.append(medium.said) }
            if let unit = facts.spectralUnit { words.append(SpectralUnit.unit(withID: unit)?.label ?? unit) }
            if let frame = facts.frame { words.append(frame.said) }
            if facts.magnitudes == .ab { words.append(String(localized: "AB magnitudes")) }
            return "\(name): \(words.joined(separator: ", "))"
        }.joined(separator: "; ")
    }
}

// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import SwiftUI
import VerbinalKit

/// What a source is and how it was read: the observation, the spectrum's
/// units and size, what the file did not say and was taken — every
/// assumption in sight (plan 55: provenance) — and, when the file offers
/// several, which spectrum is shown.
struct SpecSourceDetail<Extra: View>: View {
    let source: SpecSource
    /// A row of `extra` brought into sight when it changes — the mark
    /// picked out on the plot or stepped to.
    var focus: String?
    let choose: (String) -> Void
    /// What the person says of the source (plan 59 M4): the facts it keeps.
    let say: (SourceFacts) -> Void
    /// What follows the source's facts — its marks.
    @ViewBuilder var extra: Extra

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    if source.choices.count > 1 { choicePicker }
                    if let spectrum = source.spectrum {
                        facts(spectrum)
                        SpecSourceFactsSection(source: source, say: say)
                        // What the facts above say already, they say with its why.
                        let shownWithFacts = Set(source.asRead?.provenance.taken.values.map { $0 } ?? [])
                        let others = spectrum.provenance.assumptions.filter { !shownWithFacts.contains($0) }
                        if !others.isEmpty { assumptions(others) }
                    }
                    extra
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: focus) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(source.title).font(.title3.bold()).textSelection(.enabled)
            Text(source.url.lastPathComponent).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }

    private var choicePicker: some View {
        Picker("Spectrum", selection: Binding(get: { source.chosen }, set: { choose($0) })) {
            ForEach(source.choices) { Text($0.name).tag($0.id) }
        }
        .frame(maxWidth: 420)
        .pointable("spec.choice")
    }

    private func facts(_ spectrum: Spectrum1D) -> some View {
        let o = spectrum.observation
        return Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
            row("Read as", "\(spectrum.provenance.reader) — \(spectrum.provenance.detail)")
            if let run = spectrum.provenance.run { row("Made by", run.said) }
            row("Points", spectrum.segments.count == 1 ? spectrum.pointCount.formatted()
                : String(localized: "\(spectrum.pointCount) in \(spectrum.segments.count) segments"))
            if let range = spectrum.spectralRange {
                row("Range", "\(range.lowerBound.formatted(.number.precision(.significantDigits(6))))–\(range.upperBound.formatted(.number.precision(.significantDigits(6)))) \(spectrum.spectralUnit.label)")
            }
            row("Flux", spectrum.fluxUnitText.flatMap { $0 == spectrum.fluxUnit.label ? nil : "\(spectrum.fluxUnit.label) (\($0))" }
                ?? spectrum.fluxUnit.label)
            // A radio line, and the rest a velocity axis is from (plan 64).
            if let line = o.line { row("Line", line) }
            if let rest = Self.rest(o) { row("Rest", rest) }
            row("Uncertainty", spectrum.hasUncertainty ? String(localized: "From the file") : String(localized: "None in the file"))
            if let instrument = o.instrument { row("Instrument", [o.telescope, instrument].compactMap { $0 }.joined(separator: " · ")) }
            if let date = o.dateObs { row("Observed", date) }
            if let r = o.resolvingPower { row("Resolving power", "R = \(Int(r).formatted())") }
        }
        .font(.callout)
        .textSelection(.enabled)
    }

    /// The rest the file names: "230.538 GHz", "656.461 nm".
    static func rest(_ o: Spectrum1D.Observation) -> String? {
        let f = FloatingPointFormatStyle<Double>.number.precision(.significantDigits(1...9)).grouping(.never)
        if let hz = o.restFrequency { return "\((hz / 1e9).formatted(f)) GHz" }
        return o.restWavelength.map { "\(($0 * 1e9).formatted(f)) nm" }
    }

    private func row(_ label: LocalizedStringKey, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            Text(value)
        }
    }

    private func assumptions(_ items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Taken, as the file does not say", systemImage: "info.circle")
                .font(.callout.bold())
            ForEach(items, id: \.self) { Text("• \($0)").font(.callout).textSelection(.enabled) }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

}

extension Spectrum1D.Medium {
    /// Where the wavelengths are measured, as the person reads it.
    var said: String {
        switch self {
        case .vacuum: String(localized: "In vacuum")
        case .air: String(localized: "In air")
        case .unknown: String(localized: "Air or vacuum: not said")
        }
    }
}

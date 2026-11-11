// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Charts
import SwiftUI
import VerbinalKit

/// A run's data and what it drew through them (plan 55 2.6, 2.9.3): the
/// data as points, the line over them — a fit's model, a continuum — and
/// beneath, on the same axis, what is left — the residuals about 0, the
/// normalized spectrum about 1 — the Inspector's, in the screen's colours,
/// and a figure's, in its ink.
struct AnalysisFitChart: View {
    let drawn: Drawn
    /// Axis titles: "Wavelength (Angstrom)", "Flux (…)"; none on screen.
    var xTitle: String?
    var yTitle: String?
    var look = Look.screen
    var height: CGFloat = 150
    var residualHeight: CGFloat = 70

    struct Look {
        let data: Color
        let model: Color
        /// Axis labels and the zero line; nil: the system's.
        let axis: Color?
        let grid: Color?
        let font: Font?

        static let screen = Look(data: .gray, model: .accentColor, axis: nil, grid: nil, font: nil)

        static func figure(_ ink: FigureInk) -> Look {
            Look(data: ink.secondary, model: Color(red: 0.84, green: 0.25, blue: 0.20), axis: ink.secondary,
                 grid: ink.line, font: ink.font(9))
        }
    }

    /// What a run's chart draws.
    struct Drawn: Equatable {
        /// The line through the data: a model, a continuum.
        let line: AnalysisEnvelope.Series
        /// The data as points, when the run gave them.
        let data: AnalysisEnvelope.Series?
        /// What is left beneath, and the value it is about; nil for a run
        /// that leaves nothing — a stack.
        let below: AnalysisEnvelope.Series?
        let reference: Double
        /// For VoiceOver: what the two charts show.
        let upperSaid: LocalizedStringKey
        let belowSaid: LocalizedStringKey
        /// The flux and the values beneath shown, when not all of them: a
        /// continuum's chart is scaled to the continuum, its strong lines
        /// running off the top — else they flatten what it is about.
        var upperDomain: ClosedRange<Double>?
        var belowDomain: ClosedRange<Double>?
        /// Axis titles of a chart that is not of the spectrum's axes; they
        /// show on screen too, where nothing else would say what they are.
        var xSaid: String?
        var ySaid: String?
        /// The data's points: small among thousands, large for a few epochs.
        var pointSize: CGFloat = 6
        /// Whether the line stops at a gap in its points rather than crossing it.
        var breaksAtGaps = false
    }

    /// What there is to draw: a fit's model and residuals (the data their
    /// sum), or a continuum and the normalized spectrum (the data the run's
    /// own flux); nil for neither.
    static func drawable(_ envelope: AnalysisEnvelope) -> Drawn? {
        let series = envelope.series
        if let model = series["model"], let residuals = series["residuals"], spans(model.x) {
            let data = model.x == residuals.x
                ? AnalysisEnvelope.Series(x: model.x, y: zip(model.y, residuals.y).map(+)) : nil
            return Drawn(line: model, data: data, below: residuals, reference: 0,
                         upperSaid: "The data and the fitted model", belowSaid: "The residuals")
        }
        if let continuum = series["continuum"], let normalized = series["normalized"], spans(continuum.x) {
            let data = series["flux"]
            return Drawn(line: continuum, data: data, below: normalized, reference: 1,
                         upperSaid: "The data and its continuum", belowSaid: "The normalized spectrum",
                         upperDomain: bulk(continuum.y + (data?.y ?? []), including: continuum.y),
                         belowDomain: bulk(normalized.y, including: [1]))
        }
        if let velocities = series["velocities"], let correlation = series["ccf"] {
            // Three epochs or more: how the velocity moves. Two: a line
            // between two points says less than their correlation does.
            if velocities.x.count >= 3, spans(velocities.x) {
                let timed = (velocities.x.min() ?? 0) > 1000
                return Drawn(line: velocities, data: velocities, below: nil, reference: 0,
                             upperSaid: "Velocity against time", belowSaid: "",
                             upperDomain: padded(velocities.y),
                             xSaid: timed ? String(localized: "Time (MJD)") : String(localized: "Epoch"),
                             ySaid: String(localized: "Velocity against the first (km/s)"), pointSize: 40)
            }
            if spans(correlation.x) {
                return Drawn(line: correlation, data: nil, below: nil, reference: 0,
                             upperSaid: "The correlation with the first", belowSaid: "",
                             xSaid: String(localized: "Velocity (km/s)"), ySaid: String(localized: "Correlation"))
            }
        }
        if let match = series["match"], let spectrum = series["spectrum"], spans(match.x) {
            return Drawn(line: match, data: spectrum, below: nil, reference: 0,
                         upperSaid: "The spectrum and the template at this redshift", belowSaid: "",
                         upperDomain: bulk(match.y + spectrum.y, including: match.y),
                         xSaid: String(localized: "Rest wavelength (Å)"), ySaid: String(localized: "Flux, continuum taken off"),
                         pointSize: 2, breaksAtGaps: true)
        }
        if let stack = series["stack"], spans(stack.x) {
            return Drawn(line: stack, data: nil, below: nil, reference: 0,
                         upperSaid: "The stacked spectrum", belowSaid: "",
                         upperDomain: bulk(stack.y, including: []))
        }
        return nil
    }

    /// Where most of `values` lie — from the 2nd to the 98th percentile —
    /// widened to hold `including` and a margin; nil when that is all of them.
    static func bulk(_ values: [Double], including: [Double]) -> ClosedRange<Double>? {
        let sorted = values.filter(\.isFinite).sorted()
        guard sorted.count >= 10, let first = sorted.first, let last = sorted.last else { return nil }
        let low = min(sorted[Int(Double(sorted.count - 1) * 0.02)], including.filter(\.isFinite).min() ?? .infinity)
        let high = max(sorted[Int(Double(sorted.count - 1) * 0.98)], including.filter(\.isFinite).max() ?? -.infinity)
        let margin = max((high - low) * 0.15, abs(high) * 1e-6, 1e-12)
        let domain = (low - margin)...(high + margin)
        return domain.contains(first) && domain.contains(last) ? nil : domain
    }

    /// `values` with room around them, never a domain of no height.
    private static func padded(_ values: [Double]) -> ClosedRange<Double>? {
        guard let low = values.filter(\.isFinite).min(), let high = values.filter(\.isFinite).max() else { return nil }
        let margin = max((high - low) * 0.15, 0.1)
        return (low - margin)...(high + margin)
    }

    /// Which piece of a line each point is on: a step far wider than the
    /// usual one, where bands were left out, starts the next piece.
    static func pieces(_ x: [Double]) -> [Int] {
        let steps = zip(x.dropFirst(), x).map(-)
        guard !steps.isEmpty, case let usual = steps.sorted()[steps.count / 2], usual > 0 else { return x.map { _ in 0 } }
        var piece = 0
        return [0] + steps.map { step in
            if step > 8 * usual { piece += 1 }
            return piece
        }
    }

    private static func spans(_ x: [Double]) -> Bool {
        guard let low = x.min(), let high = x.max() else { return false }
        return low < high
    }

    var body: some View {
        let line = drawn.line
        let low = line.x.min() ?? 0, high = line.x.max() ?? 1
        let pieces = drawn.breaksAtGaps ? Self.pieces(line.x) : line.x.map { _ in 0 }
        VStack(spacing: 4) {
            Chart {
                if let data = drawn.data {
                    ForEach(data.x.indices, id: \.self) { index in
                        PointMark(x: .value("x", data.x[index]), y: .value("flux", data.y[index]))
                            .symbolSize(drawn.pointSize)
                            .foregroundStyle(look.data)
                    }
                }
                ForEach(line.x.indices, id: \.self) { index in
                    LineMark(x: .value("x", line.x[index]), y: .value("model", line.y[index]),
                             series: .value("piece", pieces[index]))
                        .foregroundStyle(look.model)
                }
            }
            // The band's own range, not from zero: the line fills the chart.
            .chartXScale(domain: low...high)
            .scaled(to: drawn.upperDomain)
            // With nothing beneath, its own x axis is labelled.
            .chartXAxis { axis(labels: drawn.below == nil) }
            .chartYAxis { axis(labels: true, leading: true) }
            .chartYAxisLabel(position: .leading) { title(drawn.ySaid ?? yTitle) }
            .chartXAxisLabel(position: .bottom, alignment: .center) { title(drawn.below == nil ? drawn.xSaid ?? xTitle : nil) }
            .frame(height: height)
            .accessibilityLabel(Text(drawn.upperSaid))
            if let below = drawn.below {
                Chart {
                    RuleMark(y: .value("reference", drawn.reference)).foregroundStyle(look.axis ?? Color.secondary.opacity(0.5))
                    ForEach(below.x.indices, id: \.self) { index in
                        PointMark(x: .value("x", below.x[index]), y: .value("below", below.y[index]))
                            .symbolSize(6)
                            .foregroundStyle(look.data)
                    }
                }
                .scaled(to: drawn.belowDomain)
                .chartXScale(domain: low...high)
                .chartXAxis { axis(labels: true) }
                .chartYAxis { axis(labels: true, leading: true) }
                .chartXAxisLabel(position: .bottom, alignment: .center) { title(xTitle) }
                .frame(height: residualHeight)
                .accessibilityLabel(Text(drawn.belowSaid))
            }
        }
    }

    @AxisContentBuilder
    private func axis(labels: Bool, leading: Bool = false) -> some AxisContent {
        AxisMarks(position: leading ? .leading : .bottom) { _ in
            if let grid = look.grid { AxisGridLine().foregroundStyle(grid) } else { AxisGridLine() }
            if let axis = look.axis { AxisTick().foregroundStyle(axis) } else { AxisTick() }
            if labels {
                if let axis = look.axis, let font = look.font {
                    AxisValueLabel().foregroundStyle(axis).font(font)
                } else {
                    AxisValueLabel()
                }
            }
        }
    }

    @ViewBuilder
    private func title(_ text: String?) -> some View {
        if let text {
            Text(text).font(look.font ?? .caption).foregroundStyle(look.axis ?? .secondary)
        }
    }
}

private extension View {
    /// The y axis over `domain`, what is outside clipped; else what the
    /// values need, from their own range rather than from zero.
    @ViewBuilder
    func scaled(to domain: ClosedRange<Double>?) -> some View {
        if let domain {
            chartYScale(domain: domain).chartPlotStyle { $0.clipped() }
        } else {
            chartYScale(domain: .automatic(includesZero: false))
        }
    }
}

/// A run as a publication figure (plan 55 2.9.3b): its data, model and
/// residuals on the plate every viewer's figure has, with what made it —
/// the analysis and version, the run, the band, every value it ran with —
/// and what it found, each value with its σ and unit.
struct AnalysisFigure: View {
    let run: AnalysisRun
    let descriptor: AnalysisDescriptor
    let style: FigureStyle

    static let width: CGFloat = 720

    var body: some View {
        let ink = style.ink
        FigurePlate(title: Self.title(run, descriptor), lines: [Analyses.said(descriptor.method)],
                    file: run.inputs.map(\.name).joined(separator: ", "), made: FigureAttribution.made(run.finishedAt),
                    legend: Self.legend(run, descriptor), source: nil, ink: ink, annotate: style.annotate, width: Self.width) {
            if let drawn = AnalysisFitChart.drawable(run.envelope) {
                AnalysisFitChart(drawn: drawn,
                                 xTitle: (Self.unit(of: .spectral, run, descriptor) ?? run.band?.unit).map(Self.axisTitle),
                                 yTitle: Self.unit(of: .flux, run, descriptor).map { String(localized: "Flux (\(Self.said(unit: $0)))") },
                                 look: .figure(ink), height: 300, residualHeight: 110)
                    .padding(16)
            }
        }
        .environment(\.colorScheme, style.theme == .dark ? .dark : .light)
    }

    /// A unit as people write it — "Å", "erg s⁻¹ cm⁻² Å⁻¹" — when Verbinal
    /// knows it; as the run wrote it otherwise.
    static func said(unit: String) -> String {
        SpectralUnit.parse(unit)?.label ?? FluxUnit.parse(unit)?.label ?? unit
    }

    /// "Wavelength (Å)", "Frequency (GHz)": the axis by what its unit measures.
    static func axisTitle(_ unit: String) -> String {
        guard let parsed = SpectralUnit.parse(unit) else { return String(localized: "Spectral axis (\(unit))") }
        switch parsed.dimension {
        case .wavelength: return String(localized: "Wavelength (\(parsed.label))")
        case .frequency: return String(localized: "Frequency (\(parsed.label))")
        case .energy: return String(localized: "Energy (\(parsed.label))")
        case .wavenumber: return String(localized: "Wavenumber (\(parsed.label))")
        }
    }

    static func title(_ run: AnalysisRun, _ descriptor: AnalysisDescriptor) -> String {
        let source = run.inputs.first?.name ?? ""
        return source.isEmpty ? Analyses.said(descriptor.title) : "\(Analyses.said(descriptor.title)) — \(source)"
    }

    /// The unit of the values of `kind`: the data's axis, or its flux.
    static func unit(of kind: AnalysisDescriptor.ValueUnit, _ run: AnalysisRun, _ descriptor: AnalysisDescriptor) -> String? {
        AnalysisResultTable.keys(run, descriptor).lazy.compactMap { key -> String? in
            let output = descriptor.outputs.first { $0.name == key || ($0.perComponent && key.hasPrefix($0.name + "_")) }
            guard case .value(kind)? = output?.kind else { return nil }
            return run.envelope.values[key]?.unit
        }.first
    }

    /// What made it, then what it found.
    static func legend(_ run: AnalysisRun, _ descriptor: AnalysisDescriptor) -> [(String, String)] {
        var legend: [(String, String)] = [
            (String(localized: "Analysis"), "\(descriptor.id) \(run.version)"),
            (String(localized: "Run ID"), run.id),
        ]
        if let band = run.band {
            legend.append((String(localized: "Band"),
                           "\(AnalysisTools.number(band.lower))–\(AnalysisTools.number(band.upper)) \(said(unit: band.unit))"))
        }
        for parameter in descriptor.parameters {
            guard let value = run.parameters[parameter.name], value != .array([]) else { continue }
            // A choice by its title: "Gaussian", not "gaussian".
            if case .choice(let options, _) = parameter.kind, case .string(let id) = value,
               let option = options.first(where: { $0.id == id }) {
                legend.append((Analyses.said(parameter.title), Analyses.said(option.title)))
            } else {
                legend.append((Analyses.said(parameter.title), AnalysisResultTable.text(value)))
            }
        }
        for row in AnalysisResultView.rows(run, descriptor) {
            legend.append((row.label, [row.said, row.measured.unit.map(said(unit:))].compactMap { $0 }.joined(separator: " ")))
        }
        for output in descriptor.outputs {
            if case .text = output.kind, let text = run.envelope.texts[output.name] {
                legend.append((Analyses.said(output.title), Analyses.said(text)))
            }
        }
        if !run.envelope.env.isEmpty {
            legend.append((String(localized: "Ran with"), AnalysisCodeSheet.environment(run.envelope.env)))
        }
        return legend
    }
}

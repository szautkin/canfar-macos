// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Charts
import SwiftUI
import VerbinalKit

/// A fit's data, model and residuals (plan 55 2.6, 2.9.3): the data as
/// points, the model over them, the residuals beneath on the same axis —
/// the Inspector's, in the screen's colours, and a figure's, in its ink.
struct AnalysisFitChart: View {
    let model: AnalysisEnvelope.Series
    let residuals: AnalysisEnvelope.Series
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

    /// Whether there is anything to draw.
    static func drawable(_ envelope: AnalysisEnvelope) -> (model: AnalysisEnvelope.Series, residuals: AnalysisEnvelope.Series)? {
        guard let model = envelope.series["model"], let residuals = envelope.series["residuals"], !model.x.isEmpty,
              let low = model.x.min(), let high = model.x.max(), low < high else { return nil }
        return (model, residuals)
    }

    var body: some View {
        let low = model.x.min() ?? 0, high = model.x.max() ?? 1
        let together = model.x == residuals.x
        VStack(spacing: 4) {
            Chart {
                if together {
                    ForEach(model.x.indices, id: \.self) { index in
                        PointMark(x: .value("x", model.x[index]), y: .value("flux", model.y[index] + residuals.y[index]))
                            .symbolSize(6)
                            .foregroundStyle(look.data)
                    }
                }
                ForEach(model.x.indices, id: \.self) { index in
                    LineMark(x: .value("x", model.x[index]), y: .value("model", model.y[index]))
                        .foregroundStyle(look.model)
                }
            }
            // The band's own range, not from zero: the line fills the chart.
            .chartXScale(domain: low...high)
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis { axis(labels: false) }
            .chartYAxis { axis(labels: true, leading: true) }
            .chartYAxisLabel(position: .leading) { title(yTitle) }
            .frame(height: height)
            .accessibilityLabel(Text("The data and the fitted model"))
            Chart {
                RuleMark(y: .value("zero", 0)).foregroundStyle(look.axis ?? Color.secondary.opacity(0.5))
                ForEach(residuals.x.indices, id: \.self) { index in
                    PointMark(x: .value("x", residuals.x[index]), y: .value("residual", residuals.y[index]))
                        .symbolSize(6)
                        .foregroundStyle(look.data)
                }
            }
            .chartXScale(domain: low...high)
            .chartXAxis { axis(labels: true) }
            .chartYAxis { axis(labels: true, leading: true) }
            .chartXAxisLabel(position: .bottom, alignment: .center) { title(xTitle) }
            .frame(height: residualHeight)
            .accessibilityLabel(Text("The residuals"))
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
                AnalysisFitChart(model: drawn.model, residuals: drawn.residuals,
                                 xTitle: Self.unit(of: .spectral, run, descriptor).map(Self.axisTitle),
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
            let measured = row.measured
            let value = AnalysisTools.number(measured.value) + (measured.sigma.map { " ± " + AnalysisTools.number($0) } ?? "")
            legend.append((row.label, [value, measured.unit.map(said(unit:))].compactMap { $0 }.joined(separator: " ")))
        }
        if !run.envelope.env.isEmpty {
            legend.append((String(localized: "Ran with"), AnalysisCodeSheet.environment(run.envelope.env)))
        }
        return legend
    }
}

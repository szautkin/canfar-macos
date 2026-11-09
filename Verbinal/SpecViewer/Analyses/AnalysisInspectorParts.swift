// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (C) 2025-2026 Serhii Zautkin

import Charts
import MCPCore
import SwiftUI
import VerbinalKit

/// One parameter of an analysis, as its descriptor types it: a stepper for
/// a whole number in its range, a picker for a choice, a switch for a flag,
/// a field for numbers — its help under it, and what is wrong with it said
/// there (constraints, not errors after the fact).
struct AnalysisParameterField: View {
    let parameter: AnalysisParameter
    /// The spectral unit shown, for a value in the band's unit.
    let unit: SpectralUnit?
    @Binding var value: JSONValue?
    let problem: AnalysisParameter.Problem?
    /// Filled from the selection, not typed: said under it.
    var suggested = false
    /// Moves on with each suggestion, which the field then shows.
    var revision = 0
    @State private var text = ""
    /// The text put in the field, not typed: it leaves the value as it is.
    @State private var shownText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            field
            if suggested {
                Label("From the band's strongest peaks: type others to start elsewhere.", systemImage: "wand.and.stars")
                    .font(.caption2)
                    .foregroundStyle(Color.accentColor)
            }
            Text(Analyses.said(parameter.help)).font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(Self.said(problem)).font(.caption).foregroundStyle(.orange)
            }
        }
        .pointable("spec.analyses.parameter.\(parameter.name)")
        .onAppear { show(value) }
        .onChange(of: revision) { _, _ in show(value) }
    }

    /// Puts `value` in the field without making it the person's.
    private func show(_ value: JSONValue?) {
        let shown = Self.text(value)
        guard shown != text else { return }
        shownText = shown
        text = shown
    }

    /// What the person typed becomes the value; the text put there does not.
    private func typed(_ typed: String, _ parse: (String) -> JSONValue?) {
        guard typed != shownText else { return }
        shownText = nil
        value = parse(typed)
    }

    @ViewBuilder
    private var field: some View {
        let title = Analyses.said(parameter.title)
        switch parameter.kind {
        case .integer(let range, _):
            let current = Self.integer(value) ?? range.lowerBound
            Stepper(value: Binding(get: { current }, set: { value = .int($0) }), in: range) {
                LabeledContent(title) { Text(verbatim: "\(current)").monospacedDigit() }
            }
        case .choice(let options, let fallback):
            Picker(title, selection: Binding(get: { Self.string(value) ?? fallback }, set: { value = .string($0) })) {
                ForEach(options, id: \.id) { Text(Analyses.said($0.title)).tag($0.id) }
            }
        case .flag(let fallback):
            Toggle(title, isOn: Binding(get: { Self.flag(value) ?? fallback }, set: { value = .bool($0) }))
        case .number(let numberUnit, _, _):
            LabeledContent(title) {
                HStack(spacing: 4) {
                    TextField("", text: $text).frame(minWidth: 60, maxWidth: 110).onChange(of: text) { _, new in typed(new, Self.number) }
                    Text(Self.unitText(numberUnit, unit)).foregroundStyle(.secondary).fixedSize()
                }
            }
        case .numbers(let numbersUnit, _):
            LabeledContent(title) {
                HStack(spacing: 4) {
                    // Narrows before the unit after it is cut off.
                    TextField(String(localized: "none"), text: $text)
                        .frame(minWidth: 80, maxWidth: 160)
                        .onChange(of: text) { _, new in typed(new, Self.numbers) }
                    Text(Self.unitText(numbersUnit, unit)).foregroundStyle(.secondary).fixedSize()
                }
            }
        }
    }

    static func said(_ problem: AnalysisParameter.Problem) -> String {
        switch problem {
        case .missing: String(localized: "Needed.")
        case .notA: String(localized: "Not a value it takes.")
        case .outOfRange(let lower, let upper):
            String(localized: "From \(AnalysisTools.number(lower)) to \(AnalysisTools.number(upper)).")
        case .notAnOption: String(localized: "Not one of its choices.")
        case .tooMany(let max): String(localized: "At most \(max).")
        case .unknown: String(localized: "Not one of its values.")
        }
    }

    static func unitText(_ unit: AnalysisParameter.Unit, _ shown: SpectralUnit?) -> String {
        switch unit {
        case .none: ""
        case .spectral: shown?.label ?? ""
        case .fixed(let text): text
        }
    }

    static func integer(_ value: JSONValue?) -> Int? {
        if case .int(let number)? = value { return number }
        return nil
    }

    static func string(_ value: JSONValue?) -> String? {
        if case .string(let text)? = value { return text }
        return nil
    }

    static func flag(_ value: JSONValue?) -> Bool? {
        if case .bool(let flag)? = value { return flag }
        return nil
    }

    /// A typed number; the text itself when it is none, so its check says so.
    static func number(_ typed: String) -> JSONValue? {
        let trimmed = typed.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }
        return Double(trimmed.replacingOccurrences(of: ",", with: ".")).map { .double($0) } ?? .string(trimmed)
    }

    /// Numbers separated by commas or spaces; nothing typed is none.
    static func numbers(_ typed: String) -> JSONValue? {
        let parts = typed.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace })
        if parts.isEmpty { return nil }
        var found: [JSONValue] = []
        for part in parts {
            guard let number = Double(part) else { return .string(typed) }
            found.append(.double(number))
        }
        return .array(found)
    }

    static func text(_ value: JSONValue?) -> String {
        switch value {
        case .double(let number)?: AnalysisTools.number(number)
        case .int(let number)?: "\(number)"
        case .array(let items)?: items.compactMap { item -> String? in
            if case .double(let number) = item { return AnalysisTools.number(number) }
            if case .int(let number) = item { return "\(number)" }
            return nil
        }.joined(separator: ", ")
        default: ""
        }
    }
}

/// A run's result: each value with its σ and unit, the data with its model
/// and the residuals below, its warnings and products.
struct AnalysisResultView: View {
    @Environment(AppState.self) private var appState
    let run: AnalysisRun
    let descriptor: AnalysisDescriptor
    let reused: Bool
    /// The project this run made to be kept in, when none was open (D18).
    var madeProject: SpecProjectStore.Entry?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Result").font(.headline)
                Spacer()
                if descriptor.engine.kind == .canfar {
                    Button { appState.analyses.inspector.showCode(descriptor.id, run: run, at: .python) } label: {
                        Label("Show Code", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .controlSize(.small)
                    .help("This run as Python, its request and its record")
                    .pointable("spec.analyses.result.showCode")
                }
            }
            Text(String(localized: "\(Analyses.said(descriptor.title)) · \(run.finishedAt.formatted(date: .abbreviated, time: .shortened)) · run \(run.id)"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if reused {
                Label("An earlier run of the same data and values, shown again", systemImage: "arrow.uturn.backward.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let madeProject {
                Label(Analyses.said(made: madeProject), systemImage: "folder.badge.plus")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            values
            actions
            chart
            ForEach(run.envelope.warnings, id: \.code) { warning in
                Label(warning.text, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(run.envelope.products.sorted(by: { $0.key < $1.key }), id: \.key) { _, path in
                product(path)
            }
            if let problem {
                Text(problem).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: run.id) { _, _ in copied = false; problem = nil }
    }

    @State private var copied = false
    @State private var problem: String?

    /// Copy Values, and the run's folder — in storage or on this Mac.
    private var actions: some View {
        HStack(spacing: 8) {
            Button(copied ? "Copied" : "Copy Values") { copied = appState.copyValues(of: run) }
                .help("Each value with its σ and unit, tab-separated: a spreadsheet pastes them as a table")
                .pointable("spec.analyses.result.copyValues")
            switch appState.place(of: run) {
            case .storage?:
                Button("Show in Storage") { appState.show(of: run) }
                    .help("The run's folder: its request, its spectrum, its result and its record")
                    .pointable("spec.analyses.result.showInStorage")
            case .mac?:
                Button("Show in Finder") { appState.show(of: run) }
                    .help("The run's record, in its project on this Mac")
                    .pointable("spec.analyses.result.showInFinder")
            case nil:
                EmptyView()
            }
        }
        .controlSize(.small)
    }

    /// A product: its name, saved as a copy where the person chooses, or
    /// shown where it is kept.
    private func product(_ path: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label((path as NSString).lastPathComponent, systemImage: "doc")
                .font(.caption)
                .textSelection(.enabled)
                .help(path)
            if let place = appState.place(of: run) {
                HStack(spacing: 8) {
                    Button("Save a Copy…") {
                        Task {
                            do { _ = try await appState.saveCopy(of: path, of: run) } catch { problem = Problem(error).message }
                        }
                    }
                    .opens("Save a Copy")
                    .pointable("spec.analyses.result.saveProduct")
                    Group {
                        if case .storage = place {
                            Button("Show in Storage") { appState.show(path, of: run) }
                        } else {
                            Button("Show in Finder") { appState.show(path, of: run) }
                        }
                    }
                    .pointable("spec.analyses.result.showProduct")
                }
                .controlSize(.small)
            }
        }
    }

    /// Each value the descriptor declares, a component's in order, as the
    /// kit's tables name them (`AnalysisResultTable.keys`).
    private var rows: [(label: String, measured: AnalysisEnvelope.Measured)] {
        let keys = AnalysisResultTable.keys(run, descriptor)
        let perComponent = descriptor.outputs.filter(\.perComponent)
        let components = Set(keys.compactMap { key in
            perComponent.contains { key.hasPrefix($0.name + "_") } ? key.split(separator: "_").last.map(String.init) : nil
        })
        return keys.compactMap { key -> (label: String, measured: AnalysisEnvelope.Measured)? in
            guard let measured = run.envelope.values[key] else { return nil }
            if let output = perComponent.first(where: { key.hasPrefix($0.name + "_") }) {
                let index = String(key.dropFirst(output.name.count + 1))
                return (components.count > 1 ? "\(Analyses.said(output.title)) \(index)" : Analyses.said(output.title), measured)
            }
            return (descriptor.outputs.first { $0.name == key }.map { Analyses.said($0.title) } ?? key, measured)
        }
    }

    private var values: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    Text(row.label).foregroundStyle(.secondary)
                    Text(AnalysisTools.number(row.measured.value) + (row.measured.sigma.map { " ± " + AnalysisTools.number($0) } ?? ""))
                        .monospacedDigit()
                        .textSelection(.enabled)
                    Text(row.measured.unit ?? "").foregroundStyle(.secondary)
                }
            }
        }
        .font(.callout)
    }

    @ViewBuilder
    private var chart: some View {
        if let model = run.envelope.series["model"], let residuals = run.envelope.series["residuals"], !model.x.isEmpty,
           let low = model.x.min(), let high = model.x.max(), low < high {
            let together = model.x == residuals.x
            Chart {
                if together {
                    ForEach(model.x.indices, id: \.self) { index in
                        PointMark(x: .value("x", model.x[index]), y: .value("flux", model.y[index] + residuals.y[index]))
                            .symbolSize(6)
                            .foregroundStyle(Color.gray)
                    }
                }
                ForEach(model.x.indices, id: \.self) { index in
                    LineMark(x: .value("x", model.x[index]), y: .value("model", model.y[index]))
                        .foregroundStyle(Color.accentColor)
                }
            }
            // The band's own range, not from zero: the line fills the chart.
            .chartXScale(domain: low...high)
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxis { AxisMarks(position: .leading) }
            .frame(height: 150)
            .accessibilityLabel(Text("The data and the fitted model"))
            Chart {
                RuleMark(y: .value("zero", 0)).foregroundStyle(.tertiary)
                ForEach(residuals.x.indices, id: \.self) { index in
                    PointMark(x: .value("x", residuals.x[index]), y: .value("residual", residuals.y[index]))
                        .symbolSize(6)
                        .foregroundStyle(Color.gray)
                }
            }
            .chartXScale(domain: low...high)
            .chartYAxis { AxisMarks(position: .leading) }
            .frame(height: 70)
            .accessibilityLabel(Text("The residuals"))
        }
    }
}

/// The open project's runs, newest first: one picked shows its result. With
/// no project, where runs would be kept, and the way to one.
struct AnalysisRunsSection: View {
    @Environment(AppState.self) private var appState
    let model: AnalysisInspectorModel

    var body: some View {
        let projects = appState.specViewer.projects
        VStack(alignment: .leading, spacing: 6) {
            if let open = projects.open {
                Text(String(localized: "Runs in “\(open.entry.name)”")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                if open.project.runs.isEmpty {
                    Text("None yet. Each run is kept here, its record in runs/<id>/run.json.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(open.project.runs.reversed()) { entry in
                        Button {
                            Task { if let run = await projects.run(id: entry.id) { model.show(run) } }
                        } label: {
                            HStack {
                                Text(AnalysisCatalog.standard[entry.analysis].map { Analyses.said($0.title) } ?? entry.analysis)
                                Spacer()
                                Text(entry.finishedAt.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary)
                            }
                            .font(.callout)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(model.shown?.id == entry.id ? .isSelected : [])
                        .pointableItem(entry.id, whole: true) {
                            Task { if let run = await projects.run(id: entry.id) { model.show(run) } }
                        }
                    }
                }
            } else {
                Text("Runs are kept in a project. With none open, a run on CANFAR makes one, named after the spectrum's target.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("New Project…") { appState.specViewer.newProjectPresented = true }
                    .controlSize(.small)
                    .opens("New Project")
            }
        }
    }
}

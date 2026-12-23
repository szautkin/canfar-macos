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
    /// The spectral unit shown, which a value on the spectral axis is typed in (plan 68 D2).
    let unit: SpectralUnit?
    @Binding var value: JSONValue?
    let problem: AnalysisParameter.Problem?
    /// Filled from the selection or an earlier run, not typed: where from, said under it.
    var suggestion: String?
    /// Moves on with each suggestion, which the field then shows.
    var revision = 0
    @State private var text = ""
    /// The text put in the field, not typed: it leaves the value as it is.
    @State private var shownText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            field
            if let suggestion {
                Label(suggestion, systemImage: "wand.and.stars")
                    .font(.caption2)
                    .foregroundStyle(Color.accentColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(Analyses.said(parameter.help)).font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(Self.said(problem)).font(.caption).foregroundStyle(.orange)
            }
        }
        .pointable("analysis.parameter.\(parameter.name)")
        .onAppear { show(value) }
        .onChange(of: revision) { _, _ in show(value) }
        // Set from elsewhere — a remedy, an assistant — the field follows; what was typed already reads so.
        .onChange(of: value) { _, new in if parsed(text) != new { show(new) } }
    }

    /// `text` as this parameter's field reads it.
    private func parsed(_ text: String) -> JSONValue? {
        switch parameter.kind {
        case .integer: Self.integerValue(text)
        case .number: Self.number(text)
        case .numbers: Self.numbers(text)
        case .ranges: Self.ranges(text)
        case .choice, .flag: nil
        }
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
        case .integer(_, nil) where parameter.optional:
            // A count that may be left out (plan 68 T3: the baseline's channels): typed, empty for none.
            LabeledContent(title) {
                TextField(String(localized: "none"), text: $text).frame(minWidth: 60, maxWidth: 110)
                    .onChange(of: text) { _, new in typed(new, Self.integerValue) }
            }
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
        case .ranges(let rangesUnit, _):
            LabeledContent(title) {
                HStack(spacing: 4) {
                    TextField(String(localized: "none"), text: $text)
                        .frame(minWidth: 100, maxWidth: 180)
                        .onChange(of: text) { _, new in typed(new, Self.ranges) }
                    Text(Self.unitText(rangesUnit, unit)).foregroundStyle(.secondary).fixedSize()
                }
            }
        }
    }

    static func said(_ problem: AnalysisParameter.Problem) -> String {
        switch problem {
        case .missing: String(localized: "Needed.")
        case .notA: String(localized: "Not a value it takes.")
        case .outOfRange(let lower, let upper):
            String(localized: "From \(NumberText.said(lower)) to \(NumberText.said(upper)).")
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
        // Where the point is the decimal, "1,000" is a thousand as likely as one: neither is guessed.
        let grouped = Locale.current.decimalSeparator == "."
            && trimmed.range(of: #"^-?[1-9][0-9]{0,2}(,[0-9]{3})+$"#, options: .regularExpression) != nil
        guard !grouped, let number = finite(trimmed.replacingOccurrences(of: ",", with: ".")) else { return .string(trimmed) }
        return .double(number)
    }

    /// A typed whole number, as one; else as `number` reads it.
    static func integerValue(_ typed: String) -> JSONValue? {
        let read = number(typed)
        if case .double(let number)? = read, let whole = Int(exactly: number) { return .int(whole) }
        return read
    }

    /// "nan" and "inf" are no value to run with, and cannot be kept in a run's record.
    private static func finite(_ text: some StringProtocol) -> Double? {
        Double(text).flatMap { $0.isFinite ? $0 : nil }
    }

    /// Numbers separated by commas or spaces; nothing typed is none.
    static func numbers(_ typed: String) -> JSONValue? {
        let parts = typed.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace })
        if parts.isEmpty { return nil }
        var found: [JSONValue] = []
        for part in parts {
            guard let number = finite(part) else { return .string(typed) }
            found.append(.double(number))
        }
        return .array(found)
    }

    /// Ranges of the axis (plan 66 P2), as the person writes them: "6555–6570, 6580-6590",
    /// "-12 – -4", "20 to 30"; nothing typed is none. A hyphen after a number is the range's,
    /// any other a minus.
    static func ranges(_ typed: String) -> JSONValue? {
        let parts = typed.split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if parts.isEmpty { return nil }
        var found: [JSONValue] = []
        for part in parts {
            var marked = ""
            var previous: Character?
            for character in part {
                let between = character == "–" || character == "—"
                    || (character == "-" && (previous.map { $0.isNumber || $0 == "." } ?? false))
                marked.append(between ? "~" : character)
                if !character.isWhitespace { previous = character }
            }
            let ends = marked.replacingOccurrences(of: " to ", with: "~").split(separator: "~")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard ends.count == 2, let a = finite(ends[0]), let b = finite(ends[1]) else { return .string(typed) }
            found.append(.array([.double(a), .double(b)]))
        }
        return .array(found)
    }

    static func text(_ value: JSONValue?) -> String {
        func number(_ item: JSONValue) -> String? {
            if case .double(let number) = item { return NumberText.said(number) }
            if case .int(let number) = item { return "\(number)" }
            return nil
        }
        switch value {
        case .double(let number)?: return NumberText.said(number)
        case .int(let number)?: return "\(number)"
        // What was typed and is no value stays in the field, to be mended.
        case .string(let typed)?: return typed
        case .array(let items)?: return items.compactMap { item -> String? in
            // A range: its two ends.
            if case .array(let ends) = item, ends.count == 2, let a = number(ends[0]), let b = number(ends[1]) { return "\(a) – \(b)" }
            return number(item)
        }.joined(separator: ", ")
        default: return ""
        }
    }
}

/// A run's result: each value with its σ and unit, the data with its model
/// and the residuals below, its warnings and products.
struct AnalysisResultView: View {
    @Environment(AppState.self) private var appState
    let run: AnalysisRun
    let descriptor: AnalysisDescriptor

    var body: some View {
        // Once a pass: each is a walk of the open sources.
        let names = AnalysisResultOf.names(run, in: appState.analysisWorkspace)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Result").font(.headline)
                Spacer()
                if descriptor.engine.kind == .canfar {
                    Button { appState.analyses.inspector.showCode(descriptor.id, run: run, at: .python) } label: {
                        Label("Show Code", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .controlSize(.small)
                    .help("This run as Python, its request and its record")
                    .pointable("analysis.result.showCode")
                }
            }
            Text(String(localized: "\(Analyses.said(descriptor.title)) · \(run.finishedAt.formatted(date: .abbreviated, time: .shortened)) · run \(run.id)"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            AnalysisResultOf(run: run, descriptor: descriptor, names: names)
            // Its author, as the run keeps it: an assistant's run says so whenever it is shown (2026-11-12).
            if run.by == .assistant || (appState.analyses.inspector.shownByAssistant && appState.analyses.inspector.shown?.id == run.id) {
                Label { Text("Run by an assistant") } icon: { Image.agentRobot.foregroundStyle(.tint) }
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // What the run found doubtful comes first, with what can be done (plan 59 2.1).
            // By place: one code can come twice (a warning per component).
            AnalysisNotesBlock(notes: run.envelope.warnings.enumerated().map { index, warning in
                .init(id: "\(index).\(warning.code)", text: AnalysisWarnings.said(warning, analysis: descriptor.id, names: names),
                      remedies: warning.remedies ?? [])
            }, analysis: descriptor.id, place: "analysis.result.warning") { remedy in
                apply(remedy)
            }
            values(names)
            actions
            chart
            ForEach(run.envelope.products.sorted(by: { $0.key < $1.key }), id: \.key) { key, path in
                product(key, path)
            }
            if let problem, problem.run == run.id {
                Text(problem.text).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onChange(of: run.id) { _, _ in copied = false; problem = nil }
    }

    @State private var copied = false
    /// What went wrong, and with which run: one that fails late says nothing under another's result.
    @State private var problem: (run: String, text: String)?

    private func failed(_ run: String, _ error: any Error) { problem = (run, Problem(error).message) }

    /// A remedy of this run's: its setup back in the form, changed — and run
    /// again when it says so.
    private func apply(_ remedy: AnalysisRemedy) {
        AnalysisRunLoading.load(run, into: appState)
        if AnalysisRemedies.apply(remedy, to: descriptor, in: appState) { AnalysisInspector.run(descriptor, in: appState) }
    }

    /// Change and Run Again, Copy Values, Export, and the run's folder — in
    /// storage or on this Mac. One row where it fits; else Change and Run
    /// Again on its own above the rest: in one row, a 390-point pane cut it
    /// to "Change and R…" and "Show in Stor…" (seen live, 2026-11-12).
    private var actions: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                changeAndRunAgain
                otherActions
            }
            VStack(alignment: .leading, spacing: 6) {
                changeAndRunAgain
                HStack(spacing: 8) { otherActions }
            }
        }
        .controlSize(.small)
    }

    private var changeAndRunAgain: some View {
        Button("Change and Run Again") {
            problem = AnalysisRunLoading.load(run, into: appState)?.message.map { (run.id, $0) }
        }
        .help("This run's sources, band and values back in the form above, to change and run")
        .pointable("analysis.result.changeAndRunAgain")
    }

    @ViewBuilder
    private var otherActions: some View {
        Button(copied ? "Copied" : "Copy Values") { copied = appState.copyValues(of: run) }
            .help("Each value with its σ and unit, tab-separated: a spreadsheet pastes them as a table")
            .pointable("analysis.result.copyValues")
        Button("Export…") { appState.analyses.inspector.exporting = run }
            .help("A figure of the data, the model and the residuals, or the values: into the project, or onto this Mac")
            .pointable("analysis.result.export", opens: "Export Result")
        switch appState.place(of: run) {
        case .storage?:
            Button("Show in Storage") { appState.show(of: run) }
                .help("The run's folder: its request, its spectrum, its result and its record")
                .pointable("analysis.result.showInStorage")
        case .mac?:
            Button("Show in Finder") { appState.show(of: run) }
                .help("The run's record, in its project on this Mac")
                .pointable("analysis.result.showInFinder")
        case nil:
            EmptyView()
        }
    }

    /// A product: its name, opened as a source of the project when it holds spectra
    /// (plan 66 piece 0), saved as a copy where the person chooses, or
    /// shown where it is kept.
    private func product(_ key: String, _ path: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label((path as NSString).lastPathComponent, systemImage: "doc")
                .font(.caption)
                .textSelection(.enabled)
                .help(path)
            if let place = appState.place(of: run) {
                HStack(spacing: 8) {
                    if !appState.productSpectra(key, of: run).isEmpty {
                        Button("Open as a Source") {
                            Task {
                                do { try await appState.openProduct(path, of: run) } catch { failed(run.id, error) }
                            }
                        }
                        .help(Text("Open it as a source: its spectra, the one the run made first; the project refers to it where it is"))
                        .pointable("analysis.result.openProduct")
                    }
                    Button("Save a Copy…") {
                        Task {
                            do { _ = try await appState.saveCopy(of: path, of: run) } catch { failed(run.id, error) }
                        }
                    }
                    .pointable("analysis.result.saveProduct", opens: "Save a Copy")
                    Group {
                        if case .storage = place {
                            Button("Show in Storage") { appState.show(path, of: run) }
                        } else {
                            Button("Show in Finder") { appState.show(path, of: run) }
                        }
                    }
                    .pointable("analysis.result.showProduct")
                }
                .controlSize(.small)
            }
        }
    }

    /// Each value the descriptor declares, a component's in order, as the
    /// kit's tables order them (`AnalysisResultTable.keys`), labelled as the
    /// person reads them: "Centre", or "Centre 2" beside other components.
    /// For an analysis of several sources, a value per source is labelled
    /// by it ("Velocity · Betelgeuse · 2013-01-02"), from `names`.
    static func rows(_ run: AnalysisRun, _ descriptor: AnalysisDescriptor,
                     names: [String] = []) -> [(label: String, measured: AnalysisEnvelope.Measured, said: String)] {
        labelled(run, descriptor, names: names).map { ($0.label, $0.measured, said($0.measured, as: $0.output)) }
    }

    /// Each value with its key, its output and its label — the one rule
    /// the values and their velocity rows are labelled by (plan 65).
    struct Labelled {
        let key: String
        let output: AnalysisDescriptor.Output?
        let label: String
        let measured: AnalysisEnvelope.Measured
        /// Its component's number ("2" of `fwhm_2`); nil for a value of the whole.
        let component: String?
    }

    static func labelled(_ run: AnalysisRun, _ descriptor: AnalysisDescriptor, names: [String] = []) -> [Labelled] {
        let keys = AnalysisResultTable.keys(run, descriptor)
        let perComponent = descriptor.outputs.filter(\.perComponent)
        let components = Set(keys.compactMap { key in
            perComponent.contains { key.hasPrefix($0.name + "_") } ? key.split(separator: "_").last.map(String.init) : nil
        })
        return keys.compactMap { key -> Labelled? in
            guard let measured = run.envelope.values[key] else { return nil }
            if let output = perComponent.first(where: { key.hasPrefix($0.name + "_") }) {
                let index = String(key.dropFirst(output.name.count + 1))
                let title = Analyses.said(output.title)
                let bySource = descriptor.inputs.count.upperBound > 1
                let label: String
                if bySource, let n = Int(index), names.indices.contains(n - 1) {
                    label = "\(title) · \(names[n - 1])"
                } else {
                    label = components.count > 1 ? "\(title) \(index)" : title
                }
                return Labelled(key: key, output: output, label: label, measured: measured, component: index)
            }
            let output = descriptor.outputs.first { $0.name == key }
            return Labelled(key: key, output: output, label: output.map { Analyses.said($0.title) } ?? key, measured: measured, component: nil)
        }
    }

    /// The run's places, widths and line fluxes on the velocity axis shown
    /// (plan 65): a centre as a velocity, a FWHM and a σ as velocity widths at
    /// their component's centre, a line flux ∫F dx as ∫F dv in `fluxUnit` km/s.
    static func velocityRows(_ run: AnalysisRun, _ descriptor: AnalysisDescriptor, velocity: SpectralUnit,
                             fluxUnit: String, names: [String] = []) -> [(label: String, said: String, unit: String)] {
        let all = labelled(run, descriptor, names: names)
        // A component's place: its first value on the axis that is a place, not an interval.
        func place(of component: String?) -> (value: Double, unit: SpectralUnit)? {
            all.lazy.compactMap { item -> (Double, SpectralUnit)? in
                guard item.component == component, let output = item.output, case .value(.spectral) = output.kind, !output.isInterval,
                      let unit = item.measured.unit.flatMap(SpectralUnit.parse) else { return nil }
                return (item.measured.value, unit)
            }.first
        }
        return all.compactMap { item in
            guard let output = item.output, case .value(let kind) = output.kind, kind == .spectral || kind == .lineFlux else { return nil }
            let interval = output.isInterval || kind == .lineFlux
            let at = place(of: item.component)
            guard let unit = kind == .spectral ? item.measured.unit.flatMap(SpectralUnit.parse) ?? at?.unit : at?.unit,
                  let converted = VelocityValues.converted(item.measured.value, sigma: item.measured.sigma,
                                                           as: interval ? .interval : .position, at: at?.value,
                                                           from: unit, to: velocity) else { return nil }
            let measured = AnalysisEnvelope.Measured(value: converted.value, sigma: converted.sigma, unit: "km/s")
            return (item.label, said(measured, as: output), kind == .lineFlux && !fluxUnit.isEmpty ? "\(fluxUnit) km/s" : "km/s")
        }
    }

    /// A value as the person reads it (plan 59 A7): to the digits its σ
    /// holds at two figures — "3.77166 ± 0.120801" and "-6.09125e-05 ±
    /// 0.000836302" claimed digits they did not have — and a value that is
    /// itself a σ at two figures too. A redshift is never in scientific
    /// notation. Copy Values and the tools keep every digit.
    static func said(_ measured: AnalysisEnvelope.Measured, as output: AnalysisDescriptor.Output?) -> String {
        if output?.name == "continuumFraction", measured.sigma == nil {
            return String(format: "%.1f%%", measured.value * 100)
        }
        if output?.isUncertainty == true, measured.sigma == nil { return MeasuredText.said(uncertainty: measured.value) }
        if case .value(.redshift)? = output?.kind { return MeasuredText.said(measured.value, sigma: measured.sigma, redshift: true) }
        return MeasuredText.said(measured.value, sigma: measured.sigma)
    }

    /// The results in words, in the person's language.
    private var words: [(label: String, text: String)] {
        descriptor.outputs.compactMap { output in
            guard case .text = output.kind, let text = run.envelope.texts[output.name] else { return nil }
            return (Analyses.said(output.title), Analyses.said(text))
        }
    }

    private func values(_ names: [String]) -> some View {
        let rows = Self.rows(run, descriptor, names: names)
        return Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 4) {
            // On a velocity axis, what a radio astronomer reports comes first: the axis they read
            // (plan 65; seen live, it came after eighteen rows in GHz). The data's own unit follows.
            if let (unit, rows) = velocity(names), !rows.isEmpty {
                heading(String(localized: "On the axis shown: \(SpecAxisNames.menuLabel(unit))"), first: true)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        Text(row.label).foregroundStyle(.secondary)
                        Text(row.said).monospacedDigit().fixedSize(horizontal: true, vertical: false).textSelection(.enabled)
                        Text(row.unit).foregroundStyle(.secondary)
                    }
                }
                if let own = appState.analysisWorkspace.selected?.spectrum?.spectralUnit.label {
                    heading(String(localized: "In the spectrum's own unit, \(own)"), first: false)
                }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    Text(row.label).foregroundStyle(.secondary)
                    Text(row.said)
                        .monospacedDigit()
                        .fixedSize(horizontal: true, vertical: false)
                        .textSelection(.enabled)
                    Text(MeasuredText.unit(row.measured.unit)).foregroundStyle(.secondary)
                }
            }
            ForEach(words, id: \.label) { row in
                GridRow {
                    Text(row.label).foregroundStyle(.secondary)
                    Text(row.text)
                        .textSelection(.enabled)
                        .gridCellColumns(2)
                }
            }
        }
        .font(.callout)
    }

    /// A caption over a block of the values, the whole width.
    private func heading(_ text: String, first: Bool) -> some View {
        GridRow {
            Text(text).font(.caption).foregroundStyle(.secondary).gridCellColumns(3).padding(.top, first ? 0 : 6)
        }
    }

    /// The run's values on the velocity axis shown, when the axis is one and
    /// the run is of the spectrum shown.
    private func velocity(_ names: [String]) -> (SpectralUnit, [(label: String, said: String, unit: String)])? {
        let viewer = appState.analysisWorkspace
        guard let unit = viewer.shownSpectralUnit, unit.dimension == .velocity, let spectrum = viewer.selected,
              run.isOfSpectrum(spectrum) else { return nil }
        return (unit, Self.velocityRows(run, descriptor, velocity: unit, fluxUnit: spectrum.spectrum?.fluxUnit.label ?? "", names: names))
    }

    @ViewBuilder
    private var chart: some View {
        if let drawn = AnalysisFitChart.drawable(run.envelope) {
            AnalysisFitChart(drawn: drawn)
        }
    }
}
